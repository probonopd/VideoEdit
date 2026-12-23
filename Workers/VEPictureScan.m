/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPictureScan.h"
#import "VEBackgroundTask.h"
#import "VEPictureScanLook.h"
#import "VEPictureScanReader.h"
#import "VEPictureScanStore.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Raise it with every change of what is found. */
static const int kVersion = 1;

/* Keyframes closer than this are not all looked at. */
static const double kKeyDistance = 0.5;
static const double kFarApart = 6.0;
/* What "normal" may spend beyond the keyframes, in milliseconds of a common
 * processor for each second of film. It is reckoned from the size of the
 * pictures, not measured, so that an answer does not depend on the machine
 * or on what else it does. */
static const double kNormalBudget = 31.0;
/* And as much for any film, however short. */
static const double kShortBudget = 1000.0;
/* How long the pictures after a keyframe are followed to see the camera
 * move. */
static const double kBurst = 0.35;

/* Two pictures less alike in their tones than this may be two views. */
static const double kOtherView = 0.8;
static const double kClearlyOther = 0.7;

/* How far the middle of a dissolve may be from a mixture; without a dissolve
 * it is hardly ever below this, but it is above when much moves. */
static const double kMixture = 0.235;

static const double kShortestStill = 1.5;
static const double kShortestLight = 1.0;

/* The keyframes, each the beginning of a part that can be unpacked on its
 * own. */
typedef struct
{
  NSUInteger packet, packets;
  VEScanLook look;
  /* Compared with the keyframe before. */
  double changed;
  /* The encoder put it here out of turn, because the picture changed. */
  BOOL forced;
  /* "Normal" had to leave out what lies between it and the next. */
  BOOL coarse;
  BOOL followed;
  /* So many packets from its beginning on were looked at after all. */
  NSUInteger seen;
} VEScanPart;

/* A place on the screen that changed between two pictures. */
typedef struct
{
  double before, after;
  /* When it began and ended to change, as the packets tell. */
  double first, last, time, within;
  VEScanBox box;
  BOOL texture;
  /* A mouse pointer or a cursor: what was there came back. */
  BOOL passing;
  BOOL small, alone, typed;
  double scrolled;
  int windows;
  int width, height;
  unsigned char *under;
} VEScanEvent;

/* Something about the whole picture, over a time. */
typedef struct
{
  double from, to, sure, weight;
} VEScanSpan;

typedef struct
{
  double time, within, sure;
  BOOL exact;
} VEScanCut;

enum { kMostSteps = 24 };

/* How the picture moved for a moment, from one to the next, in parts of its
 * size. */
typedef struct
{
  double from;
  int count, lost;
  double seconds;
  double right[kMostSteps], down[kMostSteps];
} VEScanMove;

typedef struct
{
  double time, mean, high, black, white;
} VEScanLight;

/* How often a color occurs, and the sums for the average of its shades. */
typedef struct
{
  unsigned int count;
  double y, cb, cr;
} Bin;

BOOL VEScanDepthFromName(NSString *name, VEScanDepth *depth)
{
  for (VEScanDepth each = VEScanQuick; each <= VEScanExact; each++)
    if ([VEScanDepthName(each) isEqual: name])
      {
        *depth = each;
        return YES;
      }
  return NO;
}

NSString *VEScanDepthName(VEScanDepth depth)
{
  return depth == VEScanQuick ? @"quick"
    : depth == VEScanNormal ? @"normal" : @"exact";
}

static NSNumber *Rounded(double value)
{
  return @(round(value * 1000.0) / 1000.0);
}

/* A number of times something grows by one element. */
#define VEScanAppend(array, count, element) \
  do { \
    if (((count) & ((count) - 1)) == 0) \
      (array) = realloc((array), \
        MAX((size_t)1, (size_t)(count) * 2) * sizeof *(array)); \
    (array)[(count)++] = (element); \
  } while (0)

@implementation VEPictureScan
{
  VEPictureScanReader *_reader;
  VEBackgroundTask *_task;
  VEScanDepth _depth;
  double _from, _to;

  VEScanPart *_parts;
  NSUInteger _partCount;
  /* Every picture is a keyframe, so sizes tell nothing. */
  BOOL _allKeys;
  /* Packets larger than this mean that something changed. */
  double _loud;
  BOOL _screen;
  double _screenSure;

  unsigned char *_last;
  VEScanPicture _lastPicture;
  NSUInteger _lastPacket;
  VEScanEvent *_events;
  NSUInteger _eventCount;

  VEScanCut *_cuts;
  NSUInteger _cutCount;
  VEScanSpan *_dissolves;
  NSUInteger _dissolveCount;
  /* All looks of a stretch in which every picture is seen. */
  VEScanLook *_run;
  NSUInteger _runCount;
  NSMutableArray *_fades;
  VEScanMove *_moves;
  NSUInteger _moveCount;
  NSUInteger _followPart;
  /* Of each packet of a camera: 0 not looked at, 1 as before, 2 changed. */
  char *_calm;
  VEScanLook _calmLook;
  VEScanLight *_lights;
  NSUInteger _lightCount;
  NSMutableData *_colorBins;
  BOOL _countsFromStart;
}

- (void)dealloc
{
  [_reader release];
  [_task release];
  for (NSUInteger i = 0; i < _eventCount; i++)
    free(_events[i].under);
  free(_events);
  free(_parts);
  free(_last);
  free(_cuts);
  free(_dissolves);
  free(_run);
  free(_moves);
  free(_calm);
  free(_lights);
  [_colorBins release];
  [_fades release];
  [super dealloc];
}

#pragma mark - Packets

/* The keyframes that are looked at, and what the distances between them
 * say. */
- (void)divide
{
  const VEScanPacket *packets = _reader.packets;
  NSUInteger count = _reader.count, keys = 0;
  for (NSUInteger i = 0; i < count; i++)
    keys += packets[i].key;
  _allKeys = keys * 2 > count;

  _parts = calloc(keys, sizeof *_parts);
  NSUInteger longest = 0, *gaps = calloc(keys, sizeof *gaps);
  NSUInteger last = 0, seen = 0;
  for (NSUInteger i = 0; i < count; i++)
    {
      if (!packets[i].key)
        continue;
      if (i > 0)
        {
          gaps[seen++] = i - last;
          longest = MAX(longest, i - last);
        }
      BOOL dense = _allKeys && _partCount > 0
        && packets[i].time < kKeyDistance - 0.001
             + packets[_parts[_partCount - 1].packet].time;
      if (!dense)
        {
          _parts[_partCount++].packet = i;
        }
      last = i;
    }
  /* The longest distance is the rule of the encoder when it occurs again;
   * a shorter one has a reason in the picture. */
  NSUInteger regular = 0;
  for (NSUInteger i = 0; i < seen; i++)
    regular += gaps[i] * 20 >= longest * 19;
  for (NSUInteger i = 1; i < _partCount && !_allKeys; i++)
    _parts[i].forced = regular < 2 || gaps[i - 1] * 10 < longest * 9;
  free(gaps);
  for (NSUInteger i = 0; i < _partCount; i++)
    _parts[i].packets = (i + 1 < _partCount ? _parts[i + 1].packet : count)
      - _parts[i].packet;
}

static int CompareInts(const void *a, const void *b)
{
  return *(const int *)a - *(const int *)b;
}

/* How large a picture must be to have changed something. An encoder says
 * "as before" in a few bytes. */
- (void)findLoudness
{
  const VEScanPacket *packets = _reader.packets;
  int *sizes = malloc(_reader.count * sizeof(int));
  NSUInteger others = 0;
  for (NSUInteger i = 0; i < _reader.count; i++)
    if (!packets[i].key)
      sizes[others++] = packets[i].size;
  qsort(sizes, others, sizeof(int), CompareInts);
  double least = others > 0 ? MIN(300, sizes[others / 50]) : 0;
  _loud = 2.0 * least + 80.0;
  /* A film without any rest has no smallest picture to go by. */
  if (!_screen)
    _loud = MIN(_loud, 100.0 + _reader.width * _reader.height / 10000.0);
  free(sizes);
}

- (BOOL)isLoud:(NSUInteger)packet
{
  const VEScanPacket *p = _reader.packets + packet;
  return _allKeys || (!p->key && p->size > _loud);
}

/* The first packet after a time. */
- (NSUInteger)packetAfter:(double)time
{
  const VEScanPacket *packets = _reader.packets;
  NSUInteger low = 0, high = _reader.count;
  while (low < high)
    {
      NSUInteger middle = (low + high) / 2;
      if (packets[middle].time > time + 0.0005)
        high = middle;
      else
        low = middle + 1;
    }
  return low;
}

/* When something changed that was not there in one picture and is in a later
 * one. */
- (void)placeEvent:(VEScanEvent *)event
{
  const VEScanPacket *packets = _reader.packets;
  event->first = event->last = event->time = event->after;
  event->within = event->after - event->before;
  if (_allKeys)
    {
      event->first = event->before;
      return;
    }
  NSUInteger largest = NSNotFound;
  int second = 0;
  BOOL any = NO;
  NSUInteger i = [self packetAfter: event->before];
  for (; i < _reader.count && packets[i].time <= event->after + 0.0005; i++)
    {
      if (![self isLoud: i])
        continue;
      if (!any)
        event->first = packets[i].time;
      event->last = packets[i].time;
      any = YES;
      if (largest == NSNotFound || packets[i].size > packets[largest].size)
        {
          if (largest != NSNotFound)
            second = MAX(second, packets[largest].size);
          largest = i;
        }
      else
        second = MAX(second, packets[i].size);
    }
  if (!any)
    {
      /* Nothing between them, so it came with the keyframe. */
      NSUInteger end = [self packetAfter: event->after] - 1;
      if (packets[end].key)
        event->within = 0.0;
      return;
    }
  if (packets[largest].size > second * 3)
    {
      event->time = packets[largest].time;
      event->within = 0.0;
    }
  else
    event->within = event->last - event->first;
  if (event->within > 0.0)
    event->time = event->last;
}

#pragma mark - Pictures of a screen

- (void)rememberPicture:(const VEScanPicture *)picture
{
  size_t points = (size_t)picture->width * picture->height;
  if (_last == NULL)
    _last = malloc(points * 3 / 2);
  memcpy(_last, picture->y, points);
  memcpy(_last + points, picture->cb, points / 4);
  memcpy(_last + points * 5 / 4, picture->cr, points / 4);
  _lastPicture = (VEScanPicture){ picture->time, picture->width,
    picture->height, _last, _last + points, _last + points * 5 / 4 };
}

static BOOL IsSmall(VEScanBox box, int width)
{
  int most = width / 20;
  return box.right - box.left <= most && box.bottom - box.top <= most;
}

static double Area(VEScanBox box)
{
  return (double)MAX(0, box.right - box.left)
    * MAX(0, box.bottom - box.top);
}

static VEScanBox Union(VEScanBox a, VEScanBox b)
{
  return (VEScanBox){ MIN(a.left, b.left), MIN(a.top, b.top),
    MAX(a.right, b.right), MAX(a.bottom, b.bottom), a.changed + b.changed };
}

static double Overlap(VEScanBox a, VEScanBox b)
{
  VEScanBox both = { MAX(a.left, b.left), MAX(a.top, b.top),
    MIN(a.right, b.right), MIN(a.bottom, b.bottom), 0 };
  return both.right <= both.left || both.bottom <= both.top ? 0.0
    : Area(both) / MIN(Area(a), Area(b));
}

/* Whether a small place looks again as it did before an earlier event. */
- (BOOL)picture:(const VEScanPicture *)picture
    looksAsBefore:(const VEScanEvent *)event
{
  int sum = 0;
  for (int y = 0; y < event->height; y++)
    for (int x = 0; x < event->width; x++)
      {
        int d = abs(picture->y[(event->box.top + y) * picture->width
                               + event->box.left + x]
                    - event->under[y * event->width + x]);
        if (d > 24)
          return NO;
        sum += d;
      }
  return sum <= 5 * event->width * event->height;
}

/* Compares a picture of a screen with the one before. */
- (void)followScreen:(const VEScanPicture *)picture
{
  if (_last == NULL)
    {
      [self rememberPicture: picture];
      return;
    }
  VEScanBox boxes[24];
  double share = 0.0;
  int count = VEScanChanges(&_lastPicture, picture, boxes, 24, &share);
  NSUInteger first = _eventCount;
  int width = picture->width;
  for (int i = 0; i < count; i++)
    {
      VEScanEvent event;
      memset(&event, 0, sizeof event);
      event.before = _lastPicture.time;
      event.after = picture->time;
      event.box = boxes[i];
      event.small = IsSmall(boxes[i], width);
      event.texture = VEScanHasTexture(picture, boxes[i]);
      [self placeEvent: &event];
      if (event.small)
        {
          event.width = boxes[i].right - boxes[i].left;
          event.height = boxes[i].bottom - boxes[i].top;
          event.under = malloc((size_t)event.width * event.height);
          for (int y = 0; y < event.height; y++)
            memcpy(event.under + y * event.width, _last
                     + (size_t)(boxes[i].top + y) * width + boxes[i].left,
                   event.width);
          /* As far back as a pointer may rest in the time of 200 places. */
          for (NSUInteger j = first; j-- > 0 && first - j < 200; )
            if (_events[j].small
                && Overlap(_events[j].box, boxes[i]) > 0.7
                && [self picture: picture looksAsBefore: _events + j])
              {
                event.passing = _events[j].passing = YES;
                break;
              }
        }
      else
        {
          double part = Area(boxes[i])
            / ((double)width * picture->height);
          int gone = 0, new = 0;
          VEScanBorders(&_lastPicture, picture, boxes[i], &gone, &new);
          if (part > 0.004 && part < 0.85
              && boxes[i].bottom - boxes[i].top >= picture->height * 0.035)
            event.windows = new >= 3 && gone <= 1 ? 1
              : gone >= 3 && new <= 1 ? -1 : 0;
          if (event.windows == 0
              && boxes[i].bottom - boxes[i].top >= picture->height * 0.15
              && boxes[i].right - boxes[i].left >= width * 0.08)
            event.scrolled = VEScanScrolled(&_lastPicture, picture,
                                            boxes[i]);
        }
      VEScanAppend(_events, _eventCount, event);
    }
  /* All of the picture became another one: a cut, unless it scrolled. */
  if (share > 0.6)
    {
      VEScanEvent whole;
      memset(&whole, 0, sizeof whole);
      whole.before = _lastPicture.time;
      whole.after = picture->time;
      [self placeEvent: &whole];
      BOOL scrolled = NO;
      for (NSUInteger j = first; j < _eventCount; j++)
        scrolled = scrolled || _events[j].scrolled != 0.0;
      VEScanCut cut = { whole.time, whole.within, 0.8, NO };
      if (!scrolled)
        VEScanAppend(_cuts, _cutCount, cut);
    }
  [self rememberPicture: picture];
}

#pragma mark - Pictures of a camera

- (void)addCut:(VEScanCut)cut
{
  for (NSUInteger i = 0; i < _cutCount; i++)
    if (fabs(_cuts[i].time - cut.time) < 0.001)
      return;
  VEScanAppend(_cuts, _cutCount, cut);
}

- (void)addDissolve:(VEScanSpan)span
{
  VEScanSpan *before = _dissolveCount > 0
    ? _dissolves + _dissolveCount - 1 : NULL;
  if (before != NULL && span.from <= before->to && span.to >= before->from)
    {
      /* The clearest of several that overlap. */
      if (span.weight > before->weight)
        *before = span;
      return;
    }
  VEScanAppend(_dissolves, _dissolveCount, span);
}

- (NSUInteger)lookAt:(double)time
{
  NSUInteger low = 0, high = _runCount - 1;
  while (low < high)
    {
      NSUInteger middle = (low + high) / 2;
      if (_run[middle].time < time - 0.0005)
        low = middle + 1;
      else
        high = middle;
    }
  return low;
}

/* A camera that turns away from something even mixes its pictures too, but
 * from one to the next they are only shifted. */
- (BOOL)isTurnFrom:(NSUInteger)from to:(NSUInteger)to
{
  int left = 0, right = 0, up = 0, down = 0;
  for (NSUInteger i = from + 1; i <= to; i++)
    {
      left += _run[i].right < -1.4;
      right += _run[i].right > 1.4;
      up += _run[i].down < -1.4;
      down += _run[i].down > 1.4;
    }
  return MAX(MAX(left, right), MAX(up, down)) * 2 > (int)(to - from);
}

/* Finds what only every picture of a stretch can tell. */
- (void)judgeRun
{
  double *steps = calloc(_runCount + 1, sizeof *steps);
  for (NSUInteger i = 1; i < _runCount; i++)
    steps[i] = VEScanDifference(_run + i - 1, _run + i);
  for (NSUInteger i = 1; i < _runCount; i++)
    {
      if (steps[i] < 8.0 || steps[i] < steps[i - 1]
          || (i + 1 < _runCount && steps[i] <= steps[i + 1]))
        continue;
      /* Transferred films have one picture mixed of both at a cut, so a
       * direct neighbour may be large as well. */
      NSUInteger a = i - 1, b = i;
      double around = 0.0;
      if (a > 0 && steps[i - 1] > steps[i] * 0.3)
        a--;
      if (b + 1 < _runCount && steps[i + 1] > steps[i] * 0.3)
        b++;
      if (a != i - 1 && b != i)
        continue;
      for (NSUInteger j = i > 5 ? i - 5 : 1; j <= i + 5 && j < _runCount; j++)
        if (j <= a || j > b)
          around = MAX(around, steps[j]);
      double tones = VEScanToneLikeness(_run + a, _run + b);
      double forms = VEScanFormLikeness(_run + a, _run + b);
      /* With nothing in common it needs to stand out less. */
      if (steps[i] < around * (tones < 0.6 && forms < 0.4 ? 1.8 : 2.5))
        continue;
      if (forms > 0.9 || (tones > 0.88 && forms > 0.5)
          || (tones > kOtherView && forms > 0.7))
        continue;
      /* A flash is over soon and the view is as before. */
      BOOL flash = NO;
      for (NSUInteger j = i + 1; j <= i + 6 && j < _runCount; j++)
        flash = flash
          || (VEScanFormLikeness(_run + a, _run + j) > 0.9
              && VEScanToneLikeness(_run + a, _run + j) > 0.85);
      for (NSUInteger j = i - 1; j-- > 0 && j + 7 > i; )
        flash = flash || (VEScanFormLikeness(_run + j, _run + b) > 0.9
                          && VEScanToneLikeness(_run + j, _run + b) > 0.85);
      if (!flash)
        [self addCut: (VEScanCut){ _run[i].time, 0.0,
          steps[i] > around * 4.0 ? 0.95 : 0.8, YES }];
    }

  static const double halves[] = { 0.2, 0.35, 0.5, 0.75, 1.0 };
  for (NSUInteger i = 0; i < _runCount; i += 2)
    {
      double time = _run[i].time, best = 0.0, leastError = 1.0;
      VEScanSpan found = { 0.0, 0.0, 0.0, 0.0 };
      for (int h = 0; h < 5; h++)
        {
          if (time - halves[h] < _run[0].time - 0.001
              || time + halves[h] > _run[_runCount - 1].time + 0.001)
            break;
          NSUInteger a = [self lookAt: time - halves[h]];
          NSUInteger b = [self lookAt: time + halves[h]];
          double far = VEScanDifference(_run + a, _run + b);
          if (far < 12.0 || far < best * 1.15
              || _run[a].black > 0.97 || _run[b].black > 0.97
              || _run[a].white > 0.97 || _run[b].white > 0.97
              /* From or to the dark is a fade. */
              || _run[a].high < 40.0 || _run[b].high < 40.0)
            continue;
          double error = VEScanMixtureError(_run + a, _run + i, _run + b);
          BOOL jump = NO;
          for (NSUInteger j = a + 1; j <= b; j++)
            jump = jump || steps[j] > far * 0.5;
          if (jump || error > kMixture
              || (best > 0.0 && error > leastError + 0.03)
              || VEScanFormLikeness(_run + a, _run + b) > 0.55
              || [self isTurnFrom: a to: b])
            continue;
          best = far;
          leastError = MIN(leastError, error);
          found = (VEScanSpan){ _run[a].time, _run[b].time,
            0.95 - error * 1.4, far * (1.0 - 2.0 * error) };
        }
      if (best > 0.0)
        [self addDissolve: found];
    }
  free(steps);
  [self findFadesThrough: YES];
  [self findFadesThrough: NO];
}

static BOOL IsBlank(const VEScanLook *look, BOOL black)
{
  return (black ? look->black : look->white) > 0.98;
}

/* The end of the ramp that leads away from a blank picture, or the blank
 * picture itself when there is none. */
- (NSUInteger)rampFrom:(NSUInteger)blank step:(int)step black:(BOOL)black
{
  NSUInteger end = blank, last = blank;
  double sign = black ? 1.0 : -1.0;
  for (NSUInteger i = blank + step; i < _runCount; i += step)
    {
      if (fabs(_run[i].time - _run[blank].time) > 3.0
          || sign * (_run[i].mean - _run[last].mean) < -0.5
          || VEScanDifference(_run + last, _run + i) > 30.0)
        break;
      if (sign * (_run[i].mean - _run[end].mean) > 0.6)
        end = i;
      else if (fabs(_run[i].time - _run[end].time) > 0.15)
        break;
      last = i;
      if (i == 0)
        break;
    }
  NSUInteger middle = (end + blank) / 2;
  if (fabs(_run[end].time - _run[blank].time) < 0.12
      || VEScanFormLikeness(_run + end, _run + middle) < 0.5)
    return blank;
  return end;
}

- (void)findFadesThrough:(BOOL)black
{
  for (NSUInteger i = 0; i < _runCount; i++)
    {
      if (!IsBlank(_run + i, black))
        continue;
      NSUInteger end = i;
      while (end + 1 < _runCount && IsBlank(_run + end + 1, black))
        end++;
      NSUInteger from = i > 0 ? [self rampFrom: i step: -1 black: black] : i;
      NSUInteger to = end + 1 < _runCount
        ? [self rampFrom: end step: 1 black: black] : end;
      if (from != i || to != end)
        {
          double a = _run[from].time, b = _run[to].time;
          NSDictionary *fade = @{ @"from": Rounded(a), @"to": Rounded(b),
            @"through": black ? @"black" : @"white",
            @"sure": from != i && to != end ? @0.95 : @0.85 };
          NSDictionary *before = [_fades lastObject];
          if (before != nil && [before[@"to"] doubleValue] >= a)
            {
              if ([before[@"to"] doubleValue] - [before[@"from"] doubleValue]
                  < b - a)
                [_fades replaceObjectAtIndex: [_fades count] - 1
                                  withObject: fade];
            }
          else
            [_fades addObject: fade];
        }
      i = end;
    }
}

- (void)endRun
{
  if (_runCount > 1)
    [self judgeRun];
  _runCount = 0;
}

/* A picture of a stretch that is seen as a whole. */
- (void)followCamera:(const VEScanPicture *)picture look:(VEScanLook *)look
{
  NSUInteger packet = [self packetAfter: picture->time] - 1;
  BOOL next = _last != NULL && packet == _lastPacket + 1;
  if (!next)
    [self endRun];
  VEScanAppend(_run, _runCount, *look);
  if (next)
    {
      /* Frozen is what neither changes from one to the next nor little by
       * little. A keyframe draws the same picture anew. */
      BOOL key = _reader.packets[packet].key && !_allKeys;
      _calm[packet] = VEScanDifference(_run + _runCount - 2, look)
        < (key ? 0.3 : 0.02) && VEScanDifference(&_calmLook, look) < 0.3
          ? 1 : 2;
    }
  if (_calm[packet] != 1)
    _calmLook = *look;
  if (_runCount >= 900)
    {
      [self judgeRun];
      /* What reaches over the end is judged with what follows. */
      NSUInteger keep = [self lookAt: look->time - 4.0];
      keep = MAX(keep, _runCount / 2);
      memmove(_run, _run + keep, (_runCount - keep) * sizeof *_run);
      _runCount -= keep;
      /* Room is reckoned from the count. */
      VEScanLook *room = malloc(1024 * sizeof *_run);
      memcpy(room, _run, _runCount * sizeof *_run);
      free(_run);
      _run = room;
    }

  while (_followPart + 1 < _partCount
         && _reader.packets[_parts[_followPart + 1].packet].time
              <= picture->time + 0.0005)
    _followPart++;
  /* The movement is measured for a moment after a keyframe, and each second
   * where everything is looked at. */
  const VEScanPart *part = _parts + _followPart;
  VEScanMove *move = _moveCount > 0 ? _moves + _moveCount - 1 : NULL;
  double since = move != NULL ? picture->time - move->from : HUGE_VAL;
  BOOL begins = part->followed || (part->seen > 0 && _reader.packets
                                     [part->packet + part->seen].time
                                       > picture->time)
    ? since > 0.999 || !next
    : picture->time - _reader.packets[part->packet].time < 0.0005;
  if (begins)
    {
      VEScanMove first;
      memset(&first, 0, sizeof first);
      first.from = picture->time;
      VEScanAppend(_moves, _moveCount, first);
      since = 0.0;
    }
  BOOL burst = since <= kBurst + 0.001 && (begins || next);
  double right = 0.0, down = 0.0;
  BOOL moved = NO;
  if (next && ((burst && !begins) || _depth == VEScanExact))
    {
      moved = VEScanMotion(&_lastPicture, picture, &right, &down);
      _run[_runCount - 1].right = right;
      _run[_runCount - 1].down = down;
    }
  if (burst && !begins && move->count < kMostSteps)
    {
      /* A flash is no motion. */
      if (_runCount > 1
          && fabs(look->mean - _run[_runCount - 2].mean) > 10.0)
        move->lost += kMostSteps;
      else
        move->lost += !moved;
      move->right[move->count] = right / picture->width;
      move->down[move->count] = down / picture->height;
      move->count++;
      move->seconds = since;
    }
  if (burst || _last == NULL || _depth == VEScanExact)
    [self rememberPicture: picture];
  _lastPacket = packet;
}

#pragma mark - What to look at

/* About what unpacking the first packets of a part costs, in milliseconds
 * of a common processor. */
- (double)costOf:(NSUInteger)count inPart:(NSUInteger)part
{
  double bytes = 0.0;
  for (NSUInteger i = 0; i < count; i++)
    bytes += _reader.packets[_parts[part].packet + i].size;
  return count * 1.1 * _reader.width * _reader.height / 2073600.0
    + bytes * (_screen ? 0.0001 : 0.00024);
}

/* The number of packets of a part up to a time, extended until they can be
 * unpacked without later ones. */
- (NSUInteger)packetsOfPart:(NSUInteger)part until:(double)time
{
  const VEScanPacket *packets = _reader.packets + _parts[part].packet;
  NSUInteger most = _parts[part].packets, count = 1;
  while (count < most && packets[count - 1].time < time - 0.0005)
    count++;
  while (count < most && !packets[count - 1].closed)
    count++;
  while (count > 1 && !packets[count - 1].closed)
    count--;
  return count;
}

/* Whether a keyframe alone tells of a cut: the encoder put it out of turn, and
 * motion seldom changes the tones and the forms so much. */
- (BOOL)isClearCut:(NSUInteger)index
{
  const VEScanPart *part = _parts + index - 1;
  if (!_parts[index].forced
      || VEScanToneLikeness(&part->look, &_parts[index].look) >= kClearlyOther
      || VEScanFormLikeness(&part->look, &_parts[index].look) >= 0.5)
    return NO;
  /* The change may as well have been at a picture before that. */
  const VEScanPacket *packets = _reader.packets + part->packet;
  double usual = 0.0;
  for (NSUInteger i = 1; i < part->packets; i++)
    usual += packets[i].size / (double)part->packets;
  for (NSUInteger i = 4; i < part->packets; i++)
    if (packets[i].size > usual * 5.0
        && packets[i].size > packets[0].size * 0.3)
      return NO;
  /* Where every picture needs many bytes, a new beginning says little. */
  double busy = 0.0;
  NSUInteger last = MIN(8, part->packets - 1);
  for (NSUInteger i = part->packets - last; i < part->packets; i++)
    busy += packets[i].size / (double)last;
  return busy < _reader.packets[_parts[index].packet].size * 0.42;
}

/* What may be hidden between a keyframe and the next: 0 nothing, 1 something
 * in the middle, too much time for nothing or a turn of the camera where a
 * cut seems to be, 2 the next keyframe shows another view. "Exact" looks at everything. */
- (int)doubtInPart:(NSUInteger)index
{
  const VEScanPart *part = _parts + index;
  const VEScanPacket *packets = _reader.packets + part->packet;
  if (_depth == VEScanExact)
    return 2;
  if (index + 1 < _partCount)
    {
      const VEScanPart *next = part + 1;
      double tones = VEScanToneLikeness(&part->look, &next->look);
      double forms = VEScanFormLikeness(&part->look, &next->look);
      if (tones < 0.88 || forms < 0.5)
        return [self isClearCut: index + 1] ? 1 : 2;
    }
  if (part->look.black > 0.98 || part->look.white > 0.98
      || packets[part->packets - 1].time - packets[0].time > kFarApart)
    return 1;
  /* Something that breaks out of its surroundings, or a stretch of nearly
   * nothing as in a black pause. */
  int quiet = 0;
  double usual = 0.0;
  for (NSUInteger i = 1; i < part->packets; i++)
    usual += packets[i].size / (double)part->packets;
  for (NSUInteger i = 1; i < part->packets; i++)
    {
      quiet = packets[i].size < usual * 0.05 ? quiet + 1 : 0;
      if (quiet >= 4 && usual > _loud)
        return 1;
      if (packets[i].size > usual * 5.0
          && packets[i].size > packets[0].size * 0.4)
        return 1;
    }
  return 0;
}

/* Unpacks what is chosen of each part, an amount of packets. */
- (BOOL)readParts:(const NSUInteger *)wanted selection:(NSString *)selection
            error:(NSError **)error
{
  NSRange *ranges = calloc(_partCount, sizeof *ranges);
  NSUInteger count = 0;
  for (NSUInteger i = 0; i < _partCount; i++)
    {
      if (wanted[i] == 0)
        continue;
      if (count > 0 && NSMaxRange(ranges[count - 1]) == _parts[i].packet)
        ranges[count - 1].length += wanted[i];
      else
        ranges[count++] = NSMakeRange(_parts[i].packet, wanted[i]);
    }
  /* One that ends with its part may end with pictures that need the next
   * keyframe. */
  for (NSUInteger i = 0; i < count; i++)
    while (ranges[i].length > 1
           && !_reader.packets[NSMaxRange(ranges[i]) - 1].closed)
      ranges[i].length--;
  BOOL good = count == 0
    || [_reader readRanges: ranges count: count selection: selection
                   picture: ^(const VEScanPicture *picture) {
      VEScanLook look;
      VEScanLookAt(picture, &look);
      [self noteLight: &look];
      if (_screen)
        [self followScreen: picture];
      else
        [self followCamera: picture look: &look];
    } error: error];
  free(ranges);
  return good;
}

- (void)noteLight:(const VEScanLook *)look
{
  VEScanLight light = { look->time, look->mean, look->high, look->black,
    look->white };
  VEScanAppend(_lights, _lightCount, light);
}

typedef struct
{
  NSUInteger part, packets;
  double cost;
  /* The cheap and the promising ones first. */
  double order;
} VEScanWish;

static int CompareWishes(const void *a, const void *b)
{
  const VEScanWish *x = a, *y = b;
  if (x->order != y->order)
    return x->order < y->order ? -1 : 1;
  return x->part < y->part ? -1 : x->part > y->part;
}

- (BOOL)lookCloserAtScreen:(NSError **)error
{
  double step = _depth == VEScanExact ? 0.2 : 0.5;
  VEScanWish *wishes = calloc(_partCount, sizeof *wishes);
  NSUInteger *wanted = calloc(_partCount + 1, sizeof *wanted);
  NSUInteger count = 0;
  for (NSUInteger i = 0; i < _partCount && !_allKeys; i++)
    {
      NSUInteger last = 0;
      for (NSUInteger j = 1; j < _parts[i].packets; j++)
        if ([self isLoud: _parts[i].packet + j])
          last = j;
      if (last == 0)
        continue;
      double time = _reader.packets[_parts[i].packet + last].time;
      NSUInteger packets = [self packetsOfPart: i
                                         until: (floor(time / step) + 1) * step
                                                  + 0.05];
      wishes[count++] = (VEScanWish){ i, packets,
        [self costOf: packets inPart: i], 0.0 };
      wishes[count - 1].order = wishes[count - 1].cost;
    }
  qsort(wishes, count, sizeof *wishes, CompareWishes);
  double budget = _depth == VEScanExact ? HUGE_VAL
    : MAX(kShortBudget, kNormalBudget * (_to - _from));
  for (NSUInteger i = 0; i < count; i++)
    {
      NSUInteger part = wishes[i].part;
      budget -= wishes[i].cost;
      if (budget < 0.0)
        {
          _parts[part].coarse = YES;
          wanted[part] = MAX(wanted[part], 1);
        }
      else
        wanted[part] = wishes[i].packets;
      if (part + 1 < _partCount)
        wanted[part + 1] = MAX(wanted[part + 1], 1);
    }
  /* What came with a keyframe is seen only beside the one before it. */
  if (_partCount > 0)
    wanted[0] = MAX(wanted[0], 1);
  for (NSUInteger i = 1; i < _partCount; i++)
    if (_parts[i].changed > 0.0)
      {
        wanted[i - 1] = MAX(wanted[i - 1], 1);
        wanted[i] = MAX(wanted[i], 1);
      }
  if (_allKeys)
    for (NSUInteger i = 0; i < _partCount; i++)
      wanted[i] = 1;
  NSString *selection = [NSString stringWithFormat:
    @"key+isnan(prev_selected_t)"
    @"+gt(floor(t*%d+0.001),floor(prev_selected_t*%d+0.001))",
    (int)lround(1.0 / step), (int)lround(1.0 / step)];
  BOOL good = [self readParts: wanted selection: selection error: error];
  free(wishes);
  free(wanted);
  return good;
}

- (BOOL)lookCloserAtCamera:(NSError **)error
{
  NSUInteger *wanted = calloc(_partCount + 1, sizeof *wanted);
  double budget = _depth == VEScanExact ? HUGE_VAL
    : MAX(kShortBudget, kNormalBudget * (_to - _from));
  double lastBurst = -HUGE_VAL, forBursts = budget * 0.4;
  for (NSUInteger i = 0; i < _partCount; i++)
    {
      double time = _reader.packets[_parts[i].packet].time;
      if (time - lastBurst < 2.9 || _allKeys)
        continue;
      NSUInteger packets = [self packetsOfPart: i until: time + kBurst];
      double cost = [self costOf: packets inPart: i];
      if (cost > forBursts)
        continue;
      forBursts -= cost;
      budget -= cost;
      wanted[i] = packets;
      lastBurst = time;
    }
  /* The parts where a keyframe shows another view come first. */
  for (int doubt = 2; doubt > 0; doubt--)
    {
      VEScanWish *wishes = calloc(_partCount, sizeof *wishes);
      NSUInteger count = 0;
      for (NSUInteger i = 0; i < _partCount; i++)
        if ([self doubtInPart: i] == doubt)
          {
            double cost = [self costOf: _parts[i].packets inPart: i];
            double tones = i + 1 < _partCount
              ? VEScanToneLikeness(&_parts[i].look, &_parts[i + 1].look)
              : 1.0;
            wishes[count++] = (VEScanWish){ i, _parts[i].packets, cost,
              cost * tones * tones };
          }
      qsort(wishes, count, sizeof *wishes, CompareWishes);
      for (NSUInteger i = 0; i < count; i++)
        {
          NSUInteger part = wishes[i].part;
          if (wishes[i].cost > budget)
            {
              /* As far as it goes, unless that is not worth it. */
              NSUInteger some = _parts[part].packets * budget
                / wishes[i].cost;
              some = [self packetsOfPart: part until:
                _reader.packets[_parts[part].packet + some].time];
              if (some * 5 > _parts[part].packets
                  && some < _parts[part].packets
                  && [self costOf: some inPart: part] <= budget)
                {
                  budget -= [self costOf: some inPart: part];
                  wanted[part] = MAX(wanted[part], some);
                  _parts[part].seen = some;
                }
              _parts[part].coarse = part + 1 >= _partCount
                || ![self isClearCut: part + 1];
              continue;
            }
          budget -= wishes[i].cost;
          _parts[part].followed = YES;
          wanted[part] = _parts[part].packets;
          if (part + 1 < _partCount)
            wanted[part + 1] = MAX(wanted[part + 1], 1);
        }
      free(wishes);
    }
  BOOL good = [self readParts: wanted selection: @"1" error: error];
  [self endRun];
  free(wanted);
  return good;
}

#pragma mark - What was found

/* What the keyframes tell where nothing between them was looked at. Another
 * view alone is no proof of a cut, the camera may have turned: there has to
 * be a moment at which the encoder needed many bytes at once. */
- (void)findCutsBetweenKeyframes
{
  const VEScanPacket *packets = _reader.packets;
  for (NSUInteger i = 1; i < _partCount; i++)
    {
      VEScanPart *part = _parts + i - 1;
      const VEScanPart *next = _parts + i;
      if (part->followed)
        continue;
      double tones = VEScanToneLikeness(&part->look, &next->look);
      double forms = VEScanFormLikeness(&part->look, &next->look);
      if (tones > 0.88 && forms > 0.5)
        continue;
      if ([self isClearCut: i])
        {
          VEScanCut cut = { packets[next->packet].time, 0.0,
            tones < 0.6 ? 0.8 : 0.7, NO };
          VEScanAppend(_cuts, _cutCount, cut);
          continue;
        }
      part->coarse = YES;
      if (tones > kClearlyOther || forms > 0.5 || _allKeys)
        continue;
      double first = 0.0, second = 0.0, usual = 0.0;
      NSUInteger largest = 0;
      for (NSUInteger j = 1; j < part->packets; j++)
        {
          double size = packets[part->packet + j].size;
          usual += size / part->packets;
          /* The first ones repair what the keyframe left out. */
          if (j < 4 || j < part->seen)
            continue;
          if (size > first)
            {
              second = first;
              first = size;
              largest = j;
            }
          else
            second = MAX(second, size);
        }
      if (largest > 0 && first > usual * 3.0 && first > second * 1.5)
        {
          VEScanCut cut = { packets[part->packet + largest].time, 0.5, 0.7,
            NO };
          VEScanAppend(_cuts, _cutCount, cut);
        }
    }
}

static int CompareCuts(const void *a, const void *b)
{
  double x = ((const VEScanCut *)a)->time, y = ((const VEScanCut *)b)->time;
  return x < y ? -1 : x > y;
}

static int CompareLights(const void *a, const void *b)
{
  double x = ((const VEScanLight *)a)->time;
  double y = ((const VEScanLight *)b)->time;
  return x < y ? -1 : x > y;
}

- (NSArray *)cutsForAnswer
{
  if (_cutCount > 1)
    qsort(_cuts, _cutCount, sizeof *_cuts, CompareCuts);
  /* A step in the middle of a mixture was the only thing in it. */
  NSUInteger left = 0;
  for (NSUInteger j = 0; j < _dissolveCount; j++)
    {
      BOOL cut = NO;
      for (NSUInteger i = 0; i < _cutCount; i++)
        cut = cut || (_cuts[i].exact && _cuts[i].time > _dissolves[j].from + 0.1
                      && _cuts[i].time < _dissolves[j].to - 0.1);
      if (!cut)
        _dissolves[left++] = _dissolves[j];
    }
  _dissolveCount = left;
  NSMutableArray *found = [NSMutableArray array];
  double before = -HUGE_VAL;
  for (NSUInteger i = 0; i < _cutCount; i++)
    {
      VEScanCut cut = _cuts[i];
      BOOL mixed = NO;
      for (NSUInteger j = 0; j < _dissolveCount; j++)
        mixed = mixed || (cut.time > _dissolves[j].from - 0.1
                          && cut.time < _dissolves[j].to + 0.1);
      for (NSDictionary *fade in _fades)
        mixed = mixed || (cut.time > [fade[@"from"] doubleValue] - 0.1
                          && cut.time < [fade[@"to"] doubleValue] + 0.1);
      if (mixed || cut.time < _from || cut.time > _to
          || cut.time - before < 0.05)
        continue;
      before = cut.time;
      NSMutableDictionary *entry = [NSMutableDictionary dictionary];
      entry[@"time"] = Rounded(cut.time);
      entry[@"within"] = Rounded(cut.within);
      entry[@"sure"] = Rounded(cut.sure);
      if (cut.within == 0.0 && _countsFromStart)
        entry[@"frame"] = @([self packetAfter: cut.time] - 1);
      [found addObject: entry];
    }
  return found;
}

/* Ranges of the pictures that were seen for which a test holds. */
- (NSArray *)rangesOfLight:(BOOL (^)(const VEScanLight *light))test
                  shortest:(double)shortest value:(BOOL)value
{
  /* A blank picture lasts until something loud comes; between two that are
   * far apart there can be a whole scene. */
  double (^lasts)(double) = ^double(double time) {
    NSUInteger i = [self packetAfter: time];
    while (i < _reader.count && !_reader.packets[i].key
           && ![self isLoud: i])
      i++;
    return i < _reader.count ? _reader.packets[i].time : _to;
  };
  NSMutableArray *found = [NSMutableArray array];
  for (NSUInteger i = 0; i < _lightCount; i++)
    {
      if (!test(_lights + i))
        continue;
      NSUInteger end = i;
      double sum = _lights[i].mean;
      while (end + 1 < _lightCount && test(_lights + end + 1)
             && (value || lasts(_lights[end].time)
                            >= _lights[end + 1].time - 0.001))
        sum += _lights[++end].mean;
      double from = MAX(_from, _lights[i].time);
      double to = MIN(_to, _lights[end].time);
      /* The last keyframe stands for what follows it. */
      if (!value)
        to = MIN(_to, lasts(_lights[end].time));
      else if (end + 1 == _lightCount)
        to = _to;
      if (to - from >= shortest)
        {
          NSMutableDictionary *entry = [NSMutableDictionary dictionary];
          entry[@"from"] = Rounded(from);
          entry[@"to"] = Rounded(to);
          entry[@"sure"] = end > i ? @0.9 : @0.6;
          if (value)
            entry[@"brightness"] = Rounded(MAX(0.0, MIN(1.0,
              (sum / (end - i + 1) - 16.0) / 219.0)));
          [found addObject: entry];
        }
      i = end;
    }
  return found;
}

- (NSArray *)areaOf:(VEScanBox)box
{
  double width = _lastPicture.width, height = _lastPicture.height;
  return @[ Rounded(box.left / width), Rounded(box.top / height),
            Rounded((box.right - box.left) / width),
            Rounded((box.bottom - box.top) / height) ];
}

/* Which small changes are a mouse pointer, and which stand alone. */
- (void)sortSmallEvents
{
  for (NSUInteger i = 0; i < _eventCount; )
    {
      NSUInteger end = i;
      while (end < _eventCount && _events[end].after == _events[i].after)
        end++;
      for (NSUInteger j = i; j < end; j++)
        {
          VEScanEvent *event = _events + j;
          event->alone = end == i + 1;
          /* The pointer leaves one place and comes to another. */
          for (NSUInteger k = i; k < end && event->small; k++)
            if (k != j && _events[k].small && !event->passing
                && _events[k].passing
                && abs(_events[k].width - event->width) <= 4
                && abs(_events[k].height - event->height) <= 4)
              event->passing = YES;
        }
      i = end;
    }
}

- (NSArray *)typingForAnswer
{
  NSMutableArray *found = [NSMutableArray array];
  int width = _lastPicture.width;
  int lineHeight = MAX(12, _lastPicture.height / 18);
  for (NSUInteger i = 0; i < _eventCount; i++)
    {
      if (_events[i].typed)
        continue;
      NSUInteger chain[400];
      int count = 0;
      VEScanBox box = _events[i].box, all = box;
      NSUInteger last = i;
      for (NSUInteger j = i; j < _eventCount && count < 400; j++)
        {
          VEScanEvent *event = _events + j;
          if (event->after - _events[last].after > 2.6)
            break;
          int height = event->box.bottom - event->box.top;
          if (event->typed || event->passing || height > lineHeight
              || !event->texture
              || event->box.right - event->box.left > width * 0.3)
            continue;
          if (count > 0)
            {
              if (event->after == _events[last].after)
                continue;
              int onward = event->box.right - box.right;
              int start = event->box.left - box.right;
              int down = event->box.bottom - box.bottom;
              BOOL same = abs(down) <= 4 && onward > 0 && start >= -14
                && start <= 14;
              BOOL newLine = down > 4 && down <= lineHeight * 2
                && event->box.left < box.left
                && event->box.left <= all.left + 14;
              if (!same && !newLine)
                continue;
            }
          chain[count++] = j;
          box = event->box;
          all = count > 1 ? Union(all, box) : box;
          last = j;
        }
      if (count < 3)
        continue;
      double from = _events[chain[0]].first, to = _events[last].last;
      if (to - from < 1.0)
        continue;
      for (int j = 0; j < count; j++)
        _events[chain[j]].typed = YES;
      [found addObject: @{ @"from": Rounded(from), @"to": Rounded(to),
        @"area": [self areaOf: all],
        @"sure": @(count >= 5 ? 0.9 : 0.7) }];
    }
  return found;
}

- (NSArray *)scrollingForAnswer
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSUInteger i = 0; i < _eventCount; i++)
    {
      VEScanEvent *event = _events + i;
      if (event->scrolled == 0.0)
        continue;
      NSString *direction = event->scrolled > 0.0 ? @"down" : @"up";
      VEScanBox box = event->box;
      NSMutableDictionary *before = [found lastObject];
      if ([before[@"direction"] isEqual: direction]
          && event->first - [before[@"to"] doubleValue] < 1.2)
        {
          NSArray *area = before[@"area"];
          double width = _lastPicture.width, height = _lastPicture.height;
          VEScanBox old = { lround([area[0] doubleValue] * width),
            lround([area[1] doubleValue] * height), 0, 0, 0 };
          old.right = old.left + lround([area[2] doubleValue] * width);
          old.bottom = old.top + lround([area[3] doubleValue] * height);
          if (Overlap(old, box) > 0.7)
            {
              before[@"to"] = Rounded(event->last);
              before[@"area"] = [self areaOf: Union(old, box)];
              before[@"sure"] = @0.95;
              continue;
            }
        }
      [found addObject: [NSMutableDictionary dictionaryWithDictionary:
        @{ @"from": Rounded(event->first), @"to": Rounded(event->last),
           @"area": [self areaOf: box], @"direction": direction,
           @"sure": @0.7 }]];
    }
  return found;
}

- (NSArray *)windowsForAnswer
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSUInteger i = 0; i < _eventCount; i++)
    {
      VEScanEvent *event = _events + i;
      if (event->windows == 0)
        continue;
      /* A film that plays there changes before and after as well. */
      BOOL moving = NO;
      for (NSUInteger j = 0; j < _eventCount && !moving; j++)
        moving = j != i && !_events[j].small
          && Overlap(_events[j].box, event->box) > 0.5
          && Area(_events[j].box) > Area(event->box) * 0.5
          && (event->windows > 0
                ? _events[j].after < event->after
                    && _events[j].after > event->after - 1.1
                : _events[j].after > event->after
                    && _events[j].after < event->after + 1.1);
      if (moving)
        continue;
      [found addObject: @{ @"time": Rounded(event->time),
        @"within": Rounded(event->within),
        @"area": [self areaOf: event->box],
        @"what": event->windows > 0 ? @"appears" : @"goes",
        @"sure": @0.85 }];
    }
  return found;
}

/* Whether an event counts as something that happens. */
- (BOOL)matters:(const VEScanEvent *)event
{
  return !event->passing && (!event->small || event->typed || event->alone);
}

- (NSArray *)activityForAnswer
{
  typedef struct { double from, to; VEScanBox box; int count; } Place;
  Place *places = NULL;
  NSUInteger count = 0;
  double all = (double)_lastPicture.width * _lastPicture.height;
  for (NSUInteger i = 0; i < _eventCount; i++)
    {
      const VEScanEvent *event = _events + i;
      if (![self matters: event])
        continue;
      Place *best = NULL;
      double least = HUGE_VAL;
      for (NSUInteger j = 0; j < count; j++)
        {
          if (event->first - places[j].to > 2.1)
            continue;
          double both = Area(Union(places[j].box, event->box));
          double larger = MAX(Area(places[j].box), Area(event->box));
          if (both < least && (both < all * 0.06 || both < larger * 1.5))
            {
              least = both;
              best = places + j;
            }
        }
      if (best != NULL)
        {
          best->box = Union(best->box, event->box);
          best->from = MIN(best->from, event->first);
          best->to = MAX(best->to, event->last);
          best->count++;
        }
      else
        {
          Place place = { event->first, event->last, event->box, 1 };
          VEScanAppend(places, count, place);
        }
    }
  NSMutableArray *found = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++)
    [found addObject: @{ @"from": Rounded(places[i].from),
      @"to": Rounded(places[i].to), @"area": [self areaOf: places[i].box],
      @"sure": @(places[i].count > 2 ? 0.9 : 0.7) }];
  free(places);
  [found sortUsingComparator: ^NSComparisonResult(id a, id b) {
    return [a[@"from"] compare: b[@"from"]];
  }];
  return found;
}

/* The ranges in which nothing changes that matters. */
- (NSArray *)stillsForAnswer
{
  NSMutableArray *found = [NSMutableArray array];
  const VEScanPacket *packets = _reader.packets;
  __block double begin = _from;
  __block BOOL passing = NO;
  void (^add)(double) = ^(double end) {
    if (end - begin >= kShortestStill)
      [found addObject: @{ @"from": Rounded(begin), @"to": Rounded(end),
        @"frozen": @(!passing), @"sure": passing ? @0.8 : @0.95 }];
  };
  /* Quick has not seen what the loud packets changed. A camera is never
   * still in between, its noise is loud. */
  BOOL bySize = !_allKeys && (!_screen || _depth == VEScanQuick);
  NSUInteger event = 0, part = 0;
  for (NSUInteger i = 0; i < _reader.count; i++)
    {
      while (part + 1 < _partCount && _parts[part + 1].packet <= i)
        part++;
      double time = packets[i].time;
      BOOL loud = _calm[i] == 0 ? [self isLoud: i] : _calm[i] == 2;
      if (!loud)
        {
          /* A keyframe can bring another picture without being loud. */
          if (_calm[i] == 0
              && i == _parts[part].packet && part > 0 && !_allKeys
              && _parts[part].changed > 0.0005 && bySize)
            {
              BOOL louder = NO;
              for (NSUInteger j = _parts[part - 1].packet; j < i; j++)
                louder = louder || [self isLoud: j];
              if (!louder)
                {
                  add(time);
                  begin = time;
                  passing = NO;
                }
            }
          continue;
        }
      BOOL breaks = bySize || _parts[part].coarse;
      while (event < _eventCount && _events[event].after < time - 0.0005)
        event++;
      if (!breaks)
        {
          passing = YES;
          for (NSUInteger j = event; j < _eventCount
               && _events[j].before < time; j++)
            breaks = breaks || ([self matters: _events + j]
                                && time >= _events[j].first - 0.0005
                                && time <= _events[j].last + 0.0005);
        }
      if (!breaks)
        continue;
      add(MIN(time, _to));
      begin = MAX(_from, time);
      passing = NO;
    }
  add(_to);
  return found;
}

- (NSArray *)movesForAnswer
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSUInteger i = 0; i < _moveCount; i++)
    {
      const VEScanMove *move = _moves + i;
      if (move->count < 5 || move->lost * 4 > move->count)
        continue;
      double x = 0.0, y = 0.0, wayX = 0.0, wayY = 0.0;
      for (int j = 0; j < move->count; j++)
        {
          x += move->right[j];
          y += move->down[j];
          wayX += fabs(move->right[j]);
          wayY += fabs(move->down[j]);
        }
      /* Back and forth around an even movement. */
      int turns = 0;
      double off = 0.0, side = 0.0;
      for (int j = 0; j < move->count; j++)
        {
          double dx = move->right[j] - x / move->count;
          double dy = move->down[j] - y / move->count;
          double d = wayX >= wayY ? dx : dy;
          off += hypot(dx, dy) / move->count;
          turns += j > 0 && d * side < 0.0;
          side = d;
        }
      NSString *what = nil, *direction = nil;
      BOOL across = fabs(x) >= fabs(y);
      double far = across ? fabs(x) : fabs(y);
      double way = across ? wayX : wayY;
      /* In parts of the picture for each second. */
      if (far / move->seconds > 0.05 && far > way * 0.8
          && off < far / move->count * 0.6)
        {
          what = @"pan";
          /* The picture moves against the camera. */
          direction = across ? (x < 0.0 ? @"right" : @"left")
            : (y < 0.0 ? @"down" : @"up");
        }
      else if (off > 0.0018 && turns >= 2)
        what = @"shake";
      if (what == nil)
        continue;
      double from = move->from;
      double to = from + move->seconds;
      NSMutableDictionary *before = [found lastObject];
      if (before != nil && [before[@"what"] isEqual: what]
          && (direction == nil || [before[@"direction"] isEqual: direction])
          && [before[@"part"] unsignedIntegerValue] == i - 1
          && ![self isCutFrom: [before[@"to"] doubleValue] to: from])
        {
          before[@"to"] = Rounded(to);
          before[@"sure"] = @0.9;
          before[@"part"] = @(i);
          continue;
        }
      NSMutableDictionary *entry = [NSMutableDictionary dictionary];
      entry[@"from"] = Rounded(from);
      entry[@"to"] = Rounded(to);
      entry[@"what"] = what;
      entry[@"sure"] = @0.7;
      entry[@"part"] = @(i);
      if (direction != nil)
        entry[@"direction"] = direction;
      [found addObject: entry];
    }
  /* A single trembling is as often a thing that moves as the camera. */
  for (NSUInteger i = [found count]; i-- > 0; )
    {
      NSMutableDictionary *entry = found[i];
      if ([entry[@"what"] isEqual: @"shake"]
          && [entry[@"sure"] doubleValue] < 0.8)
        [found removeObjectAtIndex: i];
      else
        [entry removeObjectForKey: @"part"];
    }
  return found;
}

- (BOOL)isCutFrom:(double)from to:(double)to
{
  for (NSUInteger i = 0; i < _cutCount; i++)
    if (_cuts[i].time > from && _cuts[i].time <= to + 0.0005)
      return YES;
  return NO;
}

/* Shots that show the same, from what the keyframes look like. */
- (NSArray *)viewsForAnswer:(NSArray *)cuts
{
  NSMutableArray<NSNumber *> *borders = [NSMutableArray array];
  for (NSDictionary *cut in cuts)
    [borders addObject: cut[@"time"]];
  for (NSUInteger i = 0; i < _dissolveCount; i++)
    [borders addObject:
      Rounded((_dissolves[i].from + _dissolves[i].to) / 2.0)];
  for (NSDictionary *fade in _fades)
    [borders addObject: Rounded(([fade[@"from"] doubleValue]
                                 + [fade[@"to"] doubleValue]) / 2.0)];
  [borders sortUsingSelector: @selector(compare:)];
  [borders addObject: Rounded(_to)];

  typedef struct { double from, to; const VEScanLook *looks[3]; int count,
                   group; } Shot;
  NSUInteger count = [borders count], part = 0;
  Shot *shots = calloc(count, sizeof *shots);
  double from = _from;
  for (NSUInteger i = 0; i < count; i++)
    {
      Shot *shot = shots + i;
      shot->from = from;
      shot->to = [borders[i] doubleValue];
      shot->group = i;
      from = shot->to;
      for (; part < _partCount && _parts[part].look.time < shot->to - 0.0005;
           part++)
        {
          if (_parts[part].look.time < shot->from - 0.0005
              || _parts[part].look.black > 0.9)
            continue;
          shot->looks[MIN(shot->count, 2)] = &_parts[part].look;
          shot->count = MIN(shot->count + 1, 3);
        }
    }
  NSMutableArray *found = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++)
    {
      if (shots[i].group != (int)i)
        continue;
      NSMutableArray *ranges = [NSMutableArray array];
      double least = 1.0;
      for (NSUInteger j = i + 1; j < count; j++)
        {
          /* Before and after a dissolve lies the same view when it was none. */
          if (j == i + 1 && ![[cuts valueForKey: @"time"]
                               containsObject: borders[i]])
            continue;
          double best = 0.0;
          for (int a = 0; a < shots[i].count; a++)
            for (int b = 0; b < shots[j].count; b++)
              if (VEScanToneLikeness(shots[i].looks[a], shots[j].looks[b])
                    > 0.85)
                best = MAX(best, VEScanFormLikeness(shots[i].looks[a],
                                                    shots[j].looks[b]));
          if (best < 0.85)
            continue;
          if ([ranges count] == 0)
            [ranges addObject: @[ Rounded(shots[i].from),
                                  Rounded(shots[i].to) ]];
          [ranges addObject: @[ Rounded(shots[j].from),
                                Rounded(shots[j].to) ]];
          shots[j].group = i;
          least = MIN(least, best);
        }
      if ([ranges count] > 0)
        [found addObject: @{ @"ranges": ranges, @"sure": Rounded(least) }];
    }
  free(shots);
  return found;
}

#pragma mark - The whole scan

- (NSMutableDictionary *)answer
{
  if (_lightCount > 1)
    qsort(_lights, _lightCount, sizeof *_lights, CompareLights);
  if (!_screen)
    [self findCutsBetweenKeyframes];
  NSMutableDictionary *answer = [NSMutableDictionary dictionary];
  answer[@"version"] = @(kVersion);
  answer[@"depth"] = VEScanDepthName(_depth);
  answer[@"from"] = Rounded(_from);
  answer[@"to"] = Rounded(_to);
  answer[@"width"] = @(_reader.width);
  answer[@"height"] = @(_reader.height);
  answer[@"framesPerSecond"] = Rounded(_reader.framesPerSecond);
  if (_screenSure > 0.0)
    answer[@"looksLike"] = @{ @"kind": _screen ? @"screen" : @"camera",
                              @"sure": Rounded(_screenSure) };
  answer[@"colors"] = [self colors];
  NSArray *cuts = [self cutsForAnswer];
  answer[@"cuts"] = cuts;
  answer[@"black"] = [self rangesOfLight: ^BOOL(const VEScanLight *light) {
    return light->black > 0.98;
  } shortest: 0.04 value: NO];
  answer[@"white"] = [self rangesOfLight: ^BOOL(const VEScanLight *light) {
    return light->white > 0.98;
  } shortest: 0.04 value: NO];
  answer[@"stills"] = [self stillsForAnswer];
  answer[@"views"] = [self viewsForAnswer: cuts];
  /* Where keyframes are far apart, more than one thing may hide. */
  for (NSUInteger i = 0; i < _partCount && !_screen; i++)
    if (!_parts[i].followed
        && _reader.packets[_parts[i].packet + _parts[i].packets - 1].time
             - _reader.packets[_parts[i].packet].time > kFarApart)
      _parts[i].coarse = YES;
  NSMutableArray *coarse = [NSMutableArray array];
  for (NSUInteger i = 0; i < _partCount; i++)
    if (_parts[i].coarse)
      [coarse addObject: @[
        Rounded(_reader.packets[_parts[i].packet + _parts[i].seen].time),
        Rounded(i + 1 < _partCount
                  ? _reader.packets[_parts[i + 1].packet].time : _to) ]];
  answer[@"coarse"] = coarse;
  if (_screen)
    {
      [self sortSmallEvents];
      if (_depth > VEScanQuick)
        {
          answer[@"typing"] = [self typingForAnswer];
          answer[@"scrolling"] = [self scrollingForAnswer];
          answer[@"stills"] = [self stillsForAnswer];
        }
      answer[@"windows"] = [self windowsForAnswer];
      answer[@"activity"] = [self activityForAnswer];
      return answer;
    }
  answer[@"dark"] = [self rangesOfLight: ^BOOL(const VEScanLight *light) {
    return light->mean < 45.0 && light->high < 85.0 && light->black <= 0.98;
  } shortest: kShortestLight value: YES];
  answer[@"bright"] = [self rangesOfLight: ^BOOL(const VEScanLight *light) {
    return light->white > 0.35 && light->mean > 170.0 && light->white <= 0.98;
  } shortest: kShortestLight value: YES];
  if (_depth > VEScanQuick)
    {
      answer[@"camera"] = [self movesForAnswer];
      answer[@"fades"] = _fades;
    }
  if (_depth > VEScanQuick)
    {
      NSMutableArray *dissolves = [NSMutableArray array];
      for (NSUInteger i = 0; i < _dissolveCount; i++)
        if (![self isFadeAt: (_dissolves[i].from + _dissolves[i].to) / 2.0])
          [dissolves addObject: @{ @"from": Rounded(_dissolves[i].from),
            @"to": Rounded(_dissolves[i].to),
            @"sure": Rounded(_dissolves[i].sure) }];
      answer[@"dissolves"] = dissolves;
    }
  return answer;
}

- (BOOL)isFadeAt:(double)time
{
  for (NSDictionary *fade in _fades)
    if (time > [fade[@"from"] doubleValue] - 0.5
        && time < [fade[@"to"] doubleValue] + 0.5)
      return YES;
  return NO;
}

- (NSArray *)colors
{
  double all = 0.0;
  NSMutableArray *found = [NSMutableArray array];
  Bin *bins = (Bin *)[_colorBins mutableBytes];
  for (int i = 0; i < 4096; i++)
    all += bins[i].count;
  for (int turn = 0; turn < 5 && all > 0.0; turn++)
    {
      int most = 0;
      for (int i = 1; i < 4096; i++)
        if (bins[i].count > bins[most].count)
          most = i;
      Bin sum = { 0, 0.0, 0.0, 0.0 };
      /* The neighbours are the same color to the eye. */
      for (int y = MAX(0, (most >> 8) - 1); y <= MIN(15, (most >> 8) + 1);
           y++)
        for (int b = MAX(0, (most >> 4 & 15) - 1);
             b <= MIN(15, (most >> 4 & 15) + 1); b++)
          for (int r = MAX(0, (most & 15) - 1);
               r <= MIN(15, (most & 15) + 1); r++)
            {
              Bin *bin = bins + (y << 8 | b << 4 | r);
              sum.count += bin->count;
              sum.y += bin->y;
              sum.cb += bin->cb;
              sum.cr += bin->cr;
              memset(bin, 0, sizeof *bin);
            }
      if (sum.count < all * 0.05)
        break;
      double y = (sum.y / sum.count - 16.0) * 255.0 / 219.0;
      double b = sum.cb / sum.count - 128.0, r = sum.cr / sum.count - 128.0;
      BOOL large = _reader.height > 576;
      double red = y + (large ? 1.793 : 1.596) * r;
      double green = y - (large ? 0.213 : 0.392) * b
        - (large ? 0.533 : 0.813) * r;
      double blue = y + (large ? 2.112 : 2.017) * b;
      [found addObject: @{ @"color": [NSString stringWithFormat:
          @"#%02x%02x%02x", (int)MAX(0, MIN(255, lround(red))),
          (int)MAX(0, MIN(255, lround(green))),
          (int)MAX(0, MIN(255, lround(blue)))],
        @"share": Rounded(sum.count / all) }];
    }
  return found;
}

- (void)countColors:(const VEScanPicture *)picture
{
  Bin *bins = (Bin *)[_colorBins mutableBytes];
  int half = picture->width / 2;
  for (int row = 0; row < picture->height / 2; row++)
    for (int x = 0; x < half; x++)
      {
        int y = picture->y[row * 2 * picture->width + x * 2];
        int b = picture->cb[row * half + x], r = picture->cr[row * half + x];
        Bin *bin = bins + ((y >> 4) << 8 | (b >> 4) << 4 | r >> 4);
        bin->count++;
        bin->y += y;
        bin->cb += b;
        bin->cr += r;
      }
}

static int CompareDoubles(const void *a, const void *b)
{
  double x = *(const double *)a, y = *(const double *)b;
  return x < y ? -1 : x > y;
}

/* A screen has areas of one shade, a camera has none. Titles and
 * flashes in a film of a camera look like a screen, so that not the usual
 * picture decides but one that is less even than most. */
- (void)decideKind
{
  double *flat = malloc(_partCount * sizeof(double));
  NSUInteger seen = 0;
  for (NSUInteger i = 0; i < _partCount; i++)
    if (_parts[i].look.black < 0.98)
      flat[seen++] = _parts[i].look.flat / (1.0 - _parts[i].look.black);
  if (seen > 0)
    qsort(flat, seen, sizeof(double), CompareDoubles);
  double usual = seen > 0 ? flat[seen * 3 / 10] : 0.0;
  free(flat);
  _screen = usual > 0.3;
  _screenSure = seen == 0 || (usual > 0.25 && usual < 0.35) ? 0.0 : 0.95;
}

- (NSDictionary *)scanFile:(NSString *)path error:(NSError **)error
{
  _reader = [[VEPictureScanReader alloc] initWithPath: path from: _from
                                                   to: _to task: _task
                                                error: error];
  if (_reader == nil)
    return nil;
  const VEScanPacket *packets = _reader.packets;
  NSUInteger count = _reader.count;
  _countsFromStart = _from <= 0.0;
  _from = MAX(_from, packets[0].time);
  double end = packets[count - 1].time;
  _to = _to > _from ? MIN(_to, end) : end;
  _fades = [NSMutableArray new];
  _colorBins = [[NSMutableData alloc] initWithLength: 4096 * sizeof(Bin)];
  _calm = calloc(count, 1);
  [self divide];

  /* As if it were a screen, until its pictures tell. */
  _screen = YES;
  [self findLoudness];
  NSRange *ranges = calloc(_partCount, sizeof *ranges);
  for (NSUInteger i = 0; i < _partCount; i++)
    ranges[i] = NSMakeRange(_parts[i].packet, 1);
  __block NSUInteger part = 0;
  BOOL good = [_reader readRanges: ranges count: _partCount selection: @"1"
    picture: ^(const VEScanPicture *picture) {
      while (part + 1 < _partCount && picture->time
               > packets[_parts[part].packet].time + 0.002)
        part++;
      VEScanLookAt(picture, &_parts[part].look);
      [self noteLight: &_parts[part].look];
      if (_parts[part].look.black < 0.98 && _parts[part].look.white < 0.98)
        [self countColors: picture];
      VEScanBox box;
      if (_last != NULL)
        VEScanChanges(&_lastPicture, picture, &box, 1,
                      &_parts[part].changed);
      if (_parts[part].look.flat > 0.25 * (1.0 - _parts[part].look.black))
        [self followScreen: picture];
      else
        [self rememberPicture: picture];
    } error: error];
  free(ranges);
  if (!good)
    return nil;

  [self decideKind];
  [self findLoudness];
  if (!_screen || (_depth > VEScanQuick && !_allKeys))
    [self forgetEvents];
  if (_depth > VEScanQuick && !(_screen && _allKeys)
      && !(_screen ? [self lookCloserAtScreen: error]
                   : [self lookCloserAtCamera: error]))
    return nil;
  return [self answer];
}

- (void)forgetEvents
{
  for (NSUInteger i = 0; i < _eventCount; i++)
    free(_events[i].under);
  _eventCount = 0;
  _cutCount = 0;
  free(_last);
  _last = NULL;
}

- (instancetype)initFrom:(double)from to:(double)to depth:(VEScanDepth)depth
                    task:(VEBackgroundTask *)task
{
  self = [super init];
  if (self != nil)
    {
      _from = MAX(0.0, from);
      _to = to;
      _depth = depth;
      _task = [task retain];
    }
  return self;
}

+ (NSString *)nameForFile:(NSString *)path from:(double)from to:(double)to
                    depth:(VEScanDepth)depth
{
  return [VEPictureScanStore nameForFile: path question:
    [NSString stringWithFormat: @"picture %d %@ %.3f %.3f", kVersion,
              VEScanDepthName(depth), MAX(0.0, from), to > from ? to : 0.0]];
}

+ (NSDictionary *)keptScanOfFile:(NSString *)path
                            from:(double)from to:(double)to
                           depth:(VEScanDepth)depth
{
  return [VEPictureScanStore answerNamed:
    [self nameForFile: path from: from to: to depth: depth]];
}

+ (NSDictionary *)scanOfFile:(NSString *)path from:(double)from to:(double)to
                       depth:(VEScanDepth)depth task:(VEBackgroundTask *)task
                       error:(NSError **)error
{
  /* Named before it is read, so that a file that is written meanwhile does
   * not get the answer of the old one. */
  NSString *name = [self nameForFile: path from: from to: to depth: depth];
  NSDictionary *answer = [VEPictureScanStore answerNamed: name];
  if (answer != nil)
    return answer;
  VEPictureScan *scan = [[self alloc] initFrom: from to: to depth: depth
                                          task: task];
  answer = [scan scanFile: path error: error];
  [scan release];
  if (answer != nil && ![task isCancelled])
    [VEPictureScanStore keepAnswer: answer named: name];
  return [task isCancelled] ? nil : answer;
}

@end

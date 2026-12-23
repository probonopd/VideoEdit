/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentFootage.h"
#import "VEAgentReaderPrivate.h"

#import "VEClip+Frame.h"
#import "VEClip+Keystrokes.h"
#import "VEClip+Zoom.h"
#import "VEInputEvents.h"

#include <math.h>

NSArray<NSArray<NSNumber *> *> *VEAgentUnion (
  NSArray<NSArray<NSNumber *> *> *ranges, double gap)
{
  NSArray *sorted = [ranges sortedArrayUsingComparator:
    ^NSComparisonResult (NSArray *a, NSArray *b) {
      return [a[0] compare: b[0]];
    }];
  NSMutableArray *result = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in sorted)
    {
      NSArray<NSNumber *> *last = [result lastObject];
      if (last != nil
          && [range[0] doubleValue] <= [last[1] doubleValue] + gap)
        [result replaceObjectAtIndex: [result count] - 1 withObject:
          @[ last[0], @(MAX ([last[1] doubleValue],
                             [range[1] doubleValue])) ]];
      else
        [result addObject: range];
    }
  return result;
}

NSArray<NSArray<NSNumber *> *> *VEAgentIntersection (
  NSArray<NSArray<NSNumber *> *> *a, NSArray<NSArray<NSNumber *> *> *b)
{
  NSMutableArray *result = [NSMutableArray array];
  NSUInteger i = 0, j = 0;
  while (i < [a count] && j < [b count])
    {
      double from = MAX ([a[i][0] doubleValue], [b[j][0] doubleValue]);
      double to = MIN ([a[i][1] doubleValue], [b[j][1] doubleValue]);
      if (to > from)
        [result addObject: @[ @(from), @(to) ]];
      if ([a[i][1] doubleValue] < [b[j][1] doubleValue])
        i++;
      else
        j++;
    }
  return result;
}

NSArray<NSArray<NSNumber *> *> *VEAgentComplement (
  NSArray<NSArray<NSNumber *> *> *ranges, double from, double to)
{
  NSMutableArray *result = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    {
      if ([range[0] doubleValue] > from)
        [result addObject: @[ @(from), @(MIN (to, [range[0] doubleValue])) ]];
      from = MAX (from, [range[1] doubleValue]);
      if (from >= to)
        return result;
    }
  if (to > from)
    [result addObject: @[ @(from), @(to) ]];
  return result;
}

@implementation VEAgentFootage
{
  VEClip *_clip;
  NSString *_kind;
  NSDictionary *_words;
  NSString *_path;
  NSString *_trackName;
  BOOL _isOnStoryline;
  BOOL _isSeen;
  BOOL _isHeard;
  double _mediaLength;
  double _from;
  double _to;
  NSSize _pictureSize;
  NSSize _frameSize;
}

@synthesize clip = _clip, kind = _kind, words = _words, path = _path;
@synthesize trackName = _trackName, isOnStoryline = _isOnStoryline;
@synthesize isSeen = _isSeen, isHeard = _isHeard, mediaLength = _mediaLength;
@synthesize from = _from, to = _to;

- (void)dealloc
{
  [_clip release];
  [_kind release];
  [_words release];
  [_path release];
  [_trackName release];
  [super dealloc];
}

+ (instancetype)footageOfClip:(VEClip *)clip onTrack:(VETrack *)track
                    inProject:(VEProject *)project silent:(BOOL)silent
{
  VEAgentFootage *footage = [[self new] autorelease];
  VEMediaAsset *asset = clip.isTitleClip ? nil
    : [project assetWithID: clip.assetID];
  footage->_clip = [clip copy];
  footage->_kind = [[VEAgentReader kindOfClip: clip inProject: project] copy];
  footage->_words =
    [[VEAgentReader wordsOfClip: clip inProject: project] copy];
  footage->_path = asset.fileExists ? [[asset.fileURL path] copy] : nil;
  footage->_trackName = [[project.timeline nameForTrack: track] copy];
  footage->_isOnStoryline = track == project.timeline.mainTrack;
  footage->_isSeen = track.mediaType == VETrackMediaTypeVideo
    && (clip.opacity > 0.0 || !clip.opacityKeyframes.isEmpty);
  footage->_isHeard = !silent && !clip.muted && !clip.isFrozen
    && (clip.volume > 0.0 || !clip.volumeKeyframes.isEmpty)
    && asset != nil
    && (asset.hasAudio || asset.mediaType == VEMediaTypeAudio);
  footage->_mediaLength = asset.durationSeconds;
  footage->_pictureSize = NSMakeSize (asset.width, asset.height);
  footage->_frameSize =
    NSMakeSize (project.settings.width, project.settings.height);
  footage->_from = clip.timelineStart;
  footage->_to = clip.timelineEnd;
  return footage;
}

+ (NSArray<VEAgentFootage *> *)footageOfProject:(VEProject *)project
                                           from:(double)from to:(double)to
                                           clip:(VEClip *)only
{
  BOOL solo = NO;
  for (VETrack *track in project.timeline.tracks)
    solo = solo || (track.soloed && track.kind != VETrackKindTitles);
  NSMutableArray<VEAgentFootage *> *all = [NSMutableArray array];
  for (VETrack *track in project.timeline.tracks)
    for (VEClip *clip in track.clips)
      {
        if (clip.timelineStart >= to || clip.timelineEnd <= from
            || (only != nil && clip != only))
          continue;
        VEAgentFootage *footage =
          [self footageOfClip: clip onTrack: track inProject: project
                       silent: track.muted || (solo && !track.soloed)];
        footage->_from = MAX (from, clip.timelineStart);
        footage->_to = MIN (to, clip.timelineEnd);
        [all addObject: footage];
      }
  [all sortUsingComparator:
    ^NSComparisonResult (VEAgentFootage *a, VEAgentFootage *b) {
      if (a.isOnStoryline != b.isOnStoryline && a.from == b.from)
        return a.isOnStoryline ? NSOrderedAscending : NSOrderedDescending;
      return [@(a.from) compare: @(b.from)];
    }];
  return all;
}

- (BOOL)hasMovingPicture
{
  return _isSeen && _path != nil && !_clip.isFrozen
    && [_kind isEqualToString: @"video"];
}

#pragma mark - Times

- (NSNumber *)filmTime:(double)mediaTime
{
  double time = [_clip timelineTimeAtSourceTime: mediaTime];
  return isnan (time) || time < _from - 1e-6 || time > _to + 1e-6 ? nil
    : @(time);
}

/* The part of a stretch of the media that is in the film, or nil. */
- (NSArray<NSNumber *> *)filmRangeFrom:(double)begin to:(double)end
{
  if (_clip.isFrozen)
    return nil;
  double first = [_clip sourceTimeAtTimelineTime: _from];
  double last = [_clip sourceTimeAtTimelineTime: _to];
  begin = MAX (begin, MIN (first, last));
  end = MIN (end, MAX (first, last));
  if (end <= begin)
    return nil;
  double a = [_clip timelineTimeAtSourceTime: begin];
  double b = [_clip timelineTimeAtSourceTime: end];
  if (isnan (a) || isnan (b))
    return nil;
  return @[ @(MAX (_from, MIN (a, b))), @(MIN (_to, MAX (a, b))) ];
}

- (NSArray<NSArray<NSNumber *> *> *)filmRanges:
    (NSArray<NSArray<NSNumber *> *> *)ranges
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    {
      NSArray *shown = [self filmRangeFrom: [range[0] doubleValue]
                                        to: [range[1] doubleValue]];
      if (shown != nil)
        [found addObject: shown];
    }
  /* The media may run backwards. */
  NSMutableArray *rounded = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in VEAgentUnion (found, 0.0))
    [rounded addObject: @[ VEAgentTime ([range[0] doubleValue]),
                           VEAgentTime ([range[1] doubleValue]) ]];
  return rounded;
}

/* What goes the other way in a clip that is played backwards. */
static id Turned (NSString *key, id value)
{
  NSDictionary *other = @{ @"up": @"down", @"down": @"up", @"left": @"right",
                           @"right": @"left", @"appears": @"goes",
                           @"goes": @"appears" };
  BOOL turns = [key isEqualToString: @"direction"]
    || [key isEqualToString: @"what"];
  return turns ? (other[value] ?: value) : value;
}

- (NSArray<NSDictionary *> *)filmEntries:(NSArray<NSDictionary *> *)entries
{
  NSMutableArray *found = [NSMutableArray array];
  double speed = _clip.speed > 0.0 ? _clip.speed : 1.0;
  for (NSDictionary *entry in entries)
    {
      NSMutableDictionary *shown = [NSMutableDictionary dictionary];
      double middle = 0.0;
      if (entry[@"from"] != nil)
        {
          NSArray<NSNumber *> *range =
            [self filmRangeFrom: [entry[@"from"] doubleValue]
                             to: [entry[@"to"] doubleValue]];
          if (range == nil)
            continue;
          shown[@"from"] = VEAgentTime ([range[0] doubleValue]);
          shown[@"to"] = VEAgentTime ([range[1] doubleValue]);
          middle = ([range[0] doubleValue] + [range[1] doubleValue]) / 2.0;
        }
      if (entry[@"time"] != nil)
        {
          NSNumber *time = [self filmTime: [entry[@"time"] doubleValue]];
          if (time == nil)
            continue;
          middle = [time doubleValue];
          shown[@"time"] = VEAgentTime (middle);
        }
      for (NSString *key in entry)
        {
          id value = entry[key];
          /* "frame" counts the frames of the media, which say nothing in
           * the film. */
          if (shown[key] != nil || [key isEqualToString: @"frame"]
              || [key isEqualToString: @"area"])
            continue;
          if ([key isEqualToString: @"within"])
            value = VEAgentTime ([value doubleValue] / speed);
          /* A scan that was kept in a file has numbers for yes and no. */
          else if ([key isEqualToString: @"frozen"])
            value = [value boolValue] ? @YES : @NO;
          else if (_clip.isReversed)
            value = Turned (key, value);
          shown[key] = value;
        }
      NSArray *area = entry[@"area"] == nil ? nil
        : [self frameArea: entry[@"area"] atTime: middle];
      if (area != nil)
        shown[@"area"] = area;
      [found addObject: shown];
    }
  [found sortUsingComparator:
    ^NSComparisonResult (NSDictionary *a, NSDictionary *b) {
      return [a[@"from"] ?: a[@"time"] compare: b[@"from"] ?: b[@"time"]];
    }];
  return found;
}

#pragma mark - Places

- (NSArray<NSNumber *> *)frameArea:(NSArray<NSNumber *> *)area
                            atTime:(double)filmTime
{
  /* Where a picture that is turned shows something is left unsaid. */
  if (_pictureSize.width <= 0.0 || _pictureSize.height <= 0.0
      || _clip.rotationDegrees != 0.0 || !_clip.rotationKeyframes.isEmpty)
    return nil;
  NSRect part = NSMakeRect ([area[0] doubleValue], [area[1] doubleValue],
                            [area[2] doubleValue], [area[3] doubleValue]);
  if (_clip.flipHorizontal)
    part.origin.x = 1.0 - NSMaxX (part);
  if (_clip.flipVertical)
    part.origin.y = 1.0 - NSMaxY (part);
  NSRect fitted = [VEClip areaOfFrameOfSize: _frameSize showingPicture: part
                                     ofSize: _pictureSize
                                   covering: [_clip coversFrame]];
  double time = filmTime - _clip.timelineStart;
  double scale = _clip.scaleKeyframes.isEmpty ? 1.0
    : [_clip.scaleKeyframes valueAtTime: time];
  double x = _clip.positionXKeyframes.isEmpty ? 0.0
    : [_clip.positionXKeyframes valueAtTime: time] / _frameSize.width;
  double y = _clip.positionYKeyframes.isEmpty ? 0.0
    : [_clip.positionYKeyframes valueAtTime: time] / _frameSize.height;
  NSRect seen = NSIntersectionRect (NSMakeRect (0.0, 0.0, 1.0, 1.0),
    NSMakeRect (0.5 + (NSMinX (fitted) - 0.5) * scale + x,
                0.5 + (NSMinY (fitted) - 0.5) * scale + y,
                NSWidth (fitted) * scale, NSHeight (fitted) * scale));
  if (NSWidth (seen) <= 0.0 && NSWidth (part) > 0.0)
    return nil;
  return @[ VEAgentRounded (NSMinX (seen), 3),
            VEAgentRounded (NSMinY (seen), 3),
            VEAgentRounded (NSWidth (seen), 3),
            VEAgentRounded (NSHeight (seen), 3) ];
}

- (VEInputEvents *)events
{
  return _path == nil || ![_kind isEqualToString: @"video"] ? nil
    : [VEInputEvents eventsWithContentsOfFile:
        [VEInputEvents pathForRecording: _path]];
}

@end

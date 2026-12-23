/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

#import "TimelineController+Suggestions.h"
#import "VEAgentFootage.h"
#import "VEAgentJobs.h"
#import "VEAgentShotList.h"
#import "VEBackgroundTask.h"
#import "VEInputEvents.h"
#import "VEPictureScan.h"
#import "VESoundScan.h"
#import "VEWaitingFinder.h"

#include <math.h>

/* What an assistant can take in at once. */
static const NSUInteger kCharacters = 9500;
static const NSUInteger kEntries = 200;
/* A trimmed clip must not mean another scan, so the part of a file that is
 * looked at begins and ends at whole minutes. */
static const double kScanStep = 60.0;

@implementation VEAgentReader (Analyze)

+ (NSArray<NSDictionary *> *)analyzeMethods
{
  return @[
    @{ @"name": @"analyze", @"tool": @"analyze",
       @"description":
         @"What happens in the film, in words instead of pictures, found "
         @"without any AI model: \"shots\" is a shot list of clips with cuts, "
         @"activity and its place on the screen, windows, typing, stillness, "
         @"speech, music and silence; \"picture\" and \"sound\" are "
         @"everything that was found, for a closer look at a short range; "
         @"\"waiting\" and \"clicks\" are for recordings of the screen. All "
         @"times are of the film, all areas parts of its frame from the top "
         @"left. A job; asking again for the same is quick.",
       @"inputSchema": VEAgentParameters (@{
         @"what": VEAgentWordSchema (
           @[ @"shots", @"picture", @"sound", @"waiting", @"clicks" ],
           @"What to look for; shots without it."),
         @"clip": VEAgentTextSchema (@"Only this clip."),
         @"from": VEAgentTimeSchema (@"Where in the film to begin."),
         @"to": VEAgentTimeSchema (@"Where in the film to end."),
         @"depth": VEAgentWordSchema (@[ @"quick", @"normal", @"exact" ],
           @"How closely to look at the picture; each takes longer than the "
           @"one before it. normal without it, exact names the frame of a "
           @"cut.") }, nil) } ];
}

#pragma mark - Scans

/* The scan of the picture of a file is of the part that the film uses. */
+ (void)partOfFile:(NSString *)path
         inFootage:(NSArray<VEAgentFootage *> *)footage
              from:(double *)from to:(double *)to
{
  double length = 0.0;
  *from = INFINITY;
  *to = 0.0;
  for (VEAgentFootage *item in footage)
    if ([item.path isEqualToString: path] && item.hasMovingPicture)
      {
        double a = [item.clip sourceTimeAtTimelineTime: item.from];
        double b = [item.clip sourceTimeAtTimelineTime: item.to];
        *from = MIN (*from, MIN (a, b));
        *to = MAX (*to, MAX (a, b));
        length = item.mediaLength;
      }
  *from = MAX (0.0, floor (*from / kScanStep) * kScanStep);
  *to = ceil (*to / kScanStep) * kScanStep;
  /* 0 is the end of the file. */
  if (*to >= length)
    *to = 0.0;
}

+ (NSDictionary *)keptPictureOfFile:(NSString *)path
                         inFootage:(NSArray<VEAgentFootage *> *)footage
{
  double from = 0.0, to = 0.0;
  [self partOfFile: path inFootage: footage from: &from to: &to];
  NSDictionary *scan = nil;
  for (NSNumber *depth in @[ @(VEScanExact), @(VEScanNormal), @(VEScanQuick) ])
    if (scan == nil)
      scan = [VEPictureScan keptScanOfFile: path from: from to: to
                                     depth: [depth integerValue]];
  return scan;
}

/* Files by their path, each once, in the order of the film. */
+ (NSArray<NSString *> *)filesOf:(NSArray<VEAgentFootage *> *)footage
                       forSound:(BOOL)sound
{
  NSMutableArray *files = [NSMutableArray array];
  for (VEAgentFootage *item in footage)
    if (item.path != nil && ![files containsObject: item.path]
        && (sound ? item.isHeard : item.hasMovingPicture))
      [files addObject: item.path];
  return files;
}

/* Reads what is needed. A file that cannot be read has a scan that says so
 * in "unreadable". Nil when the task was cancelled. */
+ (NSDictionary<NSString *, NSDictionary *> *)
    scansOf:(NSArray<VEAgentFootage *> *)footage forSound:(BOOL)sound
      depth:(VEScanDepth)depth task:(VEBackgroundTask *)task
   progress:(double)begin upTo:(double)end
{
  NSArray<NSString *> *files = [self filesOf: footage forSound: sound];
  NSMutableDictionary *scans = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < [files count]; i++)
    {
      [[VEAgentJobs sharedJobs]
        setProgress: begin + (end - begin) * i / [files count] ofTask: task];
      NSError *problem = nil;
      NSDictionary *scan = nil;
      if (sound)
        scan = [VESoundScan scanOfFile: files[i] from: 0.0 to: 0.0
                                  task: task error: &problem];
      else
        {
          double from = 0.0, to = 0.0;
          [self partOfFile: files[i] inFootage: footage from: &from to: &to];
          scan = [VEPictureScan scanOfFile: files[i] from: from to: to
                                     depth: depth task: task error: &problem];
        }
      if ([task isCancelled])
        return nil;
      /* Why is in a sentence with the name of the file, which is no word of
       * ours. */
      scans[files[i]] = scan ?: @{ @"unreadable": @YES };
    }
  return scans;
}

#pragma mark - One kind in full

/* Of an entry or a range; nil for a view, which has several. */
static NSNumber *StartOf (id found)
{
  return [found isKindOfClass: [NSArray class]] ? [found firstObject]
    : found[@"from"] ?: found[@"time"];
}

/* Everything a scan has found in the clips, in the times of the film. */
+ (NSDictionary *)everythingIn:(NSArray<VEAgentFootage *> *)footage
                         scans:(NSDictionary *)scans forSound:(BOOL)sound
{
  NSMutableArray *clips = [NSMutableArray array];
  NSUInteger room = kEntries;
  for (VEAgentFootage *item in footage)
    {
      NSDictionary *scan = item.path == nil
        || !(sound ? item.isHeard : item.hasMovingPicture) ? nil
        : scans[item.path];
      if (scan == nil)
        continue;
      NSMutableDictionary *entry = [NSMutableDictionary
        dictionaryWithDictionary: @{ @"clip": item.clip.uniqueID,
          @"track": item.trackName, @"from": VEAgentTime (item.from),
          @"to": VEAgentTime (item.to) }];
      [entry addEntriesFromDictionary: item.words];
      NSMutableDictionary *leftOut = [NSMutableDictionary dictionary];
      for (NSString *key in scan)
        {
          id value = scan[key];
          if ([@[ @"version", @"from", @"to", @"width", @"height",
                  @"framesPerSecond" ] containsObject: key])
            continue;
          if (![value isKindOfClass: [NSArray class]]
              || [key isEqualToString: @"colors"])
            {
              entry[key] = value;
              continue;
            }
          NSArray *found = nil;
          if ([key isEqualToString: @"views"])
            {
              NSMutableArray *views = [NSMutableArray array];
              for (NSDictionary *view in value)
                {
                  NSArray *ranges = [item filmRanges: view[@"ranges"]];
                  if ([ranges count] > 1)
                    [views addObject: @{ @"ranges": ranges,
                                         @"sure": view[@"sure"] ?: @1 }];
                }
              found = views;
            }
          else if ([key isEqualToString: @"coarse"])
            found = [item filmRanges: value];
          else
            found = [item filmEntries: value];
          if ([found count] > room)
            {
              leftOut[key] = @{ @"count": @([found count] - room),
                @"from": StartOf (found[room]) ?: VEAgentTime (item.from) };
              found = [found subarrayWithRange: NSMakeRange (0, room)];
            }
          room -= [found count];
          entry[key] = found;
        }
      if ([leftOut count] > 0)
        entry[@"leftOut"] = leftOut;
      [clips addObject: entry];
    }
  return @{ @"clips": clips };
}

#pragma mark - Recordings

static NSString *WordsForKey (VEInputEvent *event)
{
  NSMutableArray *words = [NSMutableArray array];
  if (event.modifiers & VEKeyModifierControl)
    [words addObject: @"Control"];
  if (event.modifiers & VEKeyModifierOption)
    [words addObject: @"Option"];
  if (event.modifiers & VEKeyModifierShift)
    [words addObject: @"Shift"];
  if (event.modifiers & VEKeyModifierCommand)
    [words addObject: @"Command"];
  [words addObject: event.key ?: @""];
  return [words componentsJoinedByString: @"-"];
}

+ (NSDictionary *)clicksIn:(NSArray<VEAgentFootage *> *)footage
{
  NSMutableArray *clicks = [NSMutableArray array];
  NSMutableArray *shortcuts = [NSMutableArray array];
  NSUInteger leftOut = 0;
  double next = 0.0;
  for (VEAgentFootage *item in footage)
    {
      VEInputEvents *events = [item events];
      for (VEInputEvent *event in events.events)
        {
          NSNumber *time = [item filmTime: event.time];
          if (time == nil)
            continue;
          /* The file has no plain typing in it; should it ever have, it
           * does not get out here. */
          if (event.kind == VEInputEventKey
              && ![VEInputEvent mayRecordKey: event.key
                                   modifiers: event.modifiers])
            continue;
          if ([clicks count] + [shortcuts count] >= kEntries)
            {
              if (leftOut++ == 0)
                next = [time doubleValue];
              continue;
            }
          NSMutableDictionary *entry = [NSMutableDictionary
            dictionaryWithDictionary: @{ @"clip": item.clip.uniqueID,
              @"time": VEAgentTime ([time doubleValue]) }];
          if (event.kind == VEInputEventKey)
            {
              entry[@"keys"] = WordsForKey (event);
              [shortcuts addObject: entry];
              continue;
            }
          NSSize size = events.pictureSize;
          NSArray<NSNumber *> *place = size.width <= 0.0 ? nil
            : [item frameArea: @[ @(event.x / size.width),
                                  @(event.y / size.height), @1e-4, @1e-4 ]
                       atTime: [time doubleValue]];
          entry[@"button"] = event.button == 1 ? @"left"
            : event.button == 2 ? @"middle" : @"right";
          if (place != nil)
            {
              entry[@"x"] = place[0];
              entry[@"y"] = place[1];
            }
          else
            entry[@"outOfSight"] = @YES;
          [clicks addObject: entry];
        }
    }
  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"clicks": clicks, @"shortcuts": shortcuts }];
  if (leftOut > 0)
    answer[@"leftOut"] = @{ @"events": @(leftOut),
                            @"from": VEAgentTime (next) };
  return answer;
}

/* The sounds are paths by the id of the clip that they were recorded with. */
+ (id)waitingIn:(NSArray<VEAgentFootage *> *)footage
         sounds:(NSDictionary<NSString *, NSArray *> *)sounds
           task:(VEBackgroundTask *)task
{
  NSMutableArray *clips = [NSMutableArray array];
  double sum = 0.0;
  for (NSUInteger i = 0; i < [footage count]; i++)
    {
      VEAgentFootage *item = footage[i];
      [[VEAgentJobs sharedJobs] setProgress: (double)i / [footage count]
                                     ofTask: task];
      double a = [item.clip sourceTimeAtTimelineTime: item.from];
      double b = [item.clip sourceTimeAtTimelineTime: item.to];
      NSError *problem = nil;
      NSArray *waiting =
        [VEWaitingFinder waitingInRecording: item.path
                                     sounds: sounds[item.clip.uniqueID]
                                     events: [item events]
                                       from: MIN (a, b) to: MAX (a, b)
                                       task: task error: &problem];
      if ([task isCancelled])
        return nil;
      if (waiting == nil)
        return problem;
      NSMutableArray *ranges = [NSMutableArray array];
      for (NSArray<NSNumber *> *range in [item filmRanges: waiting])
        {
          [ranges addObject: @[ VEAgentTime ([range[0] doubleValue]),
                                VEAgentTime ([range[1] doubleValue]) ]];
          sum += [range[1] doubleValue] - [range[0] doubleValue];
        }
      [clips addObject: @{ @"clip": item.clip.uniqueID,
                           @"ranges": ranges }];
    }
  return @{ @"clips": clips, @"seconds": VEAgentRounded (sum, 1) };
}

#pragma mark -

/* Without the clips that have nothing to do with recordings. */
+ (NSArray<VEAgentFootage *> *)recordingsIn:(NSArray<VEAgentFootage *> *)all
{
  NSMutableArray *recordings = [NSMutableArray array];
  for (VEAgentFootage *item in all)
    if (item.hasMovingPicture && [item events] != nil)
      [recordings addObject: item];
  return recordings;
}

+ (id)analyze:(NSDictionary *)params document:(VideoDocument *)document
        error:(NSError **)error
{
  VEProject *project = document.project;
  double from = 0.0, to = 0.0;
  VEClip *only = nil;
  if (![self range: &from to: &to ofParams: params document: document
             error: error])
    return nil;
  if (params[@"clip"] != nil)
    {
      only = [self clipOfParams: params document: document error: error];
      if (only == nil)
        return nil;
      from = MAX (from, only.timelineStart);
      to = MIN (to, only.timelineEnd);
      if (from >= to)
        {
          *error = VEAgentWrong (@"The clip is from %@ to %@, which is "
                                 @"outside of the range.",
                                 VEAgentTime (only.timelineStart),
                                 VEAgentTime (only.timelineEnd));
          return nil;
        }
    }
  NSString *what = params[@"what"] ?: @"shots";
  VEScanDepth depth = VEScanNormal;
  VEScanDepthFromName (params[@"depth"] ?: @"normal", &depth);
  NSArray<VEAgentFootage *> *footage =
    [VEAgentFootage footageOfProject: project from: from to: to clip: only];
  BOOL picture = [what isEqualToString: @"picture"];
  BOOL sound = [what isEqualToString: @"sound"];
  BOOL waiting = [what isEqualToString: @"waiting"];
  BOOL clicks = [what isEqualToString: @"clicks"];

  NSMutableDictionary *sounds = [NSMutableDictionary dictionary];
  if (waiting || clicks)
    {
      footage = [self recordingsIn: footage];
      if ([footage count] == 0)
        {
          *error = VEAgentError (VEAgentErrorOperation,
            @"There is no recording of the screen with recorded clicks here. "
            @"\"shots\" finds where nothing moves and nothing is heard in "
            @"any film.");
          return nil;
        }
    }
  if (waiting)
    for (VEAgentFootage *item in footage)
      {
        NSMutableArray *paths = [NSMutableArray array];
        VEClip *clip = [project.timeline clipWithID: item.clip.uniqueID];
        for (VEClip *other in
               [document.timelineController soundsRecordedWithClip: clip])
          {
            NSString *path =
              [[project assetWithID: other.assetID].fileURL path];
            if (path != nil && ![paths containsObject: path])
              [paths addObject: path];
          }
        sounds[clip.uniqueID] = paths;
      }

  VEBackgroundTask *task = [[VEBackgroundTask taskWithWorkBlock:
    ^(VEBackgroundTask *running) {
      if (clicks)
        running.result = [self clicksIn: footage];
      else if (waiting)
        running.result = [self waitingIn: footage sounds: sounds
                                    task: running];
      else
        {
          NSDictionary *seen = sound ? @{}
            : [self scansOf: footage forSound: NO depth: depth task: running
                   progress: 0.0 upTo: picture ? 1.0 : 0.8];
          NSDictionary *heard = picture || seen == nil ? @{}
            : [self scansOf: footage forSound: YES depth: depth task: running
                   progress: sound ? 0.0 : 0.8 upTo: 1.0];
          if (seen == nil || heard == nil)
            return;
          running.result = picture || sound
            ? [self everythingIn: footage scans: sound ? heard : seen
                        forSound: sound]
            : [VEAgentShotList listOfFootage: footage pictures: seen
                                      sounds: heard from: from to: to
                                  characters: kCharacters];
        }
    }] autorelease];
  VEAgentJobs *jobs = [VEAgentJobs sharedJobs];
  return [jobs answerForJob:
    [jobs startJobNamed: [@"analyze " stringByAppendingString: what]
                   task: task]];
}

@end

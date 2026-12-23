/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

#import "VESoundScan.h"
#import "VESubtitle.h"
#import "VEClip+Keystrokes.h"

#include <math.h>

/* Somebody who reads fast manages this many letters in a second, and even a
 * single word takes a moment to be found. */
static const double kLettersPerSecond = 20.0;
static const double kShortestText = 1.0;

static BOOL IsTooShort (NSString *text, double seconds, NSUInteger *letters)
{
  *letters = [[text stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]] length];
  return *letters > 0
    && seconds + 1e-6 < MAX (kShortestText, *letters / kLettersPerSecond);
}

@implementation VEAgentReader (Unfinished)

/* Where no track has a picture or a title: the film is black there. */
+ (NSArray *)gapsInProject:(VEProject *)project
{
  NSMutableArray<VEClip *> *seen = [NSMutableArray array];
  for (VETrack *track in project.timeline.tracks)
    if (track.mediaType == VETrackMediaTypeVideo)
      for (VEClip *clip in track.clips)
        if (clip.opacity > 0.0 || !clip.opacityKeyframes.isEmpty)
          [seen addObject: clip];
  [seen sortUsingComparator: ^NSComparisonResult (VEClip *a, VEClip *b) {
    return [@(a.timelineStart) compare: @(b.timelineStart)];
  }];
  NSMutableArray *gaps = [NSMutableArray array];
  double half = 0.5 / MAX (1.0, project.settings.fps);
  void (^add)(double, double) = ^(double from, double to) {
    if (to - from > half)
      [gaps addObject: @{ @"what": @"nothingShown",
        @"from": VEAgentTime (from), @"to": VEAgentTime (to),
        @"explanation": @"No clip has a picture here, so the film is black." }];
  };
  double end = 0.0;
  for (VEClip *clip in seen)
    {
      add (end, clip.timelineStart);
      end = MAX (end, clip.timelineEnd);
    }
  add (end, [project.timeline totalDuration]);
  return gaps;
}

+ (NSArray *)shortTextsInProject:(VEProject *)project
{
  NSMutableArray *found = [NSMutableArray array];
  NSUInteger letters = 0;
  for (VETrack *track in project.timeline.tracks)
    for (VEClip *clip in track.clips)
      if (clip.isTitleClip && ![clip isKeystrokeCaption]
          && IsTooShort (clip.titlePayload[VETitleTextKey],
                         clip.timelineDuration, &letters))
        [found addObject: @{ @"what": @"titleTooShort",
          @"clip": clip.uniqueID, @"from": VEAgentTime (clip.timelineStart),
          @"to": VEAgentTime (clip.timelineEnd),
          @"explanation": [NSString stringWithFormat:
            @"This title of %lu letters is seen for %@ seconds, which is too "
            @"short to read it.", (unsigned long)letters,
            VEAgentNumberText (clip.timelineDuration, 1)] }];
  for (VESubtitle *line in project.subtitles)
    if (IsTooShort (line.text, line.endTime - line.startTime, &letters))
      [found addObject: @{ @"what": @"subtitleTooShort",
        @"subtitle": line.uniqueID, @"from": VEAgentTime (line.startTime),
        @"to": VEAgentTime (line.endTime),
        @"explanation": [NSString stringWithFormat:
          @"This subtitle of %lu letters is seen for %@ seconds, which is too "
          @"short to read it.", (unsigned long)letters,
          VEAgentNumberText (line.endTime - line.startTime, 1)] }];
  return found;
}

+ (NSArray *)missingFilesInProject:(VEProject *)project
{
  NSMutableArray *found = [NSMutableArray array];
  for (VEMediaAsset *asset in [project missingAssets])
    {
      NSMutableArray *clips = [NSMutableArray array];
      for (VEClip *clip in [project.timeline allClips])
        if ([clip.assetID isEqualToString: asset.uniqueID])
          [clips addObject: clip.uniqueID];
      [found addObject: @{ @"what": @"missingMedia", @"media": asset.uniqueID,
        @"name": asset.name ?: @"", @"clips": clips,
        @"explanation": @"The file of this media is not there. The film "
                        @"cannot be exported while a clip needs it." }];
    }
  for (NSString *path in [project missingEffectFiles])
    [found addObject: @{ @"what": @"missingEffectFile",
      @"name": [path lastPathComponent],
      @"explanation": @"An effect needs this file, which is not there." }];
  return found;
}

/* Only what has been measured already: reading the sound takes a while. */
+ (NSArray *)clippedSoundInProject:(VEProject *)project
{
  NSMutableArray *found = [NSMutableArray array];
  NSMutableDictionary<NSString *, id> *scans =
    [NSMutableDictionary dictionary];
  NSUInteger unknown = 0;
  for (VEClip *clip in [project.timeline allClips])
    {
      VEMediaAsset *asset = clip.isTitleClip ? nil
        : [project assetWithID: clip.assetID];
      if (clip.muted || clip.isFrozen || clip.volume <= 0.0
          || !(asset.hasAudio || asset.mediaType == VEMediaTypeAudio)
          || !asset.fileExists)
        continue;
      NSString *path = [asset.fileURL path];
      if (scans[path] == nil)
        scans[path] =
          (id)[VESoundScan keptScanOfFile: path from: 0.0 to: 0.0]
            ?: (id)[NSNull null];
      if (scans[path] == [NSNull null])
        {
          unknown++;
          continue;
        }
      NSUInteger places = 0;
      double first = NAN;
      for (NSDictionary *range in scans[path][@"clipping"])
        {
          double at = [clip timelineTimeAtSourceTime:
                             [range[@"from"] doubleValue]];
          if (isnan (at))
            continue;
          places += [range[@"count"] unsignedIntegerValue];
          first = isnan (first) ? at : MIN (first, at);
        }
      if (places > 0)
        [found addObject: @{ @"what": @"clippedSound", @"clip": clip.uniqueID,
          @"from": VEAgentTime (first), @"count": @(places),
          @"explanation": @"The recording was too loud: its sound is cut off "
                          @"at full scale, first at this time." }];
    }
  if (unknown > 0)
    [found addObject: @{ @"what": @"soundNotMeasured", @"count": @(unknown),
      @"explanation": @"The sound of this many clips has not been looked at. "
                      @"\"analyze\" finds clipped sound." }];
  return found;
}

+ (NSArray<NSDictionary *> *)unfinishedInProject:(VEProject *)project
{
  NSMutableArray *all = [NSMutableArray array];
  [all addObjectsFromArray: [self missingFilesInProject: project]];
  [all addObjectsFromArray: [self gapsInProject: project]];
  [all addObjectsFromArray: [self shortTextsInProject: project]];
  [all addObjectsFromArray: [self clippedSoundInProject: project]];
  return all;
}

@end

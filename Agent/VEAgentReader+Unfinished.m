/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

#import "VEAgentFootage.h"
#import "VEAgentShotList.h"
#import "VEClipFilters.h"
#import "VEPictureScan.h"
#import "VESoundScan.h"
#import "VESubtitle.h"
#import "VEClip+Keystrokes.h"
#import "VETitleRenderer.h"

#include <math.h>

/* Somebody who reads fast manages this many letters in a second, and even a
 * single word takes a moment to be found. */
static const double kLettersPerSecond = 20.0;
static const double kShortestText = 1.0;

/* Two texts that share less than this part of the smaller one only touch. */
static const double kLeastShared = 0.03;
/* Pairs that are measured; a film with more has said enough. */
static const NSUInteger kMostPairs = 200;
/* Shorter ones are pauses in what is said. */
static const double kLeastSilence = 2.0;
static const double kLeastSoundGap = 0.5;
static const double kLeastBlack = 0.5;
static const NSUInteger kMostSilences = 10;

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
      if (clip.isTitleClip && ![clip isKeystrokeCaption] && ![clip isGap]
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
        @"filmText": asset.name ?: @"", @"clips": clips,
        @"explanation": @"The file of this media is not there. The film "
                        @"cannot be exported while a clip needs it." }];
    }
  for (NSString *path in [project missingEffectFiles])
    [found addObject: @{ @"what": @"missingEffectFile",
      @"filmText": [path lastPathComponent],
      @"explanation": @"An effect needs this file, which is not there." }];
  return found;
}

#pragma mark - Texts over each other

/* A subtitle is drawn at the bottom of the frame in the usual look of the
 * renderer, whose sheet is 288 high and 384 wide with the frame's height: 16
 * for a line, 10 from the bottom and from each side. Its letters are a bit
 * smaller than the line. */
+ (NSRect)placeOfSubtitle:(NSString *)text inFrame:(NSSize)frame
{
  double unit = frame.height / 288.0;
  double most = frame.width * (1.0 - 20.0 / 384.0);
  NSDictionary *look = @{ NSFontAttributeName:
                            [NSFont systemFontOfSize: 14.0 * unit] };
  double wide = 0.0;
  int lines = 0;
  for (NSString *line in [[text stringByTrimmingCharactersInSet:
         [NSCharacterSet whitespaceAndNewlineCharacterSet]]
           componentsSeparatedByString: @"\n"])
    {
      double width = [line sizeWithAttributes: look].width;
      /* A long line is broken into parts that are about as long as each
       * other. */
      int parts = MAX (1, (int)ceil (width / most));
      lines += parts;
      wide = MAX (wide, width / parts);
    }
  double high = lines * 16.0 * unit;
  return NSMakeRect ((frame.width - wide) / 2.0,
                     frame.height - 10.0 * unit - high, wide, high);
}

/* Where a title has its text in the middle of these times; empty when it
 * cannot be told, as of one that is turned or rolls through the frame. */
+ (NSRect)placeOfTitle:(VEClip *)clip inFrame:(NSSize)frame atTime:(double)time
{
  if (clip.rotationDegrees != 0.0 || !clip.rotationKeyframes.isEmpty
      || [VEClipFilters titlePayloadRolls: clip.titlePayload])
    return NSZeroRect;
  NSRect place = [VETitleRenderer placeOfTitlePayload: clip.titlePayload
                                            frameSize: frame];
  time -= clip.timelineStart;
  double scale = clip.scaleKeyframes.isEmpty ? 1.0
    : [clip.scaleKeyframes valueAtTime: time];
  double x = clip.positionXKeyframes.isEmpty ? 0.0
    : [clip.positionXKeyframes valueAtTime: time];
  double y = clip.positionYKeyframes.isEmpty ? 0.0
    : [clip.positionYKeyframes valueAtTime: time];
  return NSMakeRect (
    frame.width / 2.0 + (NSMinX (place) - frame.width / 2.0) * scale + x,
    frame.height / 2.0 + (NSMinY (place) - frame.height / 2.0) * scale + y,
    NSWidth (place) * scale, NSHeight (place) * scale);
}

+ (NSArray *)textsOverEachOtherInProject:(VEProject *)project
{
  NSSize frame = NSMakeSize (project.settings.width, project.settings.height);
  NSMutableArray<NSDictionary *> *texts = [NSMutableArray array];
  for (VETrack *track in project.timeline.tracks)
    for (VEClip *clip in track.clips)
      if (clip.isTitleClip && ![clip isGap]
          && (clip.opacity > 0.0 || !clip.opacityKeyframes.isEmpty))
        [texts addObject: @{ @"clip": clip, @"from": @(clip.timelineStart),
                             @"to": @(clip.timelineEnd) }];
  for (VESubtitle *line in project.subtitles)
    [texts addObject: @{ @"subtitle": line, @"from": @(line.startTime),
                         @"to": @(line.endTime) }];
  [texts sortUsingComparator:
    ^NSComparisonResult (NSDictionary *a, NSDictionary *b) {
      return [a[@"from"] compare: b[@"from"]];
    }];

  NSRect (^place)(NSDictionary *, double) = ^(NSDictionary *text,
                                              double time) {
    return text[@"clip"] != nil
      ? [self placeOfTitle: text[@"clip"] inFrame: frame atTime: time]
      : [self placeOfSubtitle: ((VESubtitle *)text[@"subtitle"]).text
                      inFrame: frame];
  };
  NSMutableArray *found = [NSMutableArray array];
  NSUInteger pairs = 0, unknown = 0;
  double half = 0.5 / MAX (1.0, project.settings.fps);
  for (NSUInteger i = 0; i < [texts count]; i++)
    for (NSUInteger j = i + 1; j < [texts count]; j++)
      {
        NSDictionary *a = texts[i], *b = texts[j];
        double from = [b[@"from"] doubleValue];
        double to = MIN ([a[@"to"] doubleValue], [b[@"to"] doubleValue]);
        if (from >= [a[@"to"] doubleValue])
          break;
        /* Subtitles make room for each other. */
        if (to - from < half
            || (a[@"subtitle"] != nil && b[@"subtitle"] != nil))
          continue;
        if (++pairs > kMostPairs)
          {
            unknown++;
            continue;
          }
        NSRect one = place (a, (from + to) / 2.0);
        NSRect two = place (b, (from + to) / 2.0);
        NSRect both = NSIntersectionRect (one, two);
        if (NSIsEmptyRect (one) || NSIsEmptyRect (two))
          unknown++;
        double least = MIN (NSWidth (one) * NSHeight (one),
                            NSWidth (two) * NSHeight (two));
        if (least <= 0.0
            || NSWidth (both) * NSHeight (both) < least * kLeastShared)
          continue;
        NSMutableArray *clips = [NSMutableArray array];
        NSMutableDictionary *entry = [NSMutableDictionary
          dictionaryWithDictionary: @{ @"what": @"textsOverlap",
            @"from": VEAgentTime (from), @"to": VEAgentTime (to),
            @"clips": clips,
            @"area": @[ VEAgentRounded (NSMinX (both) / frame.width, 3),
                        VEAgentRounded (NSMinY (both) / frame.height, 3),
                        VEAgentRounded (NSWidth (both) / frame.width, 3),
                        VEAgentRounded (NSHeight (both) / frame.height, 3) ],
            @"explanation": @"Two texts are drawn over each other in this "
                            @"area. Move one of them, or show them one after "
                            @"the other." }];
        for (NSDictionary *text in @[ a, b ])
          if (text[@"clip"] != nil)
            [clips addObject: ((VEClip *)text[@"clip"]).uniqueID];
          else
            entry[@"subtitle"] = ((VESubtitle *)text[@"subtitle"]).uniqueID;
        [found addObject: entry];
      }
  if (unknown > 0)
    [found addObject: @{ @"what": @"textsNotCompared", @"count": @(unknown),
      @"explanation": @"So many times two texts are seen together, of which "
                      @"it was not calculated whether they are over each "
                      @"other: one is turned or rolls, or there are too many. "
                      @"Pictures show it." }];
  return found;
}

#pragma mark - What was measured

/* Black pictures inside of clips, from what "analyze" has kept. */
+ (NSArray *)blackIn:(NSArray<VEAgentFootage *> *)footage
{
  NSMutableArray *found = [NSMutableArray array];
  NSMutableDictionary *scans = [NSMutableDictionary dictionary];
  NSUInteger unknown = 0;
  for (VEAgentFootage *item in footage)
    {
      if (!item.hasMovingPicture || !item.isOnStoryline)
        continue;
      if (scans[item.path] == nil)
        scans[item.path] =
          [self keptPictureOfFile: item.path inFootage: footage] ?: @{};
      if ([scans[item.path] count] == 0)
        unknown++;
      NSMutableArray *black = [NSMutableArray array];
      for (NSDictionary *entry in
             [item filmEntries: scans[item.path][@"black"]])
        [black addObject: @[ entry[@"from"], entry[@"to"] ]];
      for (NSArray<NSNumber *> *range in VEAgentUnion (black, 0.0))
        if ([range[1] doubleValue] - [range[0] doubleValue] >= kLeastBlack)
          [found addObject: @{ @"what": @"blackPicture",
            @"clip": item.clip.uniqueID, @"from": VEAgentTime (
              [range[0] doubleValue]),
            @"to": VEAgentTime ([range[1] doubleValue]),
            @"explanation": @"The picture of this clip is only black here." }];
    }
  if (unknown > 0)
    [found addObject: @{ @"what": @"pictureNotMeasured",
      @"count": @(unknown),
      @"explanation": @"The picture of this many clips has not been looked "
                      @"at. \"analyze\" finds black pictures." }];
  return found;
}

/* Where nothing is heard although the film has sound: no clip has any, or
 * all of them are silent as far as it was measured. The longest ones. */
+ (NSArray *)silencesIn:(NSArray<VEAgentFootage *> *)footage
                 length:(double)length
{
  NSMutableDictionary *sounds = [NSMutableDictionary dictionary];
  NSMutableArray *covered = [NSMutableArray array];
  for (VEAgentFootage *item in footage)
    if (item.isHeard && item.path != nil)
      {
        [covered addObject: @[ @(item.from), @(item.to) ]];
        if (sounds[item.path] == nil)
          sounds[item.path] = [VESoundScan keptScanOfFile: item.path
                                                     from: 0.0 to: 0.0] ?: @{};
      }
  if ([covered count] == 0)
    return @[];
  NSArray *gaps = VEAgentComplement (VEAgentUnion (covered, 0.0), 0.0, length);
  NSMutableArray *found = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in
         [VEAgentShotList silenceOfFootage: footage sounds: sounds from: 0.0
                                        to: length])
    {
      double seconds = [range[1] doubleValue] - [range[0] doubleValue];
      double gap = 0.0;
      for (NSArray<NSNumber *> *part in VEAgentIntersection (gaps, @[ range ]))
        gap = MAX (gap, [part[1] doubleValue] - [part[0] doubleValue]);
      if (seconds >= kLeastSilence || gap >= kLeastSoundGap)
        [found addObject: @{ @"what": @"nothingHeard",
          @"from": VEAgentTime ([range[0] doubleValue]),
          @"to": VEAgentTime ([range[1] doubleValue]),
          @"explanation": gap > 0.0
            ? @"No clip has sound in all or a part of this, although the film "
              @"has sound."
            : @"All sound is silent here, although the film has sound." }];
    }
  [found sortUsingComparator:
    ^NSComparisonResult (NSDictionary *a, NSDictionary *b) {
      return [@([b[@"to"] doubleValue] - [b[@"from"] doubleValue])
        compare: @([a[@"to"] doubleValue] - [a[@"from"] doubleValue])];
    }];
  if ([found count] > kMostSilences)
    [found removeObjectsInRange:
      NSMakeRange (kMostSilences, [found count] - kMostSilences)];
  [found sortUsingComparator:
    ^NSComparisonResult (NSDictionary *a, NSDictionary *b) {
      return [a[@"from"] compare: b[@"from"]];
    }];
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
                      @"\"analyze\" finds clipped sound and silence." }];
  return found;
}

+ (NSArray<NSDictionary *> *)unfinishedInProject:(VEProject *)project
{
  NSMutableArray *all = [NSMutableArray array];
  double length = [project.timeline totalDuration];
  NSArray<VEAgentFootage *> *footage =
    [VEAgentFootage footageOfProject: project from: 0.0 to: length clip: nil];
  [all addObjectsFromArray: [self missingFilesInProject: project]];
  [all addObjectsFromArray: [self gapsInProject: project]];
  [all addObjectsFromArray: [self blackIn: footage]];
  [all addObjectsFromArray: [self shortTextsInProject: project]];
  [all addObjectsFromArray: [self textsOverEachOtherInProject: project]];
  [all addObjectsFromArray: [self clippedSoundInProject: project]];
  [all addObjectsFromArray: [self silencesIn: footage length: length]];
  return all;
}

@end

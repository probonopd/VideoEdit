/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProject+Speech.h"

#import "VEProject+Clips.h"
#import "VETrack.h"
#import "VETranscript.h"

@implementation VEProject (Speech)

- (NSArray<VEClip *> *)clipsHeard
{
  BOOL solo = NO;
  for (VETrack *track in self.timeline.tracks)
    if (track.soloed && track.kind != VETrackKindTitles)
      solo = YES;
  NSMutableArray<VEClip *> *heard = [NSMutableArray array];
  for (VETrack *track in self.timeline.tracks)
    {
      if (track.kind == VETrackKindTitles || track.muted
          || (solo && !track.soloed))
        continue;
      for (VEClip *clip in track.clips)
        if (!clip.muted && !clip.isFrozen && [self hasSound: clip])
          [heard addObject: clip];
    }
  return heard;
}

- (NSDictionary *)correctionsWithText:(NSString *)text
                              forItem:(VETranscriptItem *)item
{
  NSMutableDictionary *all =
    [NSMutableDictionary dictionaryWithDictionary: self.spokenCorrections];
  NSMutableDictionary *words =
    [NSMutableDictionary dictionaryWithDictionary: all[item.assetID]];
  if (text != nil)
    words[item.key] = text;
  else
    [words removeObjectForKey: item.key];
  if ([words count] > 0)
    all[item.assetID] = words;
  else
    [all removeObjectForKey: item.assetID];
  return all;
}

- (NSArray<NSString *> *)correctedWords
{
  NSMutableSet<NSString *> *words = [NSMutableSet set];
  for (NSDictionary *corrections in [self.spokenCorrections allValues])
    for (NSString *text in [corrections allValues])
      {
        NSString *word = [text stringByTrimmingCharactersInSet:
          [NSCharacterSet punctuationCharacterSet]];
        if ([word length] > 0)
          [words addObject: word];
      }
  return [[words allObjects] sortedArrayUsingSelector: @selector(compare:)];
}

@end

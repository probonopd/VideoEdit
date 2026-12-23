/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProject+Clips.h"

#import "VEClip+Frame.h"
#import "VEInputEvents.h"

#include <math.h>

/* The files of one recording end in the time at which it began. */
static NSString *MomentOfRecording(NSString *path)
{
  NSString *name =
    [[path lastPathComponent] stringByDeletingPathExtension];
  static const NSUInteger length = 19;    // 2026-01-31 12-34-56
  return [name length] <= length ? nil
    : [[path stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:
          [name substringFromIndex: [name length] - length]];
}

@implementation VEProject (Clips)

- (VEMediaAsset *)assetOfClip:(VEClip *)clip
{
  return [self assetWithID: clip.assetID];
}

- (BOOL)isStill:(VEClip *)clip
{
  return clip.isTitleClip || clip.isFrozen
    || [self assetOfClip: clip].mediaType == VEMediaTypeImage;
}

- (BOOL)hasPicture:(VEClip *)clip
{
  return clip.isTitleClip
    || [self assetOfClip: clip].mediaType != VEMediaTypeAudio;
}

- (BOOL)hasSound:(VEClip *)clip
{
  return ![self isStill: clip] && [self assetOfClip: clip].hasAudio;
}

- (double)mediaLengthOfClip:(VEClip *)clip
{
  return [self isStill: clip] ? 0.0 : [self assetOfClip: clip].durationSeconds;
}

- (double)endOfClip:(VEClip *)clip withDuration:(double)seconds
{
  return MIN(clip.timelineStart + seconds,
    [clip latestEndWithMediaLength: [self mediaLengthOfClip: clip]]);
}

- (NSSize)pictureSizeOfClip:(VEClip *)clip
{
  VEMediaAsset *asset = [self assetOfClip: clip];
  return NSMakeSize(asset.width, asset.height);
}

- (BOOL)hasOtherShape:(VEClip *)clip
{
  NSSize picture = [self pictureSizeOfClip: clip];
  return picture.width > 0.0 && picture.height > 0.0
    && ![VEClip pictureOfSize: picture hasShapeOfFrame:
           NSMakeSize(self.settings.width, self.settings.height)];
}

- (NSSize)reachOfClip:(VEClip *)clip
{
  NSSize frame = NSMakeSize(self.settings.width, self.settings.height);
  NSSize picture = [self pictureSizeOfClip: clip];
  if (![clip coversFrame] || picture.width <= 0.0 || picture.height <= 0.0)
    return frame;
  double scale = [VEClip scaleOfPictureOfSize: picture inFrame: frame
                                     covering: YES];
  return NSMakeSize(
    MAX(frame.width, ceil((picture.width * scale - frame.width) / 2.0)),
    MAX(frame.height, ceil((picture.height * scale - frame.height) / 2.0)));
}

- (NSString *)eventsFileOfClip:(VEClip *)clip
{
  NSURL *file = [self assetOfClip: clip].fileURL;
  if (file == nil)
    return nil;
  NSString *path = [VEInputEvents pathForRecording: [file path]];
  return [[NSFileManager defaultManager] isReadableFileAtPath: path]
    ? path : nil;
}

- (VEInputEvents *)eventsOfClip:(VEClip *)clip
{
  NSString *path = [self eventsFileOfClip: clip];
  return path == nil ? nil : [VEInputEvents eventsWithContentsOfFile: path];
}

/* Forwards and at one speed. */
- (BOOL)runsEvenly:(VEClip *)clip
{
  return !clip.reversed && !clip.isFrozen && [clip.speedKeyframes count] == 0;
}

- (NSArray<VEClip *> *)soundsRecordedWithClip:(VEClip *)clip
{
  NSString *moment =
    MomentOfRecording([[self assetOfClip: clip].fileURL path]);
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  if (moment == nil || ![self runsEvenly: clip])
    return sounds;
  double begin = clip.timelineStart - clip.sourceIn / clip.speed;
  for (VETrack *track in self.timeline.tracks)
    if (track.kind == VETrackKindMusic)
      for (VEClip *sound in track.clips)
        if (sound.speed == clip.speed && [self runsEvenly: sound]
            && fabs(sound.timelineStart - sound.sourceIn / sound.speed - begin)
                 < 0.1
            && sound.timelineStart < clip.timelineEnd
            && sound.timelineEnd > clip.timelineStart
            && [MomentOfRecording([[self assetOfClip: sound].fileURL path])
                 isEqualToString: moment])
          [sounds addObject: sound];
  return sounds;
}

- (VEClip *)clipOfAsset:(VEMediaAsset *)asset
{
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 0.0;
  clip.sourceOut = asset.durationSeconds > 0.0
    ? asset.durationSeconds : self.settings.defaultImageDuration;
  return clip;
}

@end

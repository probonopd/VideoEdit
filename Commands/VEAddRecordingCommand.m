/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAddRecordingCommand.h"

#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"

@implementation VEAddRecordingCommand
{
  VEProject *_project;
  VEMediaAsset *_asset;
  VEClip *_clip;
  VETrack *_addedTrack;
}

@synthesize clip = _clip;

- (instancetype)initWithProject:(VEProject *)project
                          asset:(VEMediaAsset *)asset
                         atTime:(double)time
{
  self = [super initWithName: _(@"Voice-Over")];
  if (self != nil)
    {
      _project = project;
      _asset = [asset retain];
      _clip = [VEClip clipWithAssetID: asset.uniqueID];   /* owned */
      _clip.sourceIn = 0.0;
      _clip.sourceOut = asset.durationSeconds;
      _clip.timelineStart = time;
    }
  return self;
}

- (void)dealloc
{
  [_asset release];
  [_clip release];
  [_addedTrack release];
  [super dealloc];
}

- (VETrack *)freeTrack
{
  double start = _clip.timelineStart;
  double end = start + _asset.durationSeconds;
  for (VETrack *track in _project.timeline.tracks)
    {
      if (track.kind != VETrackKindMusic)
        continue;
      BOOL isFree = YES;
      for (VEClip *other in track.clips)
        if (other.timelineStart < end && other.timelineEnd > start)
          isFree = NO;
      if (isFree)
        return track;
    }
  return nil;
}

- (BOOL)execute
{
  if (_project == nil || _asset == nil)
    return NO;
  [_project addAsset: _asset];
  VETrack *track = [self freeTrack];
  if (track == nil && _addedTrack == nil)
    _addedTrack = [[_project.timeline addTrackOfKind: VETrackKindMusic
                      mediaType: VETrackMediaTypeAudio] retain];
  else if (track == nil)
    [_project.timeline addTrack: _addedTrack];
  [track ?: _addedTrack addClip: _clip];
  return YES;
}

- (void)undo
{
  [_project forceRemoveAsset: _asset.uniqueID];
  if (_addedTrack != nil)
    [_project.timeline removeTrack: _addedTrack];
}

@end

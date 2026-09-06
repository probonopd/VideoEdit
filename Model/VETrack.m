/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETrack.h"

@implementation VETrack
{
  NSMutableArray<VEClip *> *_clips;
}

@synthesize kind = _kind;
@synthesize mediaType = _mediaType;
@synthesize trackIndex = _trackIndex;
@synthesize muted = _muted;
@synthesize soloed = _soloed;

- (BOOL)isOverlayTrack
{
  return _kind == VETrackKindOverlay;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _clips = [NSMutableArray new];
      _kind = VETrackKindMain;
      _mediaType = VETrackMediaTypeVideo;
      _trackIndex = -1;
      _muted = NO;
      _soloed = NO;
    }
  return self;
}

+ (instancetype)trackWithSerializedRepresentation:(NSDictionary *)dict
{
  VETrack *t = [[self alloc] init];
  if (dict != nil)
    {
      t.kind = (VETrackKind)[dict[@"kind"] integerValue];
      if (dict[@"mediaType"] != nil)
        t.mediaType = (VETrackMediaType)[dict[@"mediaType"] integerValue];
      if (dict[@"trackIndex"] != nil)
        t.trackIndex = [dict[@"trackIndex"] integerValue];
      if (dict[@"muted"] != nil)
        t.muted = [dict[@"muted"] boolValue];
      if (dict[@"soloed"] != nil)
        t.soloed = [dict[@"soloed"] boolValue];
      NSArray *clips = dict[@"clips"];
      for (NSDictionary *cd in clips)
        [t addClip: [VEClip clipWithSerializedRepresentation: cd]];
    }
  return t;
}

- (void)addClip:(VEClip *)clip
{
  /* stable insertion: equal starts keep insertion order so newly added
   * clips land after pre-existing ones at the same position */
  NSUInteger insert = [_clips count];
  for (NSUInteger i = 0; i < [_clips count]; i++)
    {
      if (_clips[i].timelineStart > clip.timelineStart)
        {
          insert = i;
          break;
        }
    }
  [_clips insertObject: clip atIndex: insert];
}

- (void)removeClip:(VEClip *)clip
{
  [_clips removeObjectIdenticalTo: clip];
}

- (void)removeAllClips
{
  [_clips removeAllObjects];
}

- (NSArray<VEClip *> *)clips
{
  return [_clips copy];
}

- (NSArray<VEClip *> *)clipsInTimeRange:(VETimeRange *)range
{
  NSMutableArray *out = [NSMutableArray array];
  for (VEClip *c in _clips)
    {
      double s = c.timelineStart;
      double e = c.timelineEnd;
      /* half-open overlap keeps boundary-touching clips out */
      if (s < range.endTime && e > range.startTime)
        [out addObject: c];
    }
  return out;
}

- (double)lastClipEnd
{
  double end = 0.0;
  for (VEClip *c in _clips)
    {
      if (c.timelineEnd > end)
        end = c.timelineEnd;
    }
  return end;
}

- (NSDictionary *)serializedRepresentation
{
  NSMutableArray *out = [NSMutableArray arrayWithCapacity: [_clips count]];
  for (VEClip *c in _clips)
    [out addObject: [c serializedRepresentation]];
  return @{ @"kind": @(_kind),
            @"mediaType": @(_mediaType),
            @"trackIndex": @(_trackIndex),
            @"muted": @(_muted),
            @"soloed": @(_soloed),
            @"clips": out };
}

- (id)copyWithZone:(NSZone *)zone
{
  VETrack *copy = [[VETrack allocWithZone: zone] init];
  copy->_kind = _kind;
  copy->_mediaType = _mediaType;
  copy->_trackIndex = _trackIndex;
  copy->_muted = _muted;
  copy->_soloed = _soloed;
  for (VEClip *c in _clips)
    [copy->_clips addObject: [c copyWithZone: zone]];
  return copy;
}

@end

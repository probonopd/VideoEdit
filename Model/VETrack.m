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

@synthesize uniqueID = _uniqueID;
@synthesize kind = _kind;
@synthesize mediaType = _mediaType;
@synthesize trackIndex = _trackIndex;
@synthesize muted = _muted;
@synthesize gain = _gain;
@synthesize pan = _pan;
@synthesize soloed = _soloed;
@synthesize height = _height;

- (CGFloat)effectiveHeight
{
  if (_height > 0.0)
    return _height;
  return self.isOverlayTrack ? 46.0 : (_kind == VETrackKindMain ? 60.0 : 46.0);
}

- (void)setGain:(double)gain
{
  /* Silence is a gain of zero; below that there is nothing. */
  if (gain < 0.0)
    return;
  _gain = gain;
}

- (void)setPan:(double)pan
{
  _pan = MAX(-1.0, MIN(1.0, pan));
}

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
      _uniqueID = [[[NSUUID UUID] UUIDString] copy];
      _kind = VETrackKindMain;
      _mediaType = VETrackMediaTypeVideo;
      _trackIndex = -1;
      _muted = NO;
      _gain = 1.0;
      _pan = 0.0;
      _soloed = NO;
      _height = 0.0;
    }
  return self;
}

- (void)dealloc
{
  [_uniqueID release];
  [_clips release];
  [super dealloc];
}

+ (instancetype)trackWithSerializedRepresentation:(NSDictionary *)dict
{
  VETrack *t = [[self alloc] init];
  if (dict != nil)
    {
      /* Projects saved before tracks had identities keep the fresh one. */
      if ([dict[@"uniqueID"] isKindOfClass: [NSString class]])
        t.uniqueID = dict[@"uniqueID"];
      t.kind = (VETrackKind)[dict[@"kind"] integerValue];
      if (dict[@"mediaType"] != nil)
        t.mediaType = (VETrackMediaType)[dict[@"mediaType"] integerValue];
      if (dict[@"trackIndex"] != nil)
        t.trackIndex = [dict[@"trackIndex"] integerValue];
      if (dict[@"muted"] != nil)
        t.muted = [dict[@"muted"] boolValue];
      if (dict[@"gain"] != nil)
        t.gain = [dict[@"gain"] doubleValue];
      if (dict[@"pan"] != nil)
        t.pan = [dict[@"pan"] doubleValue];
      if (dict[@"soloed"] != nil)
        t.soloed = [dict[@"soloed"] boolValue];
      if (dict[@"height"] != nil)
        t.height = [dict[@"height"] doubleValue];
      NSArray *clips = dict[@"clips"];
      for (NSDictionary *cd in clips)
        [t addClip: [[VEClip clipWithSerializedRepresentation: cd]
                      autorelease]];
    }
  return t;
}

- (void)addClip:(VEClip *)clip
{
  /* stable insertion: equal starts keep insertion order so newly added
   * clips land after pre-existing ones at the same position */
  /* From the end, where most of them go: the storyline is put together
   * clip by clip after every edit. */
  double start = clip.timelineStart;
  NSUInteger insert = [_clips count];
  while (insert > 0 && _clips[insert - 1].timelineStart > start)
    insert--;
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
  return [[_clips copy] autorelease];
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
  return @{ @"uniqueID": _uniqueID,
            @"kind": @(_kind),
            @"mediaType": @(_mediaType),
            @"trackIndex": @(_trackIndex),
            @"muted": @(_muted),
            @"gain": @(_gain),
            @"pan": @(_pan),
            @"soloed": @(_soloed),
            @"height": @(_height),
            @"clips": out };
}

- (id)copyWithZone:(NSZone *)zone
{
  VETrack *copy = [[VETrack allocWithZone: zone] init];
  copy.uniqueID = _uniqueID;
  copy->_kind = _kind;
  copy->_mediaType = _mediaType;
  copy->_trackIndex = _trackIndex;
  copy->_muted = _muted;
  copy->_gain = _gain;
  copy->_pan = _pan;
  copy->_soloed = _soloed;
  copy->_height = _height;
  for (VEClip *c in _clips)
    [copy->_clips addObject: [[c copyWithZone: zone] autorelease]];
  return copy;
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETrackStateCommand.h"

#import "VETimeline.h"
#import "VETrack.h"

@implementation VETrackStateCommand
{
  VETimeline *_timeline;
  NSString *_trackID;
  void (^_mutation)(VETrack *track);
  NSDictionary *_before;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                         trackID:(NSString *)trackID
                            name:(NSString *)name
                        mutation:(void (^)(VETrack *track))mutation
{
  self = [super initWithName: name];
  if (self != nil)
    {
      _timeline = timeline;
      _trackID = [trackID copy];
      _mutation = [mutation copy];
    }
  return self;
}

- (void)dealloc
{
  [_trackID release];
  [_mutation release];
  [_before release];
  [super dealloc];
}

- (VETrack *)targetTrack
{
  return [_timeline trackWithID: _trackID];
}

/* Only what the header and the mixer touch; the clips belong to the timeline. */
- (NSDictionary *)mixStateOfTrack:(VETrack *)track
{
  return @{ @"gain": @(track.gain),
            @"pan": @(track.pan),
            @"muted": @(track.muted),
            @"hidden": @(track.hidden),
            @"soloed": @(track.soloed),
            @"height": @(track.height) };
}

- (void)restoreMixState:(NSDictionary *)state toTrack:(VETrack *)track
{
  track.gain = [state[@"gain"] doubleValue];
  track.pan = [state[@"pan"] doubleValue];
  track.muted = [state[@"muted"] boolValue];
  track.hidden = [state[@"hidden"] boolValue];
  track.soloed = [state[@"soloed"] boolValue];
  track.height = [state[@"height"] doubleValue];
}

- (BOOL)execute
{
  VETrack *track = [self targetTrack];
  if (track == nil || _mutation == nil)
    return NO;
  if (_before == nil)
    _before = [[self mixStateOfTrack: track] retain];
  _mutation(track);
  return YES;
}

- (void)undo
{
  VETrack *track = [self targetTrack];
  if (track == nil || _before == nil)
    return;
  [self restoreMixState: _before toTrack: track];
}

- (void)redo
{
  VETrack *track = [self targetTrack];
  if (track != nil && _mutation != nil)
    _mutation(track);
}

@end

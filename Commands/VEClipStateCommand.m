/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClipStateCommand.h"

#import "VEClip.h"
#import "VETimeline.h"

@implementation VEClipStateCommand
{
  VETimeline *_timeline;
  NSString *_clipID;
  void (^_mutation)(VEClip *clip);
  NSDictionary *_before;
}

- (instancetype)initWithTimeline:(VETimeline *)timeline
                          clipID:(NSString *)clipID
                            name:(NSString *)name
                        mutation:(void (^)(VEClip *clip))mutation
{
  self = [super initWithName:name];
  if (self != nil)
    {
      _timeline = timeline;
      _clipID = [clipID copy];
      _mutation = [mutation copy];
    }
  return self;
}

- (void)dealloc
{
  [_clipID release];
  [_mutation release];
  [_before release];
  [super dealloc];
}

- (VEClip *)targetClip
{
  return [_timeline clipWithID:_clipID];
}

- (BOOL)execute
{
  VEClip *clip = [self targetClip];
  if (clip == nil || _mutation == nil)
    return NO;

  if (_before == nil)
    _before = [[clip serializedRepresentation] retain];

  _mutation(clip);
  return YES;
}

- (void)undo
{
  VEClip *clip = [self targetClip];
  if (clip == nil || _before == nil)
    return;
  [clip restoreFromSerializedRepresentation:_before];
}

- (void)redo
{
  /* After -undo the clip state equals the snapshot, so re-running just
   * the mutation is exact; routing through -execute would recapture the
   * already-mutated state as the new "before". */
  VEClip *clip = [self targetClip];
  if (clip == nil || _mutation == nil)
    return;
  _mutation(clip);
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClipStateCommand.h"

#import "VEClip.h"
#import "VETimeline.h"
#import "VEEditingCommands.h"

@implementation VEClipStateCommand
{
  NSString *_coalescingKey;
  VETimeline *_timeline;
  NSString *_clipID;
  void (^_mutation)(VEClip *clip);
  NSDictionary *_before;
  VELengthChange *_lengthChange;
  BOOL _movesClips;
}

@synthesize coalescingKey = _coalescingKey;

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
  [_lengthChange release];
  [_coalescingKey release];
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
    {
      _before = [[clip serializedRepresentation] retain];
      /* A change of length moves the clips behind the clip, like a trim
       * or a new speed does. */
      _lengthChange = [[VELengthChange alloc] initWithTimeline:_timeline
                                                          clip:clip];
    }

  _mutation(clip);
  [_lengthChange moveFollowingClips];
  _movesClips = [_lengthChange hasMovedClips];
  return YES;
}

- (BOOL)repeatsAfterMerge
{
  return _movesClips;
}

- (void)undo
{
  VEClip *clip = [self targetClip];
  if (clip == nil || _before == nil)
    return;
  [clip restoreFromSerializedRepresentation:_before];
  [_lengthChange restore];
}

- (void)redo
{
  /* After -undo the clip state equals the snapshot, so re-running just
   * the mutation is exact; routing through -execute would recapture the
   * already-mutated state as the new "before". */
  VEClip *clip = [self targetClip];
  if (clip == nil || _mutation == nil)
    return;
  /* A part of a group meets what the parts before it make of the film,
   * which a merge has changed. */
  [_lengthChange release];
  _lengthChange = [[VELengthChange alloc] initWithTimeline:_timeline
                                                      clip:clip];
  _mutation(clip);
  [_lengthChange moveFollowingClips];
}

- (BOOL)canCoalesceWithCommand:(VECommand *)command
{
  if (_coalescingKey == nil
      || ![command isKindOfClass:[VEClipStateCommand class]])
    return NO;
  VEClipStateCommand *other = (VEClipStateCommand *)command;
  if (![other->_coalescingKey isEqualToString:_coalescingKey]
      || ![other->_clipID isEqualToString:_clipID])
    return NO;
  return YES;
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (![self canCoalesceWithCommand: command])
    return NO;
  VEClipStateCommand *other = (VEClipStateCommand *)command;
  /* The snapshot stays the one from before the first value. */
  void (^newer)(VEClip *clip) = [other->_mutation copy];
  [_mutation release];
  _mutation = newer;
  _movesClips = _movesClips || other->_movesClips;
  return YES;
}

@end

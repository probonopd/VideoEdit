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
  NSString *_coalescingKey;
  VETimeline *_timeline;
  NSString *_clipID;
  void (^_mutation)(VEClip *clip);
  NSDictionary *_before;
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
  [_coalescingKey release];
  [super dealloc];
}

- (VEClip *)targetClip
{
  return [_timeline clipWithID:_clipID];
}

/* A change of length moves the storyline clips behind the clip, like a
 * trim or a new speed does. */
- (void)packIfLengthOfClip:(VEClip *)clip changedFrom:(double)oldLength
{
  if (fabs([clip timelineDuration] - oldLength) > 1e-9
      && [_timeline trackContainingClipID:_clipID].kind == VETrackKindMain)
    [_timeline packMainTrack];
}

- (BOOL)execute
{
  VEClip *clip = [self targetClip];
  if (clip == nil || _mutation == nil)
    return NO;

  if (_before == nil)
    _before = [[clip serializedRepresentation] retain];

  double oldLength = [clip timelineDuration];
  _mutation(clip);
  [self packIfLengthOfClip:clip changedFrom:oldLength];
  return YES;
}

- (void)undo
{
  VEClip *clip = [self targetClip];
  if (clip == nil || _before == nil)
    return;
  double oldLength = [clip timelineDuration];
  [clip restoreFromSerializedRepresentation:_before];
  [self packIfLengthOfClip:clip changedFrom:oldLength];
}

- (void)redo
{
  /* After -undo the clip state equals the snapshot, so re-running just
   * the mutation is exact; routing through -execute would recapture the
   * already-mutated state as the new "before". */
  VEClip *clip = [self targetClip];
  if (clip == nil || _mutation == nil)
    return;
  double oldLength = [clip timelineDuration];
  _mutation(clip);
  [self packIfLengthOfClip:clip changedFrom:oldLength];
}

- (BOOL)coalesceWithCommand:(VECommand *)command
{
  if (_coalescingKey == nil
      || ![command isKindOfClass:[VEClipStateCommand class]])
    return NO;
  VEClipStateCommand *other = (VEClipStateCommand *)command;
  if (![other->_coalescingKey isEqualToString:_coalescingKey]
      || ![other->_clipID isEqualToString:_clipID])
    return NO;
  /* The snapshot stays the one from before the first value. */
  void (^newer)(VEClip *clip) = [other->_mutation copy];
  [_mutation release];
  _mutation = newer;
  return YES;
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Several steps as one: each is made when those before it are done, and
 * when one fails nothing has happened. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEBatchCommand.h"
#import "VEClip.h"
#import "VEClipStateCommand.h"
#import "VEEditingCommands.h"
#import "VETimeline.h"

static VETimeline *timeline;

static VECommandBuilder Split(NSString *(^clipID)(void), double time)
{
  return [[^VECommand *(NSError **error) {
    (void)error;
    return [[[VESplitClipCommand alloc] initWithTimeline: timeline
      clipID: clipID() atTime: time] autorelease];
  } copy] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  timeline = [VETimeline new];
  VEClip *clip = [[VEClip clipWithAssetID: @"film"] autorelease];
  clip.sourceOut = 10.0;
  [timeline appendClipsToMain: @[ clip ]];
  NSString *clipID = clip.uniqueID;
  NSDictionary *before = [timeline serializedRepresentation];

  __block NSString *right = nil;
  VECommandBuilder first = Split(^{ return clipID; }, 4.0);
  VECommandBuilder second = Split(^{ return right; }, 7.0);
  VECommandBuilder remove = ^VECommand *(NSError **error) {
    (void)error;
    return [[[VERemoveClipsCommand alloc] initWithTimeline: timeline
      clipIDs: @[ clipID ]] autorelease];
  };
  VECommandBuilder refuses = ^VECommand *(NSError **error) {
    *error = [NSError errorWithDomain: @"test" code: 7 userInfo: nil];
    return nil;
  };
  VECommandBuilder invalid = Split(^{ return @"nobody"; }, 7.0);
  BOOL (^remember)(NSUInteger, VECommand *, NSError **) =
    ^BOOL(NSUInteger index, VECommand *command, NSError **error) {
      (void)error;
      if (index == 0)
        right = [[(VESplitClipCommand *)command rightClipID] retain];
      return YES;
    };

  VEBatchCommand *batch = [[[VEBatchCommand alloc] initWithName: @"Batch"
    builders: @[ first, second, remove ]] autorelease];
  batch.didExecute = remember;
  PASS([batch execute], "a batch is carried out");
  PASS([timeline.mainTrack.clips count] == 2
       && timeline.mainTrack.clips[0].sourceIn == 4.0,
       "a step works with what the one before has made");
  PASS([batch.commands count] == 3 && batch.failedIndex == NSNotFound,
       "and the commands are kept");
  NSDictionary *after = [timeline serializedRepresentation];
  [batch undo];
  PASS_EQUAL([timeline serializedRepresentation], before,
             "one undo takes everything back");
  [batch redo];
  PASS_EQUAL([timeline serializedRepresentation], after,
             "and a redo makes the same clips again");
  [batch undo];

  NSArray *steps = @[ first, second, remove ];
  BOOL untouched = YES, named = YES;
  for (NSUInteger i = 0; i <= [steps count]; i++)
    {
      NSMutableArray *failing = [NSMutableArray arrayWithArray: steps];
      [failing insertObject: i % 2 ? invalid : refuses atIndex: i];
      VEBatchCommand *bad = [[[VEBatchCommand alloc] initWithName: @"Bad"
        builders: failing] autorelease];
      bad.didExecute = remember;
      named = named && ![bad execute] && bad.failedIndex == i
        && bad.error != nil && [bad.commands count] == 0;
      untouched = untouched
        && [[timeline serializedRepresentation] isEqual: before];
    }
  PASS(named, "a step that fails is named");
  PASS(untouched, "and nothing of the others is left, wherever it is");

  VEBatchCommand *refused = [[[VEBatchCommand alloc] initWithName: @"Late"
    builders: @[ first, remove ]] autorelease];
  refused.didExecute = ^BOOL(NSUInteger index, VECommand *command,
                             NSError **error) {
    (void)command;
    if (index == 1)
      *error = [NSError errorWithDomain: @"test" code: 8 userInfo: nil];
    return index != 1;
  };
  PASS(![refused execute] && refused.error.code == 8
       && [[timeline serializedRepresentation] isEqual: before],
       "what came of a step can be refused, too");

  VEBatchCommand *inner = [[[VEBatchCommand alloc] initWithName: @"Inner"
    builders: @[ first, refuses ]] autorelease];
  VEBatchCommand *outer = [[[VEBatchCommand alloc] initWithName: @"Outer"
    builders: @[ ^VECommand *(NSError **error) {
      (void)error;
      return inner;
    } ]] autorelease];
  PASS(![outer execute] && outer.error.code == 7
       && [[timeline serializedRepresentation] isEqual: before],
       "a batch in a batch passes its reason on");
  PASS(![[[[VEBatchCommand alloc] initWithName: @"Empty" builders: @[]]
           autorelease] isValid], "without a step there is nothing to do");
  [arp release];
  return 0;
}

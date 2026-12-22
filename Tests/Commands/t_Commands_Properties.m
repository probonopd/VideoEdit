/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for the property commands (SPEC 12/14/18):
 * volume, opacity, speed, effect parameters and title payload edits -
 * including validation, old-value restore and coalescing of consecutive
 * sets into a single undo step. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEEffect.h"
#import "VEEditingCommands.h"
#import "VEClipStateCommand.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.12f want %.12f)", desc, v_, w_); } while (0)

static VEClip *AssetClip(NSString *name, double len)
{
  VEClip *c = [VEClip clipWithAssetID:
    [NSString stringWithFormat:@"asset-%@", name]];
  c.sourceIn = 0.0;
  c.sourceOut = len;
  return c;
}

static VETimeline *TimelineWithClip(VEClip **outClip)
{
  VETimeline *tl = [VETimeline new];
  VEClip *c = AssetClip(@"C", 10.0);
  [tl appendClipsToMain:@[ c ]];
  if (outClip != nil)
    *outClip = c;
  return tl;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- volume set / undo / redo --- */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);
    VESetVolumeCommand *cmd =
      [[VESetVolumeCommand alloc] initWithTimeline:tl
                                            clipID:c.uniqueID
                                             value:0.25];
    PASS([cmd execute] == YES, "volume set executes");
    PASS_NEAR(c.volume, 0.25, "volume applied");
    [cmd undo];
    PASS_NEAR(c.volume, 1.0, "undo restores default volume");
    [cmd redo];
    PASS_NEAR(c.volume, 0.25, "redo reapplies volume");

    VESetVolumeCommand *neg =
      [[VESetVolumeCommand alloc] initWithTimeline:tl
                                            clipID:c.uniqueID
                                             value:-1.0];
    PASS(neg.isValid == NO, "negative volume refused by validation");
    PASS_NEAR(c.volume, 0.25, "refused set changed nothing");
  }

  /* --- opacity set / undo / redo --- */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);
    VESetOpacityCommand *cmd =
      [[VESetOpacityCommand alloc] initWithTimeline:tl
                                             clipID:c.uniqueID
                                              value:0.5];
    PASS([cmd execute] == YES, "opacity set executes");
    PASS_NEAR(c.opacity, 0.5, "opacity applied");
    [cmd undo];
    PASS_NEAR(c.opacity, 1.0, "undo restores opacity");
    [cmd redo];
    PASS_NEAR(c.opacity, 0.5, "redo reapplies opacity");

    VESetOpacityCommand *oob =
      [[VESetOpacityCommand alloc] initWithTimeline:tl
                                             clipID:c.uniqueID
                                              value:1.5];
    PASS(oob.isValid == NO, "opacity above one refused");
  }

  /* --- speed changes timeline duration via the source range --- */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);

    VESetSpeedCommand *cmd =
      [[VESetSpeedCommand alloc] initWithTimeline:tl
                                           clipID:c.uniqueID
                                            value:2.0];
    PASS([cmd execute] == YES, "speed set executes");
    PASS_NEAR(c.speed, 2.0, "speed applied");
    PASS_NEAR(c.sourceOut, 10.0,
              "source range untouched in default mode");
    PASS_NEAR([c timelineDuration], 5.0,
              "timeline duration halved automatically");

    [cmd undo];
    PASS_NEAR(c.speed, 1.0, "undo restores normal speed");
    PASS_NEAR([tl totalDuration], 10.0, "duration back to full");

    [cmd redo];
    PASS_NEAR([c timelineDuration], 5.0, "redo doubles speed again");

    VESetSpeedCommand *zero =
      [[VESetSpeedCommand alloc] initWithTimeline:tl
                                           clipID:c.uniqueID
                                            value:0.0];
    PASS(zero.isValid == NO, "zero speed refused");
  }

  /* --- a dragged control is one step, two controls are two --- */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);
    VECommandStack *stack = [[VECommandStack alloc] init];
    for (int i = 1; i <= 3; i++)
      {
        double value = i * 0.5;
        VEClipStateCommand *cmd =
          [[VEClipStateCommand alloc] initWithTimeline:tl
                                                clipID:c.uniqueID
                                                  name:@"Fade In"
                                              mutation:^(VEClip *clip) {
                                                clip.fadeInSeconds = value;
                                              }];
        cmd.coalescingKey = @"fadeIn";
        [stack executeCommand:cmd];
        [cmd release];
      }
    VEClipStateCommand *other =
      [[VEClipStateCommand alloc] initWithTimeline:tl
                                            clipID:c.uniqueID
                                              name:@"Fade Out"
                                          mutation:^(VEClip *clip) {
                                            clip.fadeOutSeconds = 1.0;
                                          }];
    other.coalescingKey = @"fadeOut";
    [stack executeCommand:other];
    [other release];

    [stack undo];
    PASS_NEAR(c.fadeOutSeconds, 0.0, "the other control is its own step");
    PASS_NEAR(c.fadeInSeconds, 1.5, "which leaves the first one alone");
    [stack undo];
    PASS_NEAR(c.fadeInSeconds, 0.0, "one undo takes back the whole drag");
    PASS(stack.canUndo == NO, "and it was one step");
    [stack redo];
    PASS_NEAR(c.fadeInSeconds, 1.5, "redo brings back its last value");
    [stack release];
  }

  /* --- a state change that alters the length keeps the storyline packed */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);
    VEClip *next = [VEClip clipWithAssetID:@"b"];
    next.sourceOut = 4.0;
    [tl appendClipsToMain:@[ next ]];
    [next release];
    double before = next.timelineStart;
    VEClipStateCommand *cmd =
      [[VEClipStateCommand alloc] initWithTimeline:tl
                                            clipID:c.uniqueID
                                              name:@"Shorten"
                                          mutation:^(VEClip *clip) {
                                            clip.sourceOut -= 2.0;
                                          }];
    [cmd execute];
    PASS_NEAR(next.timelineStart, before - 2.0, "the next clip follows");
    [cmd undo];
    PASS_NEAR(next.timelineStart, before, "and goes back on undo");
    [cmd release];
  }

  /* --- effect parameter set / undo / redo --- */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);
    VEEffect *brightness =
      [VEEffect effectWithID:@"brightness" params:@{ @"level": @1.0 }];
    [c.effects addObject:brightness];

    VESetEffectParameterCommand *cmd =
      [[VESetEffectParameterCommand alloc] initWithTimeline:tl
                                                     clipID:c.uniqueID
                                                effectIndex:0
                                              parameterNamed:@"level"
                                                      value:0.5];
    PASS(cmd.isValid == YES, "effect parameter edit validates");
    PASS([cmd execute] == YES, "effect parameter set executes");
    PASS_NEAR([brightness valueForParameterNamed:@"level"], 0.5,
              "parameter updated on the live effect");

    [cmd undo];
    PASS_NEAR([brightness valueForParameterNamed:@"level"], 1.0,
              "undo restores old parameter value");
    [cmd redo];
    PASS_NEAR([brightness valueForParameterNamed:@"level"], 0.5,
              "redo reapplies parameter");

    VESetEffectParameterCommand *badIndex =
      [[VESetEffectParameterCommand alloc] initWithTimeline:tl
                                                     clipID:c.uniqueID
                                                effectIndex:7
                                              parameterNamed:@"level"
                                                      value:1.0];
    PASS(badIndex.isValid == NO || [badIndex execute] == NO,
         "unknown effect index refused");
    PASS_NEAR([brightness valueForParameterNamed:@"level"], 0.5,
              "failed index did not disturb the effect");
  }

  /* --- title payload merge and restore --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *title =
      [VEClip titleClipWithText:@"Hello" durationSeconds:4.0];
    [tl appendClipsToMain:@[ title ]];
    NSDictionary *originalPayload = [title.titlePayload copy];

    VESetTitleTextCommand *cmd =
      [[VESetTitleTextCommand alloc]
        initWithTimeline:tl
                  clipID:title.uniqueID
         titlePayloadMerge:@{ @"text": @"Goodbye",
                              VETitleFontSizeKey: @72 }];
    PASS([cmd execute] == YES, "title merge executes");
    PASS([title.titlePayload[VETitleTextKey] isEqual:@"Goodbye"],
         "text replaced through the merge");
    PASS([title.titlePayload[VETitleFontSizeKey] isEqual:@72],
         "font size replaced through the merge");
    PASS([title.titlePayload[VETitleFontNameKey]
             isEqual:originalPayload[VETitleFontNameKey]],
         "unrelated keys survive the merge");

    [cmd undo];
    PASS_EQUAL(title.titlePayload, originalPayload,
               "undo restores the entire old payload");
    [cmd redo];
    PASS([title.titlePayload[VETitleTextKey] isEqual:@"Goodbye"],
         "redo merges again");

    VEClip *plain = AssetClip(@"P", 3.0);
    VESetTitleTextCommand *nonTitle =
      [[VESetTitleTextCommand alloc] initWithTimeline:tl
                                             clipID:plain.uniqueID
                                   titlePayloadMerge:@{}];
    PASS(nonTitle.isValid == NO,
         "payload edits refuse non-title clips");
  }

  /* --- consecutive property sets coalesce into one undo step --- */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);
    VECommandStack *st = [[VECommandStack alloc] init];

    [st executeCommand:[[VESetVolumeCommand alloc]
                          initWithTimeline:tl
                                    clipID:c.uniqueID
                                     value:0.8]];
    [st executeCommand:[[VESetVolumeCommand alloc]
                          initWithTimeline:tl
                                    clipID:c.uniqueID
                                     value:0.5]];
    [st executeCommand:[[VESetVolumeCommand alloc]
                          initWithTimeline:tl
                                    clipID:c.uniqueID
                                     value:0.9]];
    PASS_NEAR(c.volume, 0.9, "latest value visible after coalesced sets");

    [st undo];
    PASS_NEAR(c.volume, 1.0,
              "one undo returns to the original volume directly");
    PASS(st.canRedo == YES, "merged step is replayable");

    [st redo];
    PASS_NEAR(c.volume, 0.9, "redo lands on the final value");

    [st undo];
    PASS(st.canUndo == NO && st.canRedo == YES,
         "history held exactly one merged step");
  }

  /* --- different clips never coalesce together --- */
  {
    VETimeline *tl = [VETimeline new];
    VEClip *x = AssetClip(@"X", 4.0);
    VEClip *y = AssetClip(@"Y", 4.0);
    [tl appendClipsToMain:@[ x, y ]];
    VECommandStack *st = [[VECommandStack alloc] init];

    [st executeCommand:[[VESetVolumeCommand alloc]
                          initWithTimeline:tl
                                    clipID:x.uniqueID
                                     value:0.8]];
    [st executeCommand:[[VESetVolumeCommand alloc]
                          initWithTimeline:tl
                                    clipID:y.uniqueID
                                     value:0.5]];

    [st undo];
    PASS_NEAR(y.volume, 1.0, "first undo only reverts the second clip");
    PASS_NEAR(x.volume, 0.8, "first clip still carries its new value");
    [st undo];
    PASS_NEAR(x.volume, 1.0, "second undo reverts the first clip");
  }

  /* --- effect parameter coalescing keyed on clip/effect/param --- */
  {
    VEClip *c = nil;
    VETimeline *tl = TimelineWithClip(&c);
    VEEffect *e = [VEEffect effectWithID:@"brightness"
                                  params:@{ @"level": @1.0,
                                            @"gain": @2.0 }];
    [c.effects addObject:e];
    VECommandStack *st = [[VECommandStack alloc] init];

    [st executeCommand:[[VESetEffectParameterCommand alloc]
                          initWithTimeline:tl
                                    clipID:c.uniqueID
                               effectIndex:0
                             parameterNamed:@"level"
                                      value:0.5]];
    [st executeCommand:[[VESetEffectParameterCommand alloc]
                          initWithTimeline:tl
                                    clipID:c.uniqueID
                               effectIndex:0
                             parameterNamed:@"level"
                                      value:0.2]];
    [st undo];
    PASS_NEAR([e valueForParameterNamed:@"level"], 1.0,
              "same-parameter edits merged into one step");
    [st redo];
    PASS_NEAR([e valueForParameterNamed:@"level"], 0.2,
              "redo applies final merged value");

    /* a different parameter on the same effect is an independent step */
    [st removeAllCommands];
    [st executeCommand:[[VESetEffectParameterCommand alloc]
                          initWithTimeline:tl
                                    clipID:c.uniqueID
                               effectIndex:0
                             parameterNamed:@"level"
                                      value:0.5]];
    [st executeCommand:[[VESetEffectParameterCommand alloc]
                          initWithTimeline:tl
                                    clipID:c.uniqueID
                               effectIndex:0
                             parameterNamed:@"gain"
                                      value:3.0]];
    [st undo];
    PASS_NEAR([e valueForParameterNamed:@"gain"], 2.0,
              "different parameter stayed a separate undo step");
    PASS_NEAR([e valueForParameterNamed:@"level"], 0.5,
              "earlier edit unaffected by the second step");
  }

  [arp release];
  return 0;
}

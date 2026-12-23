/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEClip: defaults, speed-driven timeline
 * duration, deep copy independence, transition attach/detach and
 * serialization round trip. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VEClip.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETransitionModel.h"

#define PASS_NEAR(v, want, desc) \
  do { double v_ = (v), w_ = (want); \
       PASS((v_ > w_ - 1e-9) && (v_ < w_ + 1e-9), \
            "%s (got %.9f want %.9f)", desc, v_, w_); } while (0)

static VEEffect *brightnessEffect(double level)
{
  VEEffect *e = [VEEffect new];
  e.effectID = @"brightness";
  e.params = @{ @"level": @(level) };
  return e;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- defaults --- */
  {
    VEClip *c = [VEClip new];
    PASS([c.uniqueID length] == 36, "fresh clip gets UUID uniqueID");
    PASS(c.assetID == nil, "assetID starts nil (title clip by default)");
    PASS(EQ(c.speed, 1.0), "speed defaults to 1.0");
    PASS(c.isReversed == NO, "and a clip plays forwards");
    PASS(EQ(c.volume, 1.0), "volume defaults to 1.0");
    PASS(EQ(c.opacity, 1.0), "opacity defaults to 1.0");
    PASS(c.muted == NO, "clip not muted by default");
    PASS([c.effects count] == 0, "no effects initially");
    PASS(c.transitionIn == nil && c.transitionOut == nil,
         "no transitions attached initially (cut semantics)");
    PASS(c.volumeKeyframes.isEmpty && c.opacityKeyframes.isEmpty
         && c.positionXKeyframes.isEmpty && c.positionYKeyframes.isEmpty
         && c.scaleKeyframes.isEmpty && c.rotationKeyframes.isEmpty,
         "all keyframe tracks start empty");
    PASS(c.isTitleClip == YES, "nil assetID means title clip");
  }

  /* --- Enhance Voice --- */
  {
    VEClip *c = [VEClip new];
    PASS(!c.enhancesVoice && c.voiceSettings == nil,
         "a clip plays its sound as it was recorded");
    c.assetID = @"voice";
    c.sourceOut = 4.0;
    NSDictionary *strong = @{ @"preset": @"strong", @"off": @[ @"limiter" ] };
    c.voiceSettings = strong;
    c.enhancesVoice = YES;
    VEClip *twin = [[c copy] autorelease];
    PASS(twin.enhancesVoice && [twin.voiceSettings isEqual: strong],
         "a copy of a clip has the same Enhance Voice");
    VEClip *read = [VEClip clipWithSerializedRepresentation:
                             [c serializedRepresentation]];
    PASS(read.enhancesVoice && [read.voiceSettings isEqual: strong],
         "and so has one that was saved");
    twin.enhancesVoice = NO;
    [twin restoreFromSerializedRepresentation: [c serializedRepresentation]];
    PASS(twin.enhancesVoice, "undo brings it back");
    VETimeline *timeline = [[VETimeline new] autorelease];
    [timeline appendClipsToMain: @[ c ]];
    VEClip *second = [timeline clipWithID:
      [timeline splitClipWithID: c.uniqueID atTime: 1.5]];
    PASS(second != nil && second.enhancesVoice
         && [second.voiceSettings isEqual: strong],
         "both parts of a split clip have it");
  }

  /* --- timeline duration with speed --- */
  {
    VEClip *c = [VEClip new];
    c.sourceIn = 0.0;
    c.sourceOut = 10.0;
    PASS_NEAR([c timelineDuration], 10.0, "speed 1 keeps duration");
    c.speed = 2.0;
    PASS_NEAR([c timelineDuration], 5.0, "speed 2 halves duration");
    c.speed = 0.5;
    PASS_NEAR([c timelineDuration], 20.0, "speed 0.5 doubles duration");
    c.sourceIn = 4.0;
    PASS_NEAR([c timelineDuration], 12.0,
              "duration derives from source range, not absolute time");
    PASS_NEAR(c.timelineEnd, 0.0 + 12.0,
              "timelineEnd is start plus duration");
  }

  /* --- title clip payload --- */
  {
    VEClip *t = [VEClip titleClipWithText: @"Hello" durationSeconds: 3.0];
    PASS(t.isTitleClip == YES, "factory makes a title clip");
    PASS([t.titlePayload[VETitleTextKey] isEqual: @"Hello"],
         "title text stored under canonical key");
    PASS_NEAR(t.sourceOut - t.sourceIn, 3.0,
              "title duration encoded via source range");
    PASS_NEAR([t timelineDuration], 3.0, "title clip reports its duration");

    NSMutableDictionary *payload =
      [NSMutableDictionary dictionaryWithDictionary: t.titlePayload];
    payload[VETitleTextKey] = @"Changed";
    t.titlePayload = payload;
    NSUInteger storedCount = [payload count];
    [payload setObject: @"Mutated" forKey: @"extra"];
    PASS([t.titlePayload[VETitleTextKey] isEqual: @"Changed"],
         "payload setter stores a copy");
    PASS([t.titlePayload count] == storedCount,
         "mutating source dict does not leak in");
  }

  /* --- transitions attach/detach --- */
  {
    VEClip *c = [VEClip new];
    c.assetID = @"some-asset";

    VETransitionModel *in =
      [VETransitionModel transitionWithID: VETransitionDissolve
                          durationSeconds: 0.5];
    c.transitionIn = in;
    PASS([c.transitionIn.transitionID isEqual: VETransitionDissolve],
         "transition-in attaches");
    PASS_NEAR(c.transitionIn.durationSeconds, 0.5,
              "transition-in keeps duration");

    VETransitionModel *out =
      [VETransitionModel transitionWithID: VETransitionFadeToBlack
                          durationSeconds: 1.25];
    c.transitionOut = out;
    PASS([c.transitionOut.transitionID isEqual: VETransitionFadeToBlack],
         "transition-out attaches");

    c.transitionIn = nil;
    PASS(c.transitionIn == nil, "transition-in detaches via nil");
    PASS(c.transitionOut != nil, "detaching one leaves the other alone");
  }

  /* --- deep copy independence --- */
  {
    VEClip *orig = [VEClip new];
    orig.assetID = @"asset-1";
    orig.timelineStart = 7.0;
    orig.sourceIn = 2.0;
    orig.sourceOut = 12.0;
    orig.speed = 1.5;
    orig.reversed = YES;
    orig.volume = 0.8;
    orig.fadeInSeconds = 1.5;
    orig.fadeOutSeconds = 2.5;
    orig.muted = YES;
    orig.opacity = 0.6;
    [orig.effects addObject: brightnessEffect(1.1)];
    orig.transitionIn =
      [VETransitionModel transitionWithID: VETransitionWipeLeft
                          durationSeconds: 0.75];
    [orig.volumeKeyframes setValue: 0.5 atTime: 1.0];

    VEClip *copy = [orig copy];

    PASS([copy.uniqueID isEqual: orig.uniqueID],
         "copy preserves identity for dedup logic");

    /* mutate the copy; original must stay put */
    copy.timelineStart = 100.0;
    copy.sourceOut = 50.0;
    PASS(EQ(copy.fadeInSeconds, 1.5) && EQ(copy.fadeOutSeconds, 2.5),
         "a copy fades like the original");
    copy.volume = 0.1;
    copy.muted = NO;
    copy.speed = 3.0;

    VEEffect *copiedEffect = copy.effects[0];
    NSMutableDictionary *mut =
      [NSMutableDictionary dictionaryWithDictionary: copiedEffect.params];
    mut[@"level"] = @9.9;
    copiedEffect.params = mut;
    [copy.effects addObject: brightnessEffect(2.0)];
    [copy.opacityKeyframes setValue: 1.0 atTime: 2.0];
    copy.transitionOut =
      [VETransitionModel transitionWithID: VETransitionDissolve
                          durationSeconds: 1.0];
    [copy.volumeKeyframes setValue: 0.9 atTime: 1.0];

    PASS(EQ(orig.timelineStart, 7.0), "copy mutation does not touch start");
    PASS(EQ(orig.sourceOut, 12.0), "copy mutation does not touch sourceOut");
    PASS(EQ(orig.volume, 0.8) && orig.muted == YES,
         "audio fields independent after copy");
    PASS(EQ(orig.speed, 1.5), "speed independent after copy");
    PASS_NEAR([[orig.effects objectAtIndex: 0] params][@"level"].doubleValue,
              1.1, "effect params deep copied, not shared");
    PASS([orig.effects count] == 1, "effects array itself is duplicated");
    PASS(orig.transitionOut == nil,
         "adding transition on copy leaves original detached");
    PASS(orig.volumeKeyframes.count == 1
         && EQ([orig.volumeKeyframes valueAtTime: 1.0], 0.5),
         "keyframe track is deep copied, not shared");
    PASS(orig.opacityKeyframes.isEmpty,
         "separate keyframe tracks do not bleed into each other");

    /* mutate the original after copying; copy must stay put */
    [orig.effects removeAllObjects];
    PASS([copy.effects count] == 2,
         "original mutation does not reach the copy either");
  }

  /* --- serialization round trip --- */
  {
    VEClip *c = [VEClip titleClipWithText: @"Round trip" durationSeconds: 4.0];
    c.timelineStart = 3.5;
    c.speed = 1.25;
    c.volume = 0.7;
    c.fadeInSeconds = 1.5;
    PASS(c.keepsPitch == YES, "a new clip keeps its pitch");
    c.keepsPitch = NO;
    c.fadeOutSeconds = 2.5;
    c.muted = YES;
    c.opacity = 0.4;
    [c.effects addObject: brightnessEffect(1.3)];
    c.transitionIn =
      [VETransitionModel transitionWithID: VETransitionFadeFromBlack
                          durationSeconds: 0.8];
    c.transitionOut =
      [VETransitionModel transitionWithID: VETransitionFadeToWhite
                          durationSeconds: 0.9];
    c.reversed = YES;
    [c.volumeKeyframes setValue: 0.25 atTime: 0.0];
    [c.volumeKeyframes setValue: 1.0 atTime: 1.0];
    [c.scaleKeyframes setValue: 1.5 atTime: 2.0];
    [c.positionXKeyframes setValue: 42.0 atTime: 0.5];

    NSDictionary *ser = [c serializedRepresentation];
    VEClip *back = [VEClip clipWithSerializedRepresentation: ser];

    PASS([back.uniqueID isEqual: c.uniqueID], "id survives round trip");
    PASS(back.isTitleClip == YES, "title-ness survives round trip");
    PASS([back.titlePayload isEqual: c.titlePayload],
         "title payload survives round trip");
    PASS_NEAR(back.timelineStart, 3.5, "start survives round trip");
    PASS_NEAR(back.speed, 1.25, "speed survives round trip");
    PASS(back.isReversed == c.isReversed,
         "playing backwards survives round trip");
    PASS_NEAR(back.volume, 0.7, "volume survives round trip");
    PASS_NEAR(back.fadeInSeconds, 1.5, "the fade in survives round trip");
    PASS(back.keepsPitch == NO, "letting the pitch follow survives round trip");
    PASS_NEAR(back.fadeOutSeconds, 2.5, "the fade out survives round trip");
    PASS(back.muted == YES, "muted flag survives round trip");
    PASS_NEAR(back.opacity, 0.4, "opacity survives round trip");
    PASS_NEAR([back timelineDuration], [c timelineDuration],
              "derived duration identical after round trip");
    PASS([back.effects count] == 1
         && [[back.effects objectAtIndex: 0].effectID
             isEqual: @"brightness"],
         "effects survive round trip");
    PASS([back.transitionIn.transitionID
          isEqual: VETransitionFadeFromBlack]
         && EQ(back.transitionIn.durationSeconds, 0.8),
         "transition-in survives round trip");
    PASS([back.transitionOut.transitionID
          isEqual: VETransitionFadeToWhite],
         "transition-out survives round trip");
    PASS(EQ([back.volumeKeyframes valueAtTime: 0.5], 0.625),
         "volume keyframes survive round trip with interpolation");
    PASS(EQ([back.scaleKeyframes valueAtTime: 2.0], 1.5),
         "scale keyframes survive round trip");
    PASS(EQ([back.positionXKeyframes valueAtTime: 0.5], 42.0),
         "position keyframes survive round trip");
  }

  /* --- asset clip round trip (assetID path) --- */
  {
    VEClip *c = [VEClip new];
    c.assetID = @"ASSET-XYZ";
    c.sourceIn = 5.0;
    c.sourceOut = 15.0;
    NSDictionary *ser = [c serializedRepresentation];
    VEClip *back = [VEClip clipWithSerializedRepresentation: ser];
    PASS([back.assetID isEqual: @"ASSET-XYZ"], "assetID survives round trip");
    PASS_NEAR(back.sourceIn, 5.0, "sourceIn survives round trip");
    PASS_NEAR(back.sourceOut, 15.0, "sourceOut survives round trip");
    PASS(back.isTitleClip == NO, "asset clip stays non-title");
  }

  /* --- restoring a snapshot keeps what the clip owns --- */
  {
    VEClip *c = [VEClip new];
    c.assetID = @"asset-restore";
    c.sourceOut = 5.0;
    c.reversed = YES;
    NSString *identity = [[c.uniqueID copy] autorelease];
    NSDictionary *snapshot = [c serializedRepresentation];

    c.reversed = NO;
    c.sourceOut = 2.0;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [c restoreFromSerializedRepresentation: snapshot];
    [pool release];

    PASS(c.isReversed == YES, "a snapshot restores backwards playback");
    PASS_NEAR(c.sourceOut, 5.0, "and the rest of the clip with it");
    PASS_EQUAL(c.uniqueID, identity,
               "the clip still owns its identity afterwards");
    PASS_EQUAL(c.assetID, @"asset-restore",
               "and the asset it refers to");
    [c release];
  }

  /* --- pointing a clip at other media --- */
  {
    VEClip *c = [VEClip clipWithAssetID: @"old-asset"];
    c.sourceOut = 3.0;
    NSString *identity = [[c.uniqueID copy] autorelease];
    [c replaceSourceWithAssetID: @"new-asset"];
    PASS_EQUAL(c.assetID, @"new-asset", "a clip can be pointed at other media");
    PASS_EQUAL(c.uniqueID, identity, "and stays the same clip");
    PASS_RUNS(({
      for (int i = 0; i < 100; i++)
        [c replaceSourceWithAssetID:
          [NSString stringWithFormat: @"asset-%d", i]];
    }), "the media of a clip can be replaced again and again");
    [c release];
  }

  /* --- silent and invisible are values, not missing ones --- */
  {
    VEClip *c = [VEClip clipWithAssetID: @"a"];
    c.volume = 0.0;
    c.opacity = 0.0;
    VEClip *back = [VEClip clipWithSerializedRepresentation:
                     [c serializedRepresentation]];
    PASS(EQ(back.volume, 0.0), "a silenced clip is silent when reopened");
    PASS(EQ(back.opacity, 0.0), "a hidden clip is hidden when reopened");
    [back release];
    [c release];

    VEClip *old = [VEClip clipWithSerializedRepresentation: @{
                    @"asset-id": @"a" }];
    PASS(old.keepsPitch == YES, "an old file keeps the pitch");
    PASS(EQ(old.volume, 1.0) && EQ(old.opacity, 1.0),
         "an old file without the values gets the neutral ones");
    [old release];
  }

  [arp release];
  return 0;
}

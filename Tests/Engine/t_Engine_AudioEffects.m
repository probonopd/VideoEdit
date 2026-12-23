/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The audio effects a clip carries have to reach the MLT graph, or they
 * are heard neither in the preview nor in the export (SPEC 19). Checked
 * on the serialized graph, where each effect shows up as its filter.
 *
 * Compressor, Reverb and Noise Reduction used to name MLT services this
 * build does not have (swf_amplify, avfilter.audio.reverb, noisered):
 * the engine's own "if (filter)" guard then skips the effect silently,
 * logging a warning but building the project as if it had never been
 * added - a project can synchronize cleanly while every one of its
 * effects does nothing. Each is checked here by name, so a service
 * missing again fails the build instead of failing quietly at runtime. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEAudioEffect.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"

/* A one-clip project with one audio effect on it, built and synchronized;
 * the caller checks its graph. */
static BOOL switchedOn = YES;

static NSString *xmlForEffect(VEAudioEffectType type, NSDictionary *params)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

  VEProject *project = [[VEProject new] autorelease];
  project.settings = settings;

  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  [project addAsset: asset];

  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  VEAudioEffect *effect =
    [VEAudioEffect audioEffectWithType: type params: params];
  effect.enabled = switchedOn;
  [clip.audioEffects addObject: effect];
  [effect release];
  [project.timeline appendClipsToMain: @[ clip ]];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  PASS([engine synchronizeWithProject: project error: &error] == YES,
       "a project with that effect builds (%s)",
       error ? error.localizedDescription.UTF8String : "-");
  PASS([engine renderFrameAtTime: 0.5] != nil,
       "and the preview still renders");
  return [[engine.mltXMLString copy] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- Normalize: dynamic_loudness, present on every MLT build seen --- */
  {
    NSString *xml = xmlForEffect(VEAudioEffectTypeNormalize,
                                 @{ @"target": @(-18.0) });
    PASS([xml rangeOfString: @"dynamic_loudness"].location != NSNotFound,
         "the loudness filter is in the graph");
    PASS([xml rangeOfString: @"-18"].location != NSNotFound,
         "with the target loudness that was asked for");
  }

  /* --- Compressor: sox's compand, a curve built from threshold/ratio --- */
  {
    NSString *xml = xmlForEffect(VEAudioEffectTypeCompressor,
      @{ @"threshold": @(-24.0), @"ratio": @(4.0),
         @"attack": @(10.0), @"release": @(100.0) });
    PASS([xml rangeOfString: @"mlt_service\">sox.compand<"].location != NSNotFound,
         "the compressor is sox's compand filter");
    PASS([xml rangeOfString: @"-24,-24"].location != NSNotFound,
         "with the threshold that was asked for");
  }

  /* --- Reverb: sox's reverb --- */
  {
    NSString *xml = xmlForEffect(VEAudioEffectTypeReverb,
      @{ @"roomSize": @(0.8), @"damping": @(0.2), @"wetDry": @(0.6) });
    PASS([xml rangeOfString: @"mlt_service\">sox.reverb<"].location != NSNotFound,
         "reverb is sox's own reverb filter");
    PASS([xml rangeOfString: @"80 20 80"].location != NSNotFound,
         "with the room size and damping that were asked for");
  }

  /* --- Noise Reduction: a gate, which needs no noise sample --- */
  {
    NSString *xml = xmlForEffect(VEAudioEffectTypeNoiseReduction,
      @{ @"strength": @(0.9) });
    PASS([xml rangeOfString: @"avfilter.agate"].location != NSNotFound,
         "noise reduction is a gate, not a denoiser that MLT ignores");
    /* 27 dB. */
    PASS([xml rangeOfString: @">0.0446684<"].location != NSNotFound,
         "at a reduction the strength asked for");
  }

  switchedOn = NO;
  PASS([xmlForEffect(VEAudioEffectTypeNormalize, @{ @"target": @(-18.0) })
         rangeOfString: @"dynamic_loudness"].location == NSNotFound,
       "an effect that is switched off is not in the graph");

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

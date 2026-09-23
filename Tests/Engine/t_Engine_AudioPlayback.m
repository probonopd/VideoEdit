/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Playing a film in the viewer only ever drove the picture: nothing in
 * the engine connected to a real audio device, so editing was silent
 * and every clip's volume, fades and effects could only be judged by
 * exporting and playing the file somewhere else. -startAudioPlaybackAtTime:
 * opens a real device and plays the timeline's own sound from a given
 * position, alongside whatever draws the picture.
 *
 * This process forces VE_AUDIO_OUTPUT_DEVICE=none before doing anything
 * else: an automated test run must never reach for the machine's real
 * sound card, which is not this process's device to take, unattended,
 * every time the suite runs. What is checked here is therefore what
 * stays true either way - the device list, and that a missing device
 * is reported as such rather than raised or left half set up - not
 * that sound is actually heard, which only a person at a real desktop
 * can judge. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"

@interface VEMLTEngine (AudioPlaybackTestAccess)
- (NSArray<NSString *> *)audioConsumerCandidateNames;
@end

int main(void)
{
  setenv("VE_AUDIO_OUTPUT_DEVICE", "none", 1);
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];

  /* --- before any project has been synchronized --- */
  PASS(![engine startAudioPlaybackAtTime: 0.0],
       "starting playback with nothing to play reports failure");
  PASS_RUNS([engine stopAudioPlayback],
            "stopping when nothing is playing is harmless");

  /* --- the device list, real use only (VE_AUDIO_OUTPUT_DEVICE unset) --- */
  unsetenv("VE_AUDIO_OUTPUT_DEVICE");
  NSArray<NSString *> *real = [engine audioConsumerCandidateNames];
  PASS([real containsObject: @"sdl2_audio"]
       && [real containsObject: @"rtaudio"],
       "SDL2 and RtAudio are both offered (%s)",
       [[real componentsJoinedByString: @", "] UTF8String]);
  PASS([real indexOfObject: @"sdl2_audio"] < [real indexOfObject: @"rtaudio"],
       "SDL2 comes first: it resolves to ALSA or sndio on its own, so no"
       " platform-specific choice is made here");

  /* --- forced off again, the setting a test run and an unattended */
  /* script actually rely on --- */
  setenv("VE_AUDIO_OUTPUT_DEVICE", "none", 1);
  PASS([[engine audioConsumerCandidateNames] count] == 0,
       "VE_AUDIO_OUTPUT_DEVICE=none offers no device at all");

  /* --- a real project, still forced silent: playback must fail the */
  /* same clean way as having nothing loaded, never raise --- */
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 320;
  settings.height = 180;
  VEProject *project = [[VEProject new] autorelease];
  project.settings = settings;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  NSError *error = nil;
  PASS([engine synchronizeWithProject: project error: &error] == YES,
       "the project builds (%s)",
       error ? error.localizedDescription.UTF8String : "-");

  PASS_RUNS(
    {
      PASS(![engine startAudioPlaybackAtTime: 0.5],
           "with no device offered, starting reports failure, not an"
           " exception");
    },
    "and does not raise doing so");
  PASS_RUNS([engine stopAudioPlayback],
            "stopping afterwards is still harmless");

  /* Pressing Play twice in a row - the transport does this on a restart
   * from a new position - must not accumulate state either. */
  PASS_RUNS(
    {
      [engine startAudioPlaybackAtTime: 0.0];
      [engine startAudioPlaybackAtTime: 1.0];
      [engine stopAudioPlayback];
    },
    "starting twice in a row, then stopping once, is harmless too");

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

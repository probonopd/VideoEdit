/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The timeline draws the sound of a clip (SPEC 19). A single thin line
 * says very little, so the envelope is drawn mirrored around the middle
 * of the clip and filled, and it has to reach a useful height for loud
 * material. Needs DISPLAY and ffmpeg for the fixture. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEWaveformStore.h"
#import "VEClipWaveform.h"
#import "VEAudioEffect.h"
#import "VEKeyframes.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#include <unistd.h>

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-wave-%d-%@", (int)getpid(), name]];
}

static BOOL runShell(NSString *command)
{
  NSTask *task = [NSTask new];
  task.launchPath = @"/bin/sh";
  task.arguments = @[ @"-c", command ];
  task.standardOutput = [NSPipe pipe];
  task.standardError = [NSPipe pipe];
  [task launch];
  [task waitUntilExit];
  BOOL ok = [task terminationStatus] == 0;
  [task release];
  return ok;
}

/* The height of the waveform between two times, as a part of the clip's. */
static double HeightOf(VETimelineView *view, VEClip *clip, VETrack *track)
{
  NSRect rect = [view.layout clipRectForClip: clip inTrack: track];
  return NSHeight([[view waveformPathForClip: clip inRect: rect
                                        atX: NSMinX(rect)] bounds])
    / NSHeight(rect);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSString *wav = TemporaryPath(@"tone.wav");
  if (!runShell([NSString stringWithFormat:
        @"ffmpeg -nostdin -loglevel error -y -f lavfi "
        @"-i sine=frequency=440:duration=2:sample_rate=44100 "
        @"-af volume=8 '%@'", wav]))
    {
      fprintf(stderr, "FATAL: could not make the audio fixture\n");
      return 2;
    }

  [VEWaveformStore setCacheBaseDirectory: TemporaryPath(@"cache")];
  VEWaveformStore *store = [VEWaveformStore new];

  VEProject *project = [[VEProject new] autorelease];
  VEMediaAsset *asset = [VEMediaAsset new];
  asset.name = @"tone.wav";
  asset.fileURL = [NSURL fileURLWithPath: wav];
  asset.mediaType = VEMediaTypeAudio;
  asset.hasAudio = YES;
  asset.durationSeconds = 2.0;
  [project addAsset: asset];
  PASS([store generatePeaksForAsset: asset error: NULL],
       "the peaks of the clip are read");

  VEMediaAsset *silent = [VEMediaAsset new];
  silent.name = @"nothing.wav";
  silent.fileURL = [NSURL fileURLWithPath: TemporaryPath(@"nothing.wav")];
  [project addAsset: silent];

  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceOut = 2.0;
  VETrack *music = [project.timeline trackForKind: VETrackKindMusic];
  [music addClip: clip];
  VEClip *quiet = [VEClip clipWithAssetID: silent.uniqueID];
  quiet.sourceOut = 2.0;
  quiet.timelineStart = 3.0;
  [music addClip: quiet];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 400)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: YES];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 800, 400)];
  [window setContentView: view];
  view.project = project;
  view.waveformStore = store;

  NSRect rect = [view.layout clipRectForClip: clip inTrack: music];
  NSBezierPath *path = [view waveformPathForClip: clip
                                          inRect: rect
                                             atX: NSMinX(rect)];
  PASS(path != nil && ![path isEmpty],
       "a clip with sound gets a waveform");
  NSRect bounds = [path bounds];
  PASS(NSHeight(bounds) > NSHeight(rect) * 0.85,
       "which fills the clip when it is loud (%.1f of %.1f)",
       NSHeight(bounds), NSHeight(rect));
  PASS(NSMinY(bounds) >= NSMinY(rect) - 1.0
       && NSMaxY(bounds) <= NSMaxY(rect) + 1.0,
       "and stays inside the clip");
  PASS(fabs(NSMidY(bounds) - NSMidY(rect)) < NSHeight(rect) * 0.2,
       "around the middle of it (%.1f against %.1f)",
       NSMidY(bounds), NSMidY(rect));

  NSRect quietRect = [view.layout clipRectForClip: quiet inTrack: music];
  PASS([view waveformPathForClip: quiet inRect: quietRect
                             atX: NSMinX(quietRect)] == nil,
       "a clip whose sound was never read gets none");

  /* What is heard is what is drawn. A tone at -24 dB, which is where
   * speech is before anybody did something about it. */
  uint16_t values[2000];
  for (int i = 0; i < 2000; i++)
    values[i] = (uint16_t)(32768 * pow(10.0, -24.0 / 20.0));
  /* One sharp peak, narrower than a column of pixels. */
  values[1500] = 32768;
  [[VEPeaks dataWithValues: values count: 2000 rate: 100]
    writeToFile: [store peakFilePathForAssetID: silent.uniqueID]
     atomically: YES];
  silent.durationSeconds = 20.0;
  silent.hasAudio = YES;
  VEClip *talk = [[VEClip clipWithAssetID: silent.uniqueID] autorelease];
  talk.sourceOut = 10.0;
  talk.timelineStart = 6.0;
  [music addClip: talk];
  double before = HeightOf(view, talk, music);
  PASS(before > 0.3 && before < 0.5,
       "speech at its usual level takes a good part of the clip (%.2f)",
       before);
  talk.audioGain = 2.0;
  double louder = HeightOf(view, talk, music);
  PASS(louder > before * 1.2, "gain makes it taller (%.2f)", louder);
  talk.audioGain = 1.0;
  talk.volume = 0.5;
  double quieter = HeightOf(view, talk, music);
  PASS(quieter < before * 0.85, "and less volume lower (%.2f)", quieter);
  talk.volume = 1.0;
  VEAudioEffect *normalize = [VEAudioEffect
    audioEffectWithType: VEAudioEffectTypeNormalize
                 params: @{ @"target": @-14 }];
  [talk.audioEffects addObject: normalize];
  double normalized = HeightOf(view, talk, music);
  PASS(normalized > before * 1.4,
       "normalized it takes most of the clip (%.2f)", normalized);
  [talk.audioEffects removeAllObjects];

  VEPeaks *peaks = [store peaksOfAssetID: silent.uniqueID];
  talk.sourceOut = 20.0;
  VEClipWaveform *sound =
    [[[VEClipWaveform alloc] initWithClip: talk peaks: peaks] autorelease];
  PASS(fabs([sound levelFrom: 6.0 + 14.0 to: 6.0 + 16.0] - 1.0) < 1e-6,
       "a peak between two columns is not lost");
  PASS([sound levelFrom: 6.0 + 21.0 to: 6.0 + 21.1] < 0.0,
       "behind the end of the file there is nothing");
  talk.fadeInSeconds = 4.0;
  PASS([sound levelFrom: 6.9 to: 7.1] < [sound levelFrom: 10.9 to: 11.1] / 3.0,
       "a fade is to be seen");

  /* A file beside the media, as Enhance Voice makes them. */
  __block int told = 0;
  id observer = [[NSNotificationCenter defaultCenter]
    addObserverForName: VEWaveformStoreDidReadSoundFileNotification
                object: store queue: nil
            usingBlock: ^(NSNotification *note) { (void)note; told++; }];
  PASS([store peaksOfSoundFile: wav] == nil,
       "the sound of another file is not waited for");
  for (int i = 0; i < 200 && told == 0; i++)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  PASS(told == 1 && [store peaksOfSoundFile: wav].count >= 190,
       "it is read in the background and announced (%d, %lu)", told,
       (unsigned long)[store peaksOfSoundFile: wav].count);
  [[NSNotificationCenter defaultCenter] removeObserver: observer];

  [view release];
  [window release];
  [store release];
  [asset release];
  [silent release];
  [[NSFileManager defaultManager] removeItemAtPath: wav error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: TemporaryPath(@"cache")
                                             error: NULL];
  [arp release];
  return 0;
}

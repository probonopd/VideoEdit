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
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaAsset.h"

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
  PASS(NSHeight(bounds) > NSHeight(rect) * 0.4,
       "which is tall enough to see (%.1f of %.1f)",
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

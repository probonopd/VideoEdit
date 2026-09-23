/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A move's border used to be drawn on the arriving picture itself, but
 * inside a move qtblend asks for that picture pre-scaled to its own
 * animated size, so the border filter was handed a different frame size
 * on every single render - which MLT's ffmpeg bridge explicitly does
 * not support, and scrubbing across a move like this crashed the whole
 * application. Rendering many frames close together, over a still image
 * (whose GBR pixel format is where it was found), proves the fix: every
 * frame renders, and the frame the engine hands back is always the
 * project's own size, however far the move has travelled. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETransitionModel.h"
#import "VETestFixtures.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;
  VEProject *project = [[VEProject new] autorelease];
  project.settings = settings;

  VEMediaAsset *video = [[VEMediaAsset new] autorelease];
  video.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  VEMediaAsset *image = [[VEMediaAsset new] autorelease];
  image.fileURL = [NSURL fileURLWithPath: VETestPNG()];
  [project addAsset: video];
  [project addAsset: image];

  VEClip *outgoing = [[VEClip clipWithAssetID: video.uniqueID] autorelease];
  outgoing.sourceOut = 2.0;
  VEClip *arriving = [[VEClip clipWithAssetID: image.uniqueID] autorelease];
  arriving.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ outgoing, arriving ]];

  /* Fly In is the one that both rotates and borders, the combination
   * that crashed. */
  VETransitionModel *fly =
    [[VETransitionModel transitionWithID: VETransitionFlyIn
                         durationSeconds: 1.0] autorelease];
  fly.borderColorHex = @"#FFCC00";
  outgoing.transitionOut = fly;
  [project.timeline packMainTrack];

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  NSError *error = nil;
  BOOL synced = [engine synchronizeWithProject: project error: &error];
  PASS(synced, "the project with a bordered, rotated move builds (%s)",
       error ? [[error localizedDescription] UTF8String] : "ok");
  [engine setPreviewSize: NSMakeSize(640, 360)];

  /* Scrubbing renders frames a fraction of a second apart, many times a
   * second - the load that used to crash. */
  NSUInteger rendered = 0;
  for (int i = 0; i <= 40; i++)
    {
      double t = 1.0 + i / 40.0;
      NSImage *frame = [engine renderFrameAtTime: t];
      if (frame == nil)
        continue;
      NSSize size = [frame size];
      if (fabs(size.width - 640.0) < 1.0 && fabs(size.height - 360.0) < 1.0)
        rendered++;
    }
  PASS(rendered == 41,
       "every frame of the move renders at the project's own size (%lu of 41)",
       (unsigned long)rendered);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

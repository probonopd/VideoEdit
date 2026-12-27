/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEMLTEngine with tracks added beyond the four defaults: an added overlay
 * must be rendered (and so exported, which serializes the same graph),
 * stack above the older overlay, and honour its own mute state. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "../../Model/VETimeline.h"
#import "VETestFixtures.h"

static VEClip *twoSecondClip(VEMediaAsset *asset)
{
  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  return clip;
}

static BOOL centerPixel(NSImage *image, double *r, double *g, double *b)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  if (!rep)
    return NO;
  NSColor *c =
    [rep colorAtX: rep.pixelsWide / 2 y: rep.pixelsHigh / 2];
  if (!c)
    return NO;
  *r = c.redComponent;
  *g = c.greenComponent;
  *b = c.blueComponent;
  return YES;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.name = @"red";
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  VEMediaAsset *blue = [VEMediaAsset new];
  blue.name = @"blue";
  blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
  [project addAsset: red];
  [project addAsset: blue];

  /* Red storyline and red first overlay, blue only on the added overlay:
   * only a rendered added overlay stacked on top can turn the center blue. */
  [project.timeline appendClipsToMain: @[ twoSecondClip(red) ]];
  [[project.timeline trackForKind: VETrackKindOverlay]
    addClip: twoSecondClip(red)];
  VETrack *added = [project.timeline addTrackOfKind: VETrackKindOverlay
                                          mediaType: VETrackMediaTypeVideo];
  [added addClip: twoSecondClip(blue)];

  VEMLTEngine *engine = [VEMLTEngine new];
  NSError *error = nil;
  BOOL synced = [engine synchronizeWithProject: project error: &error];
  PASS(synced == YES,
       "%s (%s)", "synchronizeWithProject succeeds",
       error ? error.localizedDescription.UTF8String : "-");
  [engine setPreviewSize: NSMakeSize(320, 180)];

  /* --- the added overlay is rendered on top --- */
  {
    NSImage *frame = [engine renderFrameAtTime: 1.0];
    double r = 0, g = 0, b = 0;
    BOOL got = frame ? centerPixel(frame, &r, &g, &b) : NO;
    PASS(got && b > 0.35 && b > r + 0.15 && b > g + 0.1,
         "%s (r=%.2f g=%.2f b=%.2f)",
         "the added overlay composites above the older overlay", r, g, b);
  }

  /* --- and hidden it is as if it were not there --- */
  {
    added.hidden = YES;
    VETrack *read = [[VETrack trackWithSerializedRepresentation:
      [added serializedRepresentation]] autorelease];
    PASS(read.hidden, "a hidden track is saved as one");
    synced = [engine synchronizeWithProject: project error: &error];
    NSImage *frame = [engine renderFrameAtTime: 1.0];
    double r = 0, g = 0, b = 0;
    BOOL got = frame ? centerPixel(frame, &r, &g, &b) : NO;
    PASS(synced && got && r > 0.55 && r > b + 0.25,
         "a hidden overlay shows the one below it (r=%.2f g=%.2f b=%.2f)",
         r, g, b);
    for (VETrack *track in project.timeline.tracks)
      track.hidden = YES;
    synced = [engine synchronizeWithProject: project error: &error];
    frame = [engine renderFrameAtTime: 1.0];
    got = frame ? centerPixel(frame, &r, &g, &b) : NO;
    PASS(synced && got && r < 0.05 && g < 0.05 && b < 0.05,
         "with every track hidden the picture is black (r=%.2f g=%.2f b=%.2f)",
         r, g, b);
    for (VETrack *track in project.timeline.tracks)
      track.hidden = NO;
  }

  /* --- without the added track the older one is seen --- */
  {
    [added removeAllClips];
    synced = [engine synchronizeWithProject: project error: &error];
    NSImage *frame = [engine renderFrameAtTime: 1.0];
    double r = 0, g = 0, b = 0;
    BOOL got = frame ? centerPixel(frame, &r, &g, &b) : NO;
    PASS(synced && got && r > 0.55 && r > g + 0.25 && r > b + 0.25,
         "%s (r=%.2f g=%.2f b=%.2f)",
         "an emptied overlay shows the one below it", r, g, b);
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

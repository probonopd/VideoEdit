/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Overlay layers and curated effects through the real engine: a title
 * clip on the Titles track must visibly composite mid-timeline, and the
 * catalog brightness effect must change rendered luminance. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEProject.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#include <unistd.h>

/* Single red clip covering the whole timeline. */
static VEProject *makeRedProject(BOOL withBrightnessBoost)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.name = @"red";
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  [project addAsset: red];

  VEClip *clip = [VEClip clipWithAssetID: red.uniqueID];
  clip.sourceIn = 0.5;
  clip.sourceOut = 2.0;
  if (withBrightnessBoost)
    {
      VEEffect *effect = [VEEffectCatalog freshEffectWithID: @"brightness"];
      PASS(effect != nil, "%s", "catalog knows the brightness effect");
      [effect setNumber: 2.0 forParameterNamed: @"level"];
      [clip.effects addObject: effect];
    }
  [project.timeline appendClipsToMain: @[ clip ]];
  return project;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- title overlay composites mid-timeline --- */
  {
    VEProjectSettings *settings = [VEProjectSettings defaultSettings];
    settings.fps = 25.0;
    settings.width = 640;
    settings.height = 360;

    VEProject *project = [VEProject new];
    project.settings = settings;

    VEMediaAsset *blue = [VEMediaAsset new];
    blue.name = @"blue";
    blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
    [project addAsset: blue];

    /* appendClipsToMain owns storyline positions, so the base lands at
     * 0..2 and the title must live inside that window. */
    VEClip *base = [VEClip clipWithAssetID: blue.uniqueID];
    base.sourceIn = 0.0;
    base.sourceOut = 2.0;
    VEClip *title =
      [VEClip titleClipWithText: @"VIDEOTEST" durationSeconds: 1.0];
    /* Transparent title background so the scan proves white glyphs were
     * drawn over the blue footage instead of an opaque card; short fades
     * leave a solidly-opaque middle to sample. */
    NSMutableDictionary *payload = [title.titlePayload mutableCopy];
    [payload removeObjectForKey: VETitleBackgroundColorHexKey];
    payload[VETitleFontSizeKey] = @72;
    payload[VETitleFadeInSecondsKey] = @0.2;
    payload[VETitleFadeOutSecondsKey] = @0.2;
    title.titlePayload = payload;
    title.timelineStart = 0.5;   /* visible 0.5..1.5 */

    [project.timeline appendClipsToMain: @[ base ]];
    [[project.timeline trackForKind: VETrackKindTitles] addClip: title];

    VEMLTEngine *engine = [VEMLTEngine new];
    NSError *error = nil;
    BOOL synced = [engine synchronizeWithProject: project error: &error];
    PASS(synced == YES,
         "%s (%s)", "synchronize with title clip succeeds",
         error ? error.localizedDescription.UTF8String : "-");
    if (getenv("VE_OVL_DEBUG"))
      [engine.mltXMLString writeToFile: @"/tmp/opencode/ovl.xml"
                            atomically: YES
                              encoding: NSUTF8StringEncoding
                                 error: nil];
    [engine setPreviewSize: NSMakeSize(320, 180)];

    /* Before the title appears: pure blue, nothing bright in the middle. */
    NSImage *beforeFrame = [engine renderFrameAtTime: 0.1];
    PASS(beforeFrame != nil, "%s", "frame before title window renders");
    PASS(!VETestHasBrightCenterPixel(beforeFrame),
         "%s", "no bright center pixel before the title appears");

    /* Mid-title-window: white glyph pixels must show up centrally. */
    NSImage *duringFrame = [engine renderFrameAtTime: 1.0];
    PASS(duringFrame != nil, "%s", "frame during title window renders");
    if (getenv("VE_OVL_DEBUG") && duringFrame)
      {
        NSString *dump =
          [NSString stringWithFormat: @"/tmp/opencode/title-dump-%ld.png",
                (long) getpid()];
        NSData *pngData =
          [[NSBitmapImageRep imageRepWithData:
                [duringFrame TIFFRepresentation]]
             representationUsingType: NSPNGFileType
                          properties: @{}];
        [pngData writeToFile: dump atomically: YES];
        NSLog(@"[OVLDEBUG] dumped %@", dump);
      }
    PASS(VETestHasBrightCenterPixel(duringFrame),
         "%s",
         "bright title pixels differ from pure background color case");
  }

  /* --- brightness effect changes rendered luminance --- */
  {
    VEMLTEngine *plainEngine = [VEMLTEngine new];
    NSError *error = nil;
    BOOL synced =
      [plainEngine synchronizeWithProject: makeRedProject(NO)
                                    error: &error];
    PASS(synced == YES,
         "%s (%s)", "plain project synchronizes",
         error ? error.localizedDescription.UTF8String : "-");
    [plainEngine setPreviewSize: NSMakeSize(320, 180)];
    NSImage *plain = [plainEngine renderFrameAtTime: 1.0];
    PASS(plain != nil, "%s", "plain frame renders");

    VEMLTEngine *boostedEngine = [VEMLTEngine new];
    synced =
      [boostedEngine synchronizeWithProject: makeRedProject(YES)
                                      error: &error];
    PASS(synced == YES,
         "%s (%s)", "brightness project synchronizes",
         error ? error.localizedDescription.UTF8String : "-");
    [boostedEngine setPreviewSize: NSMakeSize(320, 180)];
    NSImage *boosted = [boostedEngine renderFrameAtTime: 1.0];
    PASS(boosted != nil, "%s", "boosted frame renders");

    double plainLuma = plain ? VETestMeanLuminance(plain) : -1.0;
    double boostedLuma = boosted ? VETestMeanLuminance(boosted) : -1.0;
    PASS(plainLuma >= 0 && boostedLuma >= 0,
         "%s (%.1f / %.1f)", "both frames measurable",
         plainLuma, boostedLuma);
    PASS(boostedLuma > plainLuma + 10.0,
         "%s (plain %.1f boosted %.1f)",
         "raised brightness level increases luminance",
         plainLuma, boostedLuma);

    /* A clip made half see-through shows the black under it through:
     * the opacity slider without keys or fades once did nothing at all,
     * because it asked MLT for a filter MLT does not have. */
    VEProject *faint = makeRedProject(NO);
    [[faint.timeline.mainTrack.clips firstObject] setOpacity: 0.5];
    VEMLTEngine *faintEngine = [VEMLTEngine new];
    [faintEngine synchronizeWithProject: faint error: NULL];
    [faintEngine setPreviewSize: NSMakeSize(320, 180)];
    double faintLuma =
      VETestMeanLuminance([faintEngine renderFrameAtTime: 1.0]);
    PASS(faintLuma < plainLuma * 0.7,
         "a half see-through clip is darker over black (%.1f against %.1f)",
         faintLuma, plainLuma);
    [faintEngine release];
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

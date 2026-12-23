/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Effects can be added without rebuilding VideoEdit (SPEC 40): a
 * .veeffect file describes an MLT filter and the numbers the user may
 * set on it, and the catalogue offers it next to the built-in ones. What
 * such a file says has to reach the picture, and a file that is broken
 * or that would replace a built-in effect is refused. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEEffect.h"
#import "../../Model/VEEffectCatalog.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "VETestFixtures.h"
#include <unistd.h>

static NSString *PluginDirectory(void)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-plugins-%d", (int)getpid()]];
}

static void writePlugin(NSString *name, id plist)
{
  NSString *path = [[PluginDirectory() stringByAppendingPathComponent: name]
                     stringByAppendingPathExtension: @"veeffect"];
  [plist writeToFile: path atomically: YES];
}

static double luminanceWithEffect(NSString *effectID)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 320;
  settings.height = 180;
  VEProject *project = [VEProject new];
  project.settings = settings;
  VEMediaAsset *asset = [VEMediaAsset new];
  asset.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  [project addAsset: asset];
  [asset release];
  VEClip *clip = [VEClip clipWithAssetID:
                    [[project.assets firstObject] uniqueID]];
  clip.sourceIn = 0.0;
  clip.sourceOut = 2.0;
  if (effectID != nil)
    [clip.effects addObject: [VEEffectCatalog freshEffectWithID: effectID]];
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  VEMLTEngine *engine = [VEMLTEngine new];
  double luma = -1.0;
  if ([engine synchronizeWithProject: project error: NULL])
    {
      [engine setPreviewSize: NSMakeSize(320, 180)];
      NSImage *frame = [engine renderFrameAtTime: 1.0];
      if (frame != nil)
        luma = VETestMeanLuminance(frame);
    }
  [engine release];
  [project release];
  return luma;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  [[NSFileManager defaultManager] createDirectoryAtPath: PluginDirectory()
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];

  writePlugin(@"brighten", @{
    @"id": @"plugin.brighten",
    @"label": @"Brighten",
    @"category": @"Color",
    @"service": @"brightness",
    @"parameters": @[ @{ @"name": @"amount", @"property": @"level",
                         @"default": @2.5, @"min": @0.0, @"max": @4.0 } ] });
  writePlugin(@"broken", @{ @"label": @"No id and no filter" });
  writePlugin(@"impostor", @{
    @"id": @"brightness",
    @"label": @"Not the real brightness",
    @"service": @"brightness",
    @"parameters": @[] });

  NSUInteger loaded =
    [VEEffectCatalog addPluginsFromDirectory: PluginDirectory()];
  PASS(loaded == 1, "the one good plugin is taken (%lu)",
       (unsigned long)loaded);

  VEEffectDefinition *plugin =
    [VEEffectCatalog definitionForEffectID: @"plugin.brighten"];
  PASS(plugin != nil, "and offered next to the built-in effects");
  PASS_EQUAL(plugin.label, @"Brighten", "under its own name");
  PASS(plugin.category == VEEffectCategoryColor, "in its category");
  PASS([[plugin parameterNamed: @"amount"] maximumValue] == 4.0,
       "with the numbers it describes");
  PASS([VEEffectCatalog definitionForEffectID: @"brightness"].label != nil
       && ![[VEEffectCatalog definitionForEffectID: @"brightness"].label
              isEqualToString: @"Not the real brightness"],
       "a plugin cannot replace a built-in effect");

  double plain = luminanceWithEffect(nil);
  double brightened = luminanceWithEffect(@"plugin.brighten");
  PASS(brightened > plain + 10.0,
       "what the plugin says reaches the picture (%.1f against %.1f)",
       brightened, plain);

  [[NSFileManager defaultManager] removeItemAtPath: PluginDirectory()
                                             error: NULL];
  VETestCleanupFixtures();
  [arp release];
  return 0;
}

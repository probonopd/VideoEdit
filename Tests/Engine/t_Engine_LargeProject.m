/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A long film has to open without a long wait (SPEC 33), and clips far
 * down the storyline must still show the right picture. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <time.h>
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
  settings.width = 320;
  settings.height = 180;
  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  red.durationSeconds = 2.0;
  /* Sound makes every clip carry filters, which the rebuilt graph has to
   * attach to media it opened for the one before. */
  red.hasAudio = YES;
  [project addAsset: red];
  VEMediaAsset *blue = [VEMediaAsset new];
  blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
  blue.durationSeconds = 2.0;
  blue.hasAudio = YES;
  [project addAsset: blue];

  NSMutableArray<VEClip *> *clips = [NSMutableArray array];
  for (int i = 0; i < 500; i++)
    {
      VEClip *clip = [VEClip clipWithAssetID:
                        (i % 2 == 0 ? red : blue).uniqueID];
      clip.sourceIn = 0.0;
      clip.sourceOut = 1.0;
      [clips addObject: clip];
      [clip release];
    }
  /* Some cuts dissolve, so clips of one file are also seen at once. */
  for (int i = 20; i < 500; i += 20)
    {
      VETransitionModel *dissolve =
        [VETransitionModel transitionWithID: VETransitionDissolve
                            durationSeconds: 0.4];
      [clips[i] setTransitionOut: dissolve];
      [dissolve release];
    }
  [project.timeline appendClipsToMain: clips];
  [project.timeline packMainTrack];

  VEMLTEngine *engine = [VEMLTEngine new];
  /* The time this process works, whatever else the machine does. */
  clock_t start = clock();
  NSError *error = nil;
  BOOL built = [engine synchronizeWithProject: project error: &error];
  double took = (double)(clock() - start) / CLOCKS_PER_SEC;
  PASS(built, "five hundred clips build (%s)",
       error ? error.localizedDescription.UTF8String : "-");
  PASS(took < 2.0, "without opening a file for each of them (%.2f s)", took);

  /* Every edit builds the graph again; the files are open by then, so an
   * edit in a long film must not wait for them a second time. The graph
   * has been played before the edit, as in the application. */
  [engine setPreviewSize: NSMakeSize(320, 180)];
  [engine renderFrameAtTime: 10.5];
  [engine renderFrameAtTime: 20.3];
  [project.timeline removeClipsClosingGap: @[ [[clips lastObject] uniqueID] ]];
  start = clock();
  built = [engine synchronizeWithProject: project error: &error];
  took = (double)(clock() - start) / CLOCKS_PER_SEC;
  PASS(built && took < 0.25,
       "after an edit it builds again in a moment (%.2f s)", took);

  /* And they are still the right pictures in the right places. */
  [engine setPreviewSize: NSMakeSize(320, 180)];
  NSImage *first = [engine renderFrameAtTime: 0.5];
  NSImage *second = [engine renderFrameAtTime: 1.5];
  NSColor *a = [[VETestBitmapOf(first) colorAtX: 160 y: 90]
    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  NSColor *b = [[VETestBitmapOf(second) colorAtX: 160 y: 90]
    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  PASS([a redComponent] > 0.5 && [b blueComponent] > 0.5,
       "the first clip is red and the second blue (%.2f, %.2f)",
       [a redComponent], [b blueComponent]);

  /* Seven dissolves before it pull clip 151 in by 0.4 s each. */
  NSImage *late = [engine renderFrameAtTime: 150.5 - 7 * 0.4];
  NSColor *c = [[VETestBitmapOf(late) colorAtX: 160 y: 90]
    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  PASS([c redComponent] > 0.5,
       "and clip 151 is red too, far down the film (%.2f)", [c redComponent]);

  /* The small viewer's mirror of the storyline is made only when it is
   * asked for, and then shows the same film. */
  NSImage *small = [engine renderPiPFrameAtTime: 1.5];
  NSColor *d = [[VETestBitmapOf(small) colorAtX: 160 y: 90]
    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  PASS(small != nil && [d blueComponent] > 0.5,
       "the small viewer shows the second clip blue (%.2f)",
       [d blueComponent]);

  /* A recorded demonstration has a caption for every shortcut. */
  VEProject *captions = [VEProject new];
  captions.settings = settings;
  NSMutableArray<VEClip *> *titles = [NSMutableArray array];
  for (int i = 0; i < 1200; i++)
    {
      VEClip *title = [VEClip titleClipWithText:
        [NSString stringWithFormat: @"Caption %d", i] durationSeconds: 1.0];
      [titles addObject: title];
      [title release];
    }
  [captions.timeline appendClipsToMain: titles];
  [captions.timeline packMainTrack];
  VEMLTEngine *captionEngine = [VEMLTEngine new];
  PASS([captionEngine synchronizeWithProject: captions error: &error],
       "twelve hundred titles build");
  took = HUGE_VAL;
  for (int i = 1; i <= 3; i++)
    {
      [captions.timeline removeClipsClosingGap:
        @[ [titles[1200 - i] uniqueID] ]];
      start = clock();
      built = [captionEngine synchronizeWithProject: captions error: &error]
        && built;
      took = MIN(took, (double)(clock() - start) / CLOCKS_PER_SEC);
    }
  PASS(built && took < 0.5,
       "and after an edit again in a moment (%.3f s)", took);
  [captionEngine release];
  [captions release];

  [engine release];
  [project release];
  [red release];
  [blue release];
  VETestCleanupFixtures();
  [arp release];
  return 0;
}

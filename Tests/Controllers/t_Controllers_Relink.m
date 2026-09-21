/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Media that moved (SPEC 31): opening a project whose media is gone must
 * not ask about it while the project is still being read, and pointing an
 * asset at its new place has to reach the picture as well as the saved
 * state, or the relink is lost again at the next start. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VERecoveryStore.h"

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-relink-%d-%@", (int)getpid(), name]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  /* A project referring to a file that is then moved away. */
  NSString *mediaPath = TemporaryPath(@"clip.mp4");
  NSString *movedPath = TemporaryPath(@"moved-clip.mp4");
  [@"not really a film" writeToFile: mediaPath atomically: YES
                           encoding: NSUTF8StringEncoding error: NULL];

  VEProject *project = [VEProject new];
  VEMediaAsset *asset = [VEMediaAsset new];
  asset.name = @"clip.mp4";
  asset.fileURL = [NSURL fileURLWithPath: mediaPath];
  asset.durationSeconds = 4.0;
  [project addAsset: asset];
  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  NSURL *projectURL = [NSURL fileURLWithPath: TemporaryPath(@"p.veproject")];
  PASS([project writeToURL: projectURL error: NULL], "the project is saved");
  [project release];

  [[NSFileManager defaultManager] moveItemAtPath: mediaPath
                                          toPath: movedPath error: NULL];

  VideoDocument *document = [VideoDocument new];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: TemporaryPath(@"recovery")];
  document.recoveryStore = store;
  [store release];

  NSError *error = nil;
  /* Reading must come back on its own: a question asked here would block
   * a project that is not even on screen yet. */
  PASS([document readFromURL: projectURL ofType: @"VideoEdit Project"
                       error: &error],
       "a project whose media is gone still opens (%s)",
       error ? error.localizedDescription.UTF8String : "-");
  PASS([document.project hasMissingAssets],
       "and it knows its media is missing");

  VEMediaAsset *missing = [[document.project missingAssets] firstObject];
  PASS(missing != nil, "the missing asset is named");

  [document relinkDialog: nil
          didRelinkAsset: missing
                   toURL: [NSURL fileURLWithPath: movedPath]];
  PASS([[missing.fileURL path] isEqualToString: movedPath],
       "relinking points the asset at the file in its new place");
  PASS(![document.project hasMissingAssets],
       "and nothing is missing any more");
  PASS([document isDocumentEdited],
       "the relink counts as a change, so it can be saved");

  [document close];
  [document release];
  for (NSString *path in @[ movedPath, TemporaryPath(@"p.veproject") ])
    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: TemporaryPath(@"recovery")
                                             error: NULL];
  [arp release];
  return 0;
}

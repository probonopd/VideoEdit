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
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VECommandStack.h"
#import "VERecoveryStore.h"
#import "VERelinkDialog.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VEMediaBrowserView.h"
#include <unistd.h>

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-relink-%d-%@", (int)getpid(), name]];
}

/* What the dialog does with the files that were found for all it lists. */
static void locate(VideoDocument *document,
                   NSArray<VEMediaAsset *> *files, NSArray<NSString *> *paths)
{
  VERelinkDialog *dialog =
    [[[VERelinkDialog alloc] initWithAssets: files] autorelease];
  NSMutableDictionary *places = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < [files count]; i++)
    places[files[i].uniqueID] = [NSURL fileURLWithPath: paths[i]];
  [document relinkDialog: dialog didFindFiles: places];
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

  long long size = missing.fileSizeBytes;
  locate(document, @[ missing ], @[ @"/gone/too.mp4" ]);
  PASS([document.project hasMissingAssets]
       && ![document.commandStack canUndo],
       "a place without the file is refused");
  locate(document, @[ missing ], @[ movedPath ]);
  PASS([[missing.fileURL path] isEqualToString: movedPath],
       "relinking points the asset at the file in its new place");
  PASS(![document.project hasMissingAssets],
       "and nothing is missing any more");
  PASS([document isDocumentEdited],
       "the relink counts as a change, so it can be saved");
  PASS([document.commandStack canUndo], "and can be undone");
  [document.commandStack undo];
  PASS_EQUAL([missing.fileURL path], mediaPath,
             "undo points it back at the old place");
  PASS(missing.fileSizeBytes == size, "with the size the file had there");
  [document.commandStack redo];
  PASS_EQUAL([missing.fileURL path], movedPath, "redo at the new one");

  /* --- a LUT --- */
  NSString *lut = TemporaryPath(@"warm.cube");
  [@"LUT_3D_SIZE 2\n" writeToFile: lut atomically: YES
                         encoding: NSUTF8StringEncoding error: NULL];
  VEClip *film = [document.project.timeline.mainTrack.clips firstObject];
  VEEffect *effect = [VEEffectCatalog freshEffectWithID: @"lut"];
  effect.filePath = @"/gone/warm.cube";
  [film.effects addObject: effect];
  NSArray<VEMediaAsset *> *files = [document missingFiles];
  PASS([files count] == 1
       && [[[files firstObject].fileURL path] isEqual: @"/gone/warm.cube"],
       "a missing LUT is asked for like missing media");
  locate(document, files, @[ lut ]);
  film = [document.project.timeline.mainTrack.clips firstObject];
  PASS_EQUAL([[film.effects lastObject] filePath], lut,
             "and the effect reads it from its new place");
  PASS([[document missingFiles] count] == 0, "then nothing is missing");
  [document.commandStack undo];
  film = [document.project.timeline.mainTrack.clips firstObject];
  PASS_EQUAL([[film.effects lastObject] filePath], @"/gone/warm.cube",
             "which can be undone");

  /* --- a folder with everything --- */
  missing.fileURL = [NSURL fileURLWithPath: mediaPath];
  files = [document missingFiles];
  PASS([files count] == 2, "a film and a LUT are missing");
  locate(document, files, @[ movedPath, lut ]);
  PASS([[document missingFiles] count] == 0, "both are found at once");
  [document.commandStack undo];
  PASS([[document missingFiles] count] == 2,
       "and one Undo takes both back");
  [[NSFileManager defaultManager] removeItemAtPath: lut error: NULL];

  [document close];
  [document release];
  for (NSString *path in @[ movedPath, TemporaryPath(@"p.veproject") ])
    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: TemporaryPath(@"recovery")
                                             error: NULL];
  [arp release];
  return 0;
}

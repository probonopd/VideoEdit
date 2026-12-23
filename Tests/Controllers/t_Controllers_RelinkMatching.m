/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* When a whole folder of media moved, pointing at its new place must
 * bring back every file at once (SPEC 31). The name alone is not enough:
 * the file must have the size of the lost one, or be the same kind of media
 * of the same length, and our own caches and hidden folders, which hold
 * things of the same name, are not looked into. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VERelinkDialog.h"
#import "VEMediaAsset.h"
#import "VEImportQueue.h"
#import "VEWaveformStore.h"
#import "VEToolLocator.h"
#include <unistd.h>

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-relinkdir-%d-%@", (int)getpid(), name]];
}

static void writeText(NSString *text, NSString *path)
{
  [[NSFileManager defaultManager]
    createDirectoryAtPath: [path stringByDeletingLastPathComponent]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [text writeToFile: path atomically: YES
           encoding: NSUTF8StringEncoding error: NULL];
}

static void writeFile(NSString *path)
{
  writeText(@"x", path);
}

static void writeSound(NSString *path, int seconds)
{
  NSTask *task = [NSTask launchedTaskWithLaunchPath:
    [VEToolLocator pathOfExecutable: @"ffmpeg"] arguments:
      @[ @"-y", @"-v", @"error", @"-f", @"lavfi", @"-i",
         [NSString stringWithFormat: @"sine=d=%d", seconds], path ]];
  [task waitUntilExit];
}

static VEMediaAsset *assetNamed(NSString *name)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = name;
  asset.fileURL = [NSURL fileURLWithPath:
    [@"/gone/for/good" stringByAppendingPathComponent: name]];
  asset.fileSizeBytes = 1;
  return asset;
}

static NSString *Match(VEMediaAsset *asset, NSString *folder)
{
  return [[VERelinkDialog matchesForAssets: @[ asset ]
             inFolder: [NSURL fileURLWithPath: folder]][asset.uniqueID] path];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSString *folder = TemporaryPath(@"new-home");
  writeFile([folder stringByAppendingPathComponent: @"a.mp4"]);
  writeFile([folder stringByAppendingPathComponent: @"deeper/b.mp4"]);
  writeFile([folder stringByAppendingPathComponent: @"deeper/unrelated.mp4"]);

  VEMediaAsset *a = assetNamed(@"a.mp4");
  VEMediaAsset *b = assetNamed(@"b.mp4");
  VEMediaAsset *lost = assetNamed(@"nowhere.mp4");

  NSDictionary<NSString *, NSURL *> *matches =
    [VERelinkDialog matchesForAssets: @[ a, b, lost ]
                            inFolder: [NSURL fileURLWithPath: folder]];

  PASS([matches count] == 2, "the two files that are there are found (%lu)",
       (unsigned long)[matches count]);
  PASS([[matches[a.uniqueID] path] isEqualToString:
          [folder stringByAppendingPathComponent: @"a.mp4"]],
       "a file directly in the folder");
  PASS([[matches[b.uniqueID] path] isEqualToString:
          [folder stringByAppendingPathComponent: @"deeper/b.mp4"]],
       "and one further down in it");
  PASS(matches[lost.uniqueID] == nil,
       "a file that is not there is left missing rather than replaced");

  /* Things that only have the name. */
  NSString *cache = [folder stringByAppendingPathComponent: @"0-cache"];
  [VEWaveformStore setCacheBaseDirectory: cache];
  NSString *right = [folder stringByAppendingPathComponent: @"x/y/film.mp4"];
  writeFile([cache stringByAppendingPathComponent: @"film.mp4"]);
  writeFile([folder stringByAppendingPathComponent: @".trash/film.mp4"]);
  writeFile([folder stringByAppendingPathComponent: @"film.mp4/inside"]);
  writeText(@"another", [folder stringByAppendingPathComponent:
                           @"other/film.mp4"]);
  VEMediaAsset *film = assetNamed(@"film.mp4");
  PASS(Match(film, folder) == nil, "a cache, a hidden file, a folder and "
       "another file of the same name are not the film (%s)",
       [Match(film, folder) UTF8String]);
  writeFile(right);
  PASS_EQUAL(Match(film, folder), right, "the file itself is");
  PASS(![VEImportQueue isUserFolder: [NSHomeDirectory()
          stringByAppendingPathComponent: @"Library"]]
       && [VEImportQueue isUserFolder: [NSHomeDirectory()
             stringByAppendingPathComponent: @"Films"]],
       "the Library folder is nobody's place for films");

  VEMediaAsset *film2 = assetNamed(@"film.mp4");
  film2.fileSizeBytes = 7;
  matches = [VERelinkDialog matchesForAssets: @[ film, film2 ]
                                    inFolder: [NSURL fileURLWithPath: folder]];
  PASS([[matches[film.uniqueID] path] isEqual: right]
       && [[matches[film2.uniqueID] path] hasSuffix: @"other/film.mp4"],
       "two films of the same name each find their own file");

  /* Saved anew by another program: the size differs, the sound does not. */
  NSString *music = [folder stringByAppendingPathComponent: @"music.wav"];
  writeSound(music, 2);
  VEMediaAsset *sound = assetNamed(@"music.wav");
  sound.mediaType = VEMediaTypeAudio;
  sound.durationSeconds = 2.0;
  PASS_EQUAL(Match(sound, folder), music, "the same sound in another size");
  sound.durationSeconds = 5.0;
  PASS(Match(sound, folder) == nil, "but not a sound of another length");
  sound.durationSeconds = 2.0;
  sound.mediaType = VEMediaTypeVideo;
  PASS(Match(sound, folder) == nil, "nor a sound for a film");

  /* A LUT is not probed as media are, and can only have the same name. */
  VEMediaAsset *table = assetNamed(@"warm.cube");
  table.fileSizeBytes = 0;
  NSString *cube = [folder stringByAppendingPathComponent: @"looks/warm.cube"];
  writeText(@"LUT_3D_SIZE 2\n", cube);
  PASS_EQUAL(Match(table, folder), cube, "a LUT is found by its name");

  /* A folder at the old place is not the film. */
  film.fileURL = [NSURL fileURLWithPath:
    [folder stringByAppendingPathComponent: @"film.mp4"]];
  PASS(![film fileExists], "a folder with the name of a film is no film");

  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}

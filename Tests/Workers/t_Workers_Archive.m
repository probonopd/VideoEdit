/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Archiving puts a project and the media it uses into one file, so a film
 * can be moved to another machine without its clips going missing. The
 * proof is the unpacked archive in another place with the originals gone. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEArchiveWriter.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEEffect.h"
#include <unistd.h>

static NSString *base;

static NSString *Path(NSString *name)
{
  return [base stringByAppendingPathComponent: name];
}

static int Run(NSString *command)
{
  NSTask *task = [NSTask launchedTaskWithLaunchPath: @"/bin/sh"
                                          arguments: @[ @"-c", command ]];
  [task waitUntilExit];
  return [task terminationStatus];
}

static void WriteText(NSString *text, NSString *path)
{
  [[NSFileManager defaultManager]
          createDirectoryAtPath: [path stringByDeletingLastPathComponent]
    withIntermediateDirectories: YES attributes: nil error: NULL];
  [text writeToFile: path atomically: YES encoding: NSUTF8StringEncoding
              error: NULL];
}

static NSString *TextOf(NSURL *url)
{
  return [NSString stringWithContentsOfFile: [url path]
                                   encoding: NSUTF8StringEncoding error: NULL];
}

static VEMediaAsset *AddFile(VEProject *project, NSString *name, NSString *text)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = [name lastPathComponent];
  asset.fileURL = [NSURL fileURLWithPath: Path(name)];
  asset.durationSeconds = 3.0;
  asset.thumbnailPath = @"/home/someone/.cache/picture.png";
  asset.fileSizeBytes = [text length];
  WriteText(text, Path(name));
  [project addAsset: asset];
  return asset;
}

/* Makes the archive the way the application does, where nobody else keeps
 * the project and the two places; the error, or nil. */
static NSError *Archive(VEProject *project, NSString *projectPath,
                        NSString *archivePath, BOOL cancel)
{
  __block BOOL done = NO;
  __block NSError *failure = nil;
  VEArchiveWriter *writer = nil;
  @autoreleasepool
    {
      writer = [VEArchiveWriter
        writerWithProject: project
               projectURL: [NSURL fileURLWithPath: projectPath]
               archiveURL: [NSURL fileURLWithPath: archivePath]];
      writer.completionHandler = ^(NSURL *url, NSError *error) {
        failure = [error retain];
        done = [[url path] isEqualToString: archivePath];
      };
      [writer start];
      if (cancel)
        [writer cancel];
    }
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (!done && [deadline timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
  PASS(done, "the archive writer comes to an end");
  [writer release];
  return [failure autorelease];
}

static NSUInteger CountIn(NSString *folder)
{
  return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath: folder
                                                              error: NULL] count];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  base = [[NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-archive-%d", (int)getpid()]] retain];
  NSString *out = Path(@"out");
  [fm createDirectoryAtPath: out withIntermediateDirectories: YES
                 attributes: nil error: NULL];

  VEProject *project = [VEProject new];
  VEMediaAsset *beach = AddFile(project, @"one/Strand \u00fc.mp4", @"beach");
  VEMediaAsset *other = AddFile(project, @"two/Strand \u00fc.mp4", @"other film");
  /* Enough files that a list of them nobody reads would fill a pipe. */
  for (int i = 0; i < 700; i++)
    {
      NSString *name = [@"" stringByPaddingToLength: 150
                                         withString: @"long name "
                                    startingAtIndex: 0];
      AddFile(project, [NSString stringWithFormat: @"many/%@%d.jpg", name, i],
              @"photo");
    }
  VEClip *clip = [VEClip clipWithAssetID: beach.uniqueID];
  clip.sourceOut = 2.0;
  VEEffect *look = [[VEEffect new] autorelease];
  look.effectID = @"lut";
  look.filePath = Path(@"looks/warm.cube");
  WriteText(@"look", look.filePath);
  [clip.effects addObject: look];
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  NSString *projectPath = Path(@"My film.veproject");
  PASS([project writeToURL: [NSURL fileURLWithPath: projectPath] error: NULL],
       "the project is saved");

  NSString *archivePath = [out stringByAppendingPathComponent: @"film.zip"];
  WriteText(@"an older archive", archivePath);
  NSError *error = Archive(project, projectPath, archivePath, NO);
  PASS(error == nil, "the project is archived (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  PASS(CountIn(out) == 1, "with nothing left beside the archive");
  PASS([beach.fileURL isEqual: [NSURL fileURLWithPath:
                                  Path(@"one/Strand \u00fc.mp4")]],
       "the open project still uses its own files");

  /* Another machine: unpacked elsewhere, the originals are not there. */
  NSString *elsewhere = Path(@"elsewhere");
  Run([NSString stringWithFormat:
    @"mkdir '%@' && cd '%@' && unzip -q '%@' && cd .. && rm -r one two many "
    @"looks", elsewhere, elsewhere, archivePath]);
  PASS(CountIn(elsewhere) == 1, "it unpacks into one folder");
  NSString *unpacked = [elsewhere stringByAppendingPathComponent:
                          @"My film/My film.veproject"];
  VEProject *opened = [VEProject projectWithURL:
    [NSURL fileURLWithPath: unpacked] error: &error];
  PASS([opened.assets count] == 702 && !opened.hasMissingAssets,
       "and opens there with all its media (%lu missing)",
       (unsigned long)[opened.missingAssets count]);
  PASS([TextOf([opened assetWithID: beach.uniqueID].fileURL) isEqual: @"beach"]
       && [TextOf([opened assetWithID: other.uniqueID].fileURL)
             isEqual: @"other film"],
       "files of the same name are not mixed up");
  VEEffect *openedLook = [[opened.timeline.allClips firstObject].effects
                            firstObject];
  PASS([TextOf([NSURL fileURLWithPath: openedLook.filePath ?: @""])
          isEqual: @"look"], "the file of an effect comes along");
  PASS([[NSString stringWithContentsOfFile: unpacked
           encoding: NSUTF8StringEncoding error: NULL]
          rangeOfString: @"/home/"].location == NSNotFound,
       "nothing in it names a folder of the old machine");

  /* Saved there and moved on as a whole. */
  [opened writeToURL: [NSURL fileURLWithPath: unpacked] error: NULL];
  Run([NSString stringWithFormat: @"mv '%@' '%@'", elsewhere, Path(@"again")]);
  VEProject *moved = [VEProject projectWithURL: [NSURL fileURLWithPath:
    Path(@"again/My film/My film.veproject")] error: NULL];
  PASS([moved.assets count] == 702 && !moved.hasMissingAssets,
       "a project moved together with its media finds it (%lu missing)",
       (unsigned long)[moved.missingAssets count]);

  /* The first project has lost its files: no half archive. */
  NSData *before = [NSData dataWithContentsOfFile: archivePath];
  error = Archive(project, projectPath, archivePath, NO);
  PASS([error code] == VEArchiveErrorMissingMedia
       && [[error localizedDescription] rangeOfString: @"long name"].location
            != NSNotFound, "missing media is named instead of left out");
  PASS([[NSData dataWithContentsOfFile: archivePath] isEqual: before]
       && CountIn(out) == 1, "and the older archive stays");

  error = Archive(moved, projectPath, archivePath, YES);
  PASS([error code] == VEArchiveErrorCancelled
       && [[NSData dataWithContentsOfFile: archivePath] isEqual: before]
       && CountIn(out) == 1, "cancelling leaves the older archive too");

  error = Archive(moved, projectPath, @"/nonexistent/film.zip", NO);
  PASS([[error localizedDescription] length] > 0,
       "a folder that cannot be written is an error (%s)",
       [[error localizedDescription] UTF8String]);

  [opened release];
  [moved release];
  [project release];
  [fm removeItemAtPath: base error: NULL];
  [base release];
  [arp release];
  return 0;
}

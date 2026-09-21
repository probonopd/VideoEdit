/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Archiving puts a project and the media it uses into one file, so a film
 * can be moved to another machine without its clips going missing. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEArchiveWriter.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VETimeline.h"
#import "VEClip.h"

static NSString *TemporaryPath(NSString *name)
{
  return [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-archive-%d-%@", (int)getpid(), name]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSString *mediaPath = TemporaryPath(@"beach.mp4");
  [@"pretend this is a film" writeToFile: mediaPath atomically: YES
                                encoding: NSUTF8StringEncoding error: NULL];

  VEProject *project = [VEProject new];
  VEMediaAsset *asset = [VEMediaAsset new];
  asset.name = @"beach.mp4";
  asset.fileURL = [NSURL fileURLWithPath: mediaPath];
  asset.durationSeconds = 3.0;
  [project addAsset: asset];
  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceOut = 2.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  NSURL *projectURL = [NSURL fileURLWithPath: TemporaryPath(@"film.veproject")];
  PASS([project writeToURL: projectURL error: NULL], "the project is saved");

  NSURL *archiveURL = [NSURL fileURLWithPath: TemporaryPath(@"film.zip")];
  __block BOOL done = NO;
  __block NSError *failure = nil;
  VEArchiveWriter *writer =
    [VEArchiveWriter writerWithProject: project
                            projectURL: projectURL
                            archiveURL: archiveURL];
  writer.completionHandler = ^(NSURL *url, NSError *error) {
    (void)url;
    failure = [error retain];
    done = YES;
  };
  PASS([writer start], "archiving starts");

  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (!done && [deadline timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];

  PASS(done && failure == nil, "and finishes (%s)",
       failure ? [[failure localizedDescription] UTF8String] : "-");
  PASS([[NSFileManager defaultManager] fileExistsAtPath: [archiveURL path]],
       "the archive is there");

  /* What is inside matters: the project and the film it uses. */
  NSTask *list = [NSTask new];
  list.launchPath = @"/bin/sh";
  list.arguments = @[ @"-c",
    [NSString stringWithFormat: @"unzip -l '%@'", [archiveURL path]] ];
  NSPipe *pipe = [NSPipe pipe];
  list.standardOutput = pipe;
  list.standardError = [NSPipe pipe];
  [list launch];
  NSData *output = [[pipe fileHandleForReading] readDataToEndOfFile];
  [list waitUntilExit];
  [list release];
  NSString *contents = [[[NSString alloc] initWithData: output
    encoding: NSUTF8StringEncoding] autorelease];

  PASS([contents rangeOfString: @"film.veproject"].location != NSNotFound,
       "with the project in it");
  PASS([contents rangeOfString: @"beach.mp4"].location != NSNotFound,
       "and the media it refers to");

  [failure release];
  [writer release];
  [project release];
  [asset release];
  for (NSString *path in @[ mediaPath, [projectURL path], [archiveURL path] ])
    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [arp release];
  return 0;
}

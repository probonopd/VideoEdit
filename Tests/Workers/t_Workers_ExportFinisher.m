/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* An export wrote straight to the chosen file: canceling it left a broken
 * film, over whatever film had that name before, and chapters were offered
 * but never written. A film is now rendered under a hidden working name
 * and takes its own name only when it is whole. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEExportFinisher.h"
#import "VETestFixtures.h"

static NSString *Shell(NSString *command)
{
  FILE *pipe = popen([command UTF8String], "r");
  char buffer[4096];
  size_t got = fread(buffer, 1, sizeof(buffer) - 1, pipe);
  buffer[got] = 0;
  pclose(pipe);
  return [NSString stringWithUTF8String: buffer];
}

/* Names in the folder, hidden ones too. */
static NSString *Listing(NSString *dir)
{
  return [Shell([NSString stringWithFormat: @"ls -A '%@'", dir])
    stringByTrimmingCharactersInSet: [NSCharacterSet newlineCharacterSet]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *video = WEVideoWithSine();
  NSString *dir = [WEFixtureDir() stringByAppendingPathComponent: @"Über 'uns'"];
  dir = [dir stringByReplacingOccurrencesOfString: @"'" withString: @"\""];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  NSString *path = [dir stringByAppendingPathComponent: @"Mein Film.mp4"];

  NSString *working = [VEExportFinisher workingPathForPath: path];
  PASS([[working stringByDeletingLastPathComponent] isEqualToString: dir]
       && [[working lastPathComponent] hasPrefix: @"."],
       "the working file is hidden and on the same disk as the film");

  /* An older film of that name. */
  [@"old" writeToFile: path atomically: YES
             encoding: NSUTF8StringEncoding error: NULL];

  NSError *error = nil;
  NSError *warning = nil;
  [@"garbage" writeToFile: working atomically: YES
                 encoding: NSUTF8StringEncoding error: NULL];
  PASS(![VEExportFinisher finishWorkingFile: working path: path
          expectedSeconds: 3.0 chapters: nil container: @"mp4"
          warning: &warning error: &error]
       && [error code] == VEExportFinisherErrorIncomplete,
       "a file that is no film is refused");
  PASS_EQUAL(Listing(dir), @"Mein Film.mp4", "and removed");
  PASS_EQUAL([NSString stringWithContentsOfFile: path
                                       encoding: NSUTF8StringEncoding error: NULL],
             @"old", "while the older film is still there");

  [fm copyItemAtPath: video toPath: working error: NULL];
  error = nil;
  PASS(![VEExportFinisher finishWorkingFile: working path: path
          expectedSeconds: 60.0 chapters: nil container: @"mp4"
          warning: &warning error: &error] && error != nil,
       "a film that stops early is refused");

  [fm copyItemAtPath: video toPath: working error: NULL];
  NSArray *chapters = @[
    @{ @"time": @1.5, @"label": @"Zweites; = Kapitel #2" },
    @{ @"time": @0.0, @"label": @"Anfang" } ];
  error = nil;
  PASS([VEExportFinisher finishWorkingFile: working path: path
         expectedSeconds: 3.0 chapters: chapters container: @"mp4"
         warning: &warning error: &error] && error == nil && warning == nil,
       "a whole film is accepted");
  PASS_EQUAL(Listing(dir), @"Mein Film.mp4", "nothing is left beside it");
  [fm copyItemAtPath: path toPath: [WEFixtureDir()
    stringByAppendingPathComponent: @"out.mp4"] error: NULL];
  NSString *probe = Shell([NSString stringWithFormat:
    @"ffprobe -v error -show_entries chapter=start_time:chapter_tags=title "
    @"-of csv=p=0 %@/out.mp4", WEFixtureDir()]);
  PASS_EQUAL(probe, @"0.000000,Anfang\n1.500000,Zweites; = Kapitel #2\n",
             "with its chapters, in order");

  /* Players begin the first chapter with the film, wherever it is put, and
   * move all others by as much. */
  [fm copyItemAtPath: video toPath: working error: NULL];
  [VEExportFinisher finishWorkingFile: working path: path expectedSeconds: 3.0
    chapters: @[ @{ @"time": @1.0, @"label": @"Der Hund" } ] container: @"mp4"
    warning: &warning error: &error];
  [fm removeItemAtPath: [WEFixtureDir()
    stringByAppendingPathComponent: @"out.mp4"] error: NULL];
  [fm copyItemAtPath: path toPath: [WEFixtureDir()
    stringByAppendingPathComponent: @"out.mp4"] error: NULL];
  PASS_EQUAL(Shell([NSString stringWithFormat:
    @"ffprobe -v error -show_entries chapter=start_time:chapter_tags=title "
    @"-of csv=p=0 %@/out.mp4", WEFixtureDir()]),
    @"0.000000,Beginning\n1.000000,Der Hund\n",
    "a chapter that begins later has one in front of it");

  /* A container ffmpeg does not know: the film is kept all the same. */
  [fm copyItemAtPath: video toPath: working error: NULL];
  PASS([VEExportFinisher finishWorkingFile: working path: path
         expectedSeconds: 3.0 chapters: chapters container: @"nonsense"
         warning: &warning error: &error]
       && [warning code] == VEExportFinisherErrorChapters,
       "a film without its chapters is kept, and that is said");
  PASS_EQUAL(Listing(dir), @"Mein Film.mp4", "again with nothing beside it");

  [fm copyItemAtPath: video toPath: working error: NULL];
  error = nil;
  [fm removeItemAtPath: path error: NULL];
  [fm createDirectoryAtPath: path withIntermediateDirectories: NO
                 attributes: nil error: NULL];
  PASS(![VEExportFinisher finishWorkingFile: working path: path
          expectedSeconds: 3.0 chapters: nil container: @"mp4"
          warning: &warning error: &error]
       && [error code] == VEExportFinisherErrorCannotMove,
       "a name that is a folder is an error");
  PASS_EQUAL(Listing(dir), @"Mein Film.mp4", "that leaves nothing behind");
  PASS([VEExportFinisher freeBytesForPath: path] > 0
       && [VEExportFinisher diskFullErrorForPath: path] == nil,
       "and a disk with room is not called full");

  WECleanupFixtures();
  [arp release];
  return 0;
}

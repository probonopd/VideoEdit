/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Saving must never cost the project that is already there: when the new
 * file cannot be written completely the old one stays, nothing is left
 * beside it and the error says why. A small memory disk stands for the full
 * disk where the test may mount one, a limit on the file size elsewhere. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VESafeFile.h"
#import "VEProject.h"
#import "VERecoveryStore.h"

#include <signal.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>

static NSUInteger CountIn(NSString *folder)
{
  return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath: folder
                                                              error: NULL] count];
}

static int Run(NSString *command)
{
  NSTask *task = [NSTask launchedTaskWithLaunchPath: @"/bin/sh"
                                          arguments: @[ @"-c", command ]];
  [task waitUntilExit];
  return [task terminationStatus];
}

static VEProject *ProjectWithNotes(NSUInteger length)
{
  VEProject *project = [[VEProject new] autorelease];
  project.metadata.notes = [@"" stringByPaddingToLength: length
                                             withString: @"note "
                                        startingAtIndex: 0];
  return project;
}

/* Everything that writes a project, in a folder without room for the big
 * one but with a complete small one in it. */
static void CheckNoRoom(NSString *folder, const char *where)
{
  NSString *path = [folder stringByAppendingPathComponent: @"film.veproject"];
  NSURL *url = [NSURL fileURLWithPath: path];
  NSData *before = [NSData dataWithContentsOfFile: path];
  NSUInteger count = CountIn(folder);

  NSError *error = nil;
  PASS(![ProjectWithNotes(3000000) writeToURL: url error: &error],
       "%s: a project that does not fit is not saved", where);
  PASS([[error localizedDescription] length] > 0
         && [[error localizedRecoverySuggestion] length] > 0,
       "%s: and the error says so", where);
  PASS([before length] > 0
         && [[NSData dataWithContentsOfFile: path] isEqual: before],
       "%s: the old project is untouched", where);
  PASS(CountIn(folder) == count, "%s: nothing is left beside it", where);

  VERecoveryStore *store =
    [[[VERecoveryStore alloc] initWithDirectory: folder] autorelease];
  error = nil;
  PASS(![store saveProject: ProjectWithNotes(3000000)
                identifier: @"record" originalURL: nil error: &error]
         && error != nil && CountIn(folder) == count,
       "%s: a recovery record that does not fit is reported, not left half",
       where);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-safefile-%d", (int)getpid()]];
  [fm createDirectoryAtPath: folder withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  NSString *path = [folder stringByAppendingPathComponent: @"film.veproject"];
  NSURL *url = [NSURL fileURLWithPath: path];

  NSError *error = nil;
  PASS([ProjectWithNotes(10) writeToURL: url error: &error] && error == nil,
       "a project is saved");
  chmod([path fileSystemRepresentation], 0640);
  PASS([ProjectWithNotes(20) writeToURL: url error: &error]
         && CountIn(folder) == 1, "and saved again in its place");
  struct stat info;
  stat([path fileSystemRepresentation], &info);
  PASS((info.st_mode & 0777) == 0640, "who may read it does not change");

  NSString *link = [folder stringByAppendingPathComponent: @"link"];
  symlink([path fileSystemRepresentation], [link fileSystemRepresentation]);
  PASS([VESafeFile writeData: [@"new" dataUsingEncoding: NSUTF8StringEncoding]
                      toPath: link error: NULL]
         && [[NSString stringWithContentsOfFile: path
                encoding: NSUTF8StringEncoding error: NULL] isEqual: @"new"]
         && lstat([link fileSystemRepresentation], &info) == 0
         && S_ISLNK(info.st_mode),
       "through a link the file itself is written");
  [fm removeItemAtPath: link error: NULL];

  error = nil;
  PASS(![ProjectWithNotes(10) writeToURL:
          [NSURL fileURLWithPath: @"/nonexistent/film.veproject"]
                                   error: &error] && error != nil,
       "a folder that is not there is an error with words");

  [ProjectWithNotes(10) writeToURL: url error: NULL];
  struct rlimit before, limit;
  getrlimit(RLIMIT_FSIZE, &before);
  signal(SIGXFSZ, SIG_IGN);
  limit = before;
  limit.rlim_cur = 200000;
  setrlimit(RLIMIT_FSIZE, &limit);
  CheckNoRoom(folder, "limit");
  setrlimit(RLIMIT_FSIZE, &before);

  if (geteuid() == 0
      && Run([NSString stringWithFormat:
           @"mount -t tmpfs -o size=256k tmpfs '%@' 2>/dev/null", folder]) == 0)
    {
      [ProjectWithNotes(10) writeToURL: url error: NULL];
      CheckNoRoom(folder, "full disk");
      error = nil;
      [ProjectWithNotes(3000000) writeToURL: url error: &error];
      PASS([error code] == VESafeFileErrorDiskFull,
           "a full disk is called a full disk");
      Run([NSString stringWithFormat: @"umount '%@'", folder]);
    }

  [fm removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}

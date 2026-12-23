/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VERecoveryStore (SPEC 32): unsaved projects
 * are kept in recovery records next to, never on top of, their files, and
 * after a crash only the records of processes that are gone are offered. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VERecoveryStore.h"
#import "VEProject.h"
#include <unistd.h>

static NSString *TemporaryDirectory(void)
{
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-recovery-%d", (int)getpid()]];
  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  return dir;
}

/* The identifier of a process that has certainly ended. */
static int EndedProcessIdentifier(void)
{
  NSTask *task = [NSTask launchedTaskWithLaunchPath: @"/bin/sh"
                                          arguments: @[ @"-c", @"exit 0" ]];
  [task waitUntilExit];
  return [task processIdentifier];
}

/* What a crashed process leaves behind: its record, with its identifier. */
static void PretendRecordWasLeftBy(VERecoveryStore *store, NSString *identifier,
                                   int pid)
{
  NSString *path = [store pathForIdentifier: identifier];
  NSMutableDictionary *record =
    [[NSDictionary dictionaryWithContentsOfFile: path] mutableCopy];
  record[@"processIdentifier"] = @(pid);
  [record writeToFile: path atomically: YES];
  [record release];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = TemporaryDirectory();
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: dir];

  PASS([[store recordsLeftByEndedProcesses] count] == 0,
       "an empty store has nothing to recover");

  VEProject *untitled = [[VEProject alloc] init];
  untitled.metadata.notes = @"never saved";
  NSError *error = nil;
  PASS([store saveProject: untitled
               identifier: @"doc-a"
              originalURL: nil
                    error: &error] && error == nil,
       "an unsaved project is written to the store");
  PASS([[NSFileManager defaultManager]
         fileExistsAtPath: [store pathForIdentifier: @"doc-a"]],
       "the record lives in the store's directory");
  PASS([[store recordsLeftByEndedProcesses] count] == 0,
       "records of the running process are not offered");

  NSURL *original = [NSURL fileURLWithPath: @"/projects/holiday.veproject"];
  VEProject *saved = [[VEProject alloc] init];
  saved.metadata.notes = @"edited after saving";
  [store saveProject: saved identifier: @"doc-b" originalURL: original
               error: NULL];

  /* Both records now look like those of a process that crashed. */
  int ended = EndedProcessIdentifier();
  PretendRecordWasLeftBy(store, @"doc-a", ended);
  PretendRecordWasLeftBy(store, @"doc-b", ended);

  NSArray<VERecoveryRecord *> *records = [store recordsLeftByEndedProcesses];
  PASS([records count] == 2, "records of ended processes are offered");

  VERecoveryRecord *recordA = nil;
  VERecoveryRecord *recordB = nil;
  for (VERecoveryRecord *r in records)
    {
      if ([r.identifier isEqualToString: @"doc-a"])
        recordA = r;
      if ([r.identifier isEqualToString: @"doc-b"])
        recordB = r;
    }
  PASS(recordA != nil && recordB != nil, "each record keeps its identifier");
  PASS_EQUAL(recordA.project.metadata.notes, @"never saved",
             "the recovered project holds the unsaved work");
  PASS(recordA.originalURL == nil,
       "a never saved project is recovered as untitled");
  PASS_EQUAL(recordB.originalURL, original,
             "a saved project is recovered for its own file");
  PASS_EQUAL(recordB.project.metadata.notes, @"edited after saving",
             "the edits made after saving are recovered");

  [store removeRecordWithIdentifier: @"doc-a"];
  PASS([[store recordsLeftByEndedProcesses] count] == 1,
       "a removed record is not offered again");
  [store removeRecordWithIdentifier: @"doc-a"];
  PASS([[store recordsLeftByEndedProcesses] count] == 1,
       "removing a record twice is harmless");

  /* A record that cannot be read is not silently dropped. */
  [@"not a plist" writeToFile: [store pathForIdentifier: @"broken"]
                   atomically: YES
                     encoding: NSUTF8StringEncoding
                        error: NULL];
  BOOL raised = NO;
  @try
    {
      [store recordsLeftByEndedProcesses];
    }
  @catch (NSException *e)
    {
      raised = YES;
    }
  PASS(raised, "an unreadable record raises instead of being ignored");

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [saved release];
  [untitled release];
  [store release];
  [arp release];
  return 0;
}

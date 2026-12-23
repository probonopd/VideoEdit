/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A document keeps its unsaved changes in a recovery record shortly after
 * each edit, drops the record once the changes are saved, and a document
 * restored from a record after a crash continues that work (SPEC 32). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VERecoveryStore.h"
#include <unistd.h>

static void RunFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void AddOverlayTrack(VideoDocument *document)
{
  VEAddTrackCommand *edit =
    [[VEAddTrackCommand alloc] initWithTimeline: document.project.timeline
                                           kind: VETrackKindOverlay
                                      mediaType: VETrackMediaTypeVideo];
  [document.commandStack executeCommand: edit];
  [edit release];
}

static NSUInteger RecordCount(NSString *dir)
{
  NSUInteger count = 0;
  for (NSString *name in [[NSFileManager defaultManager]
                           contentsOfDirectoryAtPath: dir error: NULL])
    {
      if ([[name pathExtension] isEqualToString: @"verecovery"])
        count++;
    }
  return count;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-docrecovery-%d", (int)getpid()]];
  NSString *storeDir = [base stringByAppendingPathComponent: @"Recovery"];
  [[NSFileManager defaultManager] removeItemAtPath: base error: NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath: base
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory: storeDir];

  NSURL *url = [NSURL fileURLWithPath:
    [base stringByAppendingPathComponent: @"film.veproject"]];
  VEProject *initial = [[VEProject alloc] init];
  [initial writeToURL: url error: NULL];

  NSDocumentController *dc = [NSDocumentController sharedDocumentController];
  VideoDocument *document =
    [dc openDocumentWithContentsOfURL: url display: YES error: NULL];
  document.recoveryStore = store;

  RunFor(3.0);
  PASS(RecordCount(storeDir) == 0, "an unchanged project leaves no record");

  AddOverlayTrack(document);
  NSUInteger editedTracks = [document.project.timeline.tracks count];
  RunFor(3.0);
  PASS(RecordCount(storeDir) == 1, "an edit is kept in a recovery record");

  VEProject *onDisk = [VEProject projectWithURL: url error: NULL];
  PASS([onDisk.timeline.tracks count] < editedTracks,
       "keeping the record leaves the project file untouched");
  [onDisk release];

  [document saveDocument: nil];
  PASS(RecordCount(storeDir) == 0, "saving drops the record");

  AddOverlayTrack(document);
  RunFor(3.0);
  PASS(RecordCount(storeDir) == 1, "a later edit is kept again");

  /* Pretend the process that wrote the record has crashed. */
  NSString *path = [storeDir stringByAppendingPathComponent:
    [[[NSFileManager defaultManager]
       contentsOfDirectoryAtPath: storeDir error: NULL] firstObject]];
  NSTask *ended = [NSTask launchedTaskWithLaunchPath: @"/bin/sh"
                                           arguments: @[ @"-c", @"exit 0" ]];
  [ended waitUntilExit];
  NSMutableDictionary *raw =
    [[NSDictionary dictionaryWithContentsOfFile: path] mutableCopy];
  raw[@"processIdentifier"] = @([ended processIdentifier]);
  [raw writeToFile: path atomically: YES];
  [raw release];

  NSArray<VERecoveryRecord *> *records = [store recordsLeftByEndedProcesses];
  PASS([records count] == 1, "the crashed document's record is offered");

  VideoDocument *restored = [[VideoDocument alloc] init];
  restored.recoveryStore = store;
  [restored restoreFromRecoveryRecord: records[0]];
  [dc addDocument: restored];
  [restored makeWindowControllers];

  PASS([restored.project.timeline.tracks count] == editedTracks + 1,
       "the restored document holds the unsaved edits");
  PASS_EQUAL([restored fileURL], url,
             "the restored document saves to its original file");
  PASS([restored isDocumentEdited],
       "the restored document still has unsaved changes");

  RunFor(3.0);
  PASS(RecordCount(storeDir) == 1,
       "the restored document keeps using the same record");

  [restored saveDocument: nil];
  PASS(RecordCount(storeDir) == 0, "saving the restored work drops the record");
  VEProject *saved = [VEProject projectWithURL: url error: NULL];
  PASS([saved.timeline.tracks count] == editedTracks + 1,
       "the recovered edits reach the project file");
  [saved release];

  [[NSFileManager defaultManager] removeItemAtPath: base error: NULL];
  PASS_RUNS(([document close], [restored close], [restored release]),
            "both projects close");
  [initial release];
  [arp release];
  return 0;
}

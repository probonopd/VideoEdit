/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* File > Open goes through NSDocumentController, which only opens files
 * whose extension the application's Info plist declares under NSTypes and
 * creates the document class named there. The built application's plist is
 * installed as this tool's own because that is what NSDocumentController
 * reads at run time. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"
#import "VEMediaEngine.h"
#import "MainWindowController.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VERecoveryStore.h"
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
  PASS(info[@"NSTypes"] != nil,
       "the test runs with the application's Info plist");

  NSDictionary *projectType = nil;
  for (NSDictionary *type in info[@"NSTypes"])
    {
      if ([type[@"NSUnixExtensions"] containsObject: @"veproject"])
        projectType = type;
    }
  PASS(projectType != nil, "the plist declares the veproject extension");
  PASS_EQUAL(projectType[@"NSName"], VEProjectFileType,
             "the declared type is the one documents are saved as");

  /* Without these every window of the desktop shows the toolkit's mark. */
  PASS([[NSImage imageNamed: info[@"NSIcon"]] size].width >= 128.0,
       "the application has an icon");
  PASS([[NSImage imageNamed: projectType[@"NSIcon"]] size].width >= 128.0
       && ![projectType[@"NSIcon"] isEqual: info[@"NSIcon"]],
       "and its projects have one of their own");

  NSDocumentController *dc = [NSDocumentController sharedDocumentController];
  PASS_EQUAL([dc typeFromFileExtension: @"veproject"], VEProjectFileType,
             "the open panel accepts project files");
  PASS([VideoDocument isNativeType: VEProjectFileType],
       "projects can be read and saved in the same type");

  Class documentClass = NSClassFromString(projectType[@"NSDocumentClass"]);
  PASS(documentClass == [VideoDocument class],
       "opening a project creates a VideoDocument");

  /* A saved project read back through the declared type. */
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-open-%d.veproject", (int)getpid()]];
  NSURL *url = [NSURL fileURLWithPath: path];
  VEProject *saved = [[VEProject alloc] init];
  saved.metadata.notes = @"opened through File > Open";
  VEClip *title = [VEClip titleClipWithText: @"Opened"
                            durationSeconds: 3.0];
  [[saved.timeline trackForKind: VETrackKindTitles] addClip: title];
  [title release];
  PASS([saved writeToURL: url error: NULL], "a project is written");

  /* What File > Open does with the chosen file. */
  NSError *error = nil;
  VideoDocument *document =
    [dc openDocumentWithContentsOfURL: url display: YES error: &error];
  /* Keeps the edit below out of the user's own recovery records. */
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [path stringByAppendingString: @"-recovery"]];
  document.recoveryStore = store;
  [store release];
  PASS([document isKindOfClass: [VideoDocument class]] && error == nil,
       "the document controller opens the project");
  PASS_EQUAL(document.project.metadata.notes, saved.metadata.notes,
             "the opened document holds the saved project");
  /* GNUstep appends the folder to a represented file's name. */
  PASS([[[document.mainWindowController window] title]
         hasPrefix: [document displayName]],
       "the window is titled after the opened project");
  PASS([document.engine duration] > 2.9,
       "the preview knows the opened project's clips");

  PASS(![document isDocumentEdited], "a freshly opened project is unchanged");
  NSMenuItem *saveItem = [[NSMenuItem alloc] initWithTitle: @"Save"
                                                    action: @selector(saveDocument:)
                                             keyEquivalent: @""];
  PASS(![document validateMenuItem: saveItem],
       "Save is not offered while nothing changed");

  /* An edit goes through the command stack like every edit in the app. */
  VEAddTrackCommand *edit =
    [[VEAddTrackCommand alloc] initWithTimeline: document.project.timeline
                                           kind: VETrackKindOverlay
                                      mediaType: VETrackMediaTypeVideo];
  [document.commandStack executeCommand: edit];
  [edit release];
  PASS([document isDocumentEdited], "an edit marks the project as changed");
  PASS([document validateMenuItem: saveItem], "an edit makes Save available");

  /* File > Save writes back to the opened file without asking. */
  NSUInteger tracks = [document.project.timeline.tracks count];
  [document saveDocument: nil];
  VEProject *reread = [VEProject projectWithURL: url error: NULL];
  PASS([reread.timeline.tracks count] == tracks,
       "saving writes the edited project back to its file");
  PASS(![document isDocumentEdited], "saving leaves the project unchanged");
  [saveItem release];

  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [[NSFileManager defaultManager]
    removeItemAtPath: [path stringByAppendingString: @"-recovery"] error: NULL];
  PASS_RUNS([document close], "the opened project closes");
  [saved release];
  [arp release];
  return 0;
}

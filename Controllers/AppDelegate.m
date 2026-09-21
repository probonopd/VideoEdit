/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppDelegate.h"
#import "VERecentProjectsController.h"
#import "VideoDocument.h"
#import "VEArchiveWriter.h"
#import "VEErrorPanel.h"
#import "VEPreferencesPanel.h"
#import "VEMixerPanel.h"
#import "VESubtitlePanel.h"
#import "NewProjectDialogController.h"
#import "VEProjectTemplate.h"
#import "VERecoveryStore.h"
#import "VEProject.h"
#import "MainWindowController.h"
#import "VEMenuChoices.h"
#import "VECapturePanel.h"
#import "ViewerController.h"
#import "VETimelineView.h"
#import "TimelineController.h"

@implementation AppDelegate

@synthesize mainWindowController;

- (void)buildMenu
{
  NSMenu *mainMenu = [[NSMenu alloc] init];

  NSMenuItem *appItem = [[NSMenuItem alloc] init];
  [appItem setTitle: @"VideoEdit"];
  [mainMenu addItem: appItem];
  [appItem release];

  NSMenu *appMenu = [[NSMenu alloc] initWithTitle: @""];
  [appItem setSubmenu: appMenu];
  [appMenu release];

  [appMenu addItemWithTitle: _(@"About VideoEdit")
                     action: @selector(orderFrontStandardAboutPanel:)
              keyEquivalent: @""];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: _(@"Preferences...")
                     action: @selector(showPreferences:)
              keyEquivalent: @","];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: _(@"Quit VideoEdit")
                     action: @selector(terminate:)
              keyEquivalent: @"q"];

  NSMenuItem *fileItem = [[NSMenuItem alloc] init];
  [fileItem setTitle: _(@"File")];
  [mainMenu addItem: fileItem];
  [fileItem release];

  NSMenu *fileMenu = [[NSMenu alloc] initWithTitle: _(@"File")];
  [fileItem setSubmenu: fileMenu];
  [fileMenu release];

  [fileMenu addItemWithTitle: _(@"New Project")
                      action: @selector(newDocument:)
               keyEquivalent: @"n"];
  [fileMenu addItemWithTitle: _(@"Open...")
                      action: @selector(openDocument:)
               keyEquivalent: @"o"];
  /* Projects that were opened or saved before, so a film can be
   * continued without hunting for its file. */
  NSMenuItem *recentItem =
    (NSMenuItem *)[fileMenu addItemWithTitle: _(@"Open Recent")
                                      action: NULL
                               keyEquivalent: @""];
  NSMenu *recentMenu = [[NSMenu alloc] initWithTitle: _(@"Open Recent")];
  [recentItem setSubmenu: recentMenu];
  [recentMenu release];
  [_openRecentMenu release];
  _openRecentMenu = [recentMenu retain];
  [self updateOpenRecentMenu];
  [[NSNotificationCenter defaultCenter]
    addObserver: self
       selector: @selector(recentProjectsDidChange:)
           name: VERecentProjectsDidChangeNotification
         object: nil];

  [fileMenu addItemWithTitle: _(@"Import Media...")
                      action: @selector(importMedia:)
               keyEquivalent: @"i"];
  [fileMenu addItemWithTitle: _(@"Record...")
                      action: @selector(showRecordPanel:)
               keyEquivalent: @"R"];
  [[fileMenu itemAtIndex: [fileMenu numberOfItems] - 1]
    setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [fileMenu addItem: [NSMenuItem separatorItem]];
  /* Closing the window closes its project, asking to save it first. */
  [fileMenu addItemWithTitle: _(@"Close")
                      action: @selector(performClose:)
               keyEquivalent: @"w"];
  [fileMenu addItemWithTitle: _(@"Save")
                      action: @selector(saveDocument:)
               keyEquivalent: @"s"];
  [fileMenu addItemWithTitle: _(@"Save As...")
                      action: @selector(saveDocumentAs:)
               keyEquivalent: @"S"];
  [[fileMenu itemAtIndex: [fileMenu numberOfItems] - 1]
    setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [fileMenu addItem: [NSMenuItem separatorItem]];
  [fileMenu addItemWithTitle: _(@"Export...")
                      action: @selector(showExportPanel:)
               keyEquivalent: @"e"];
  /* Project and media in one file, for moving a film to another
   * machine without its clips going missing. */
  [fileMenu addItemWithTitle: _(@"Archive Project...")
                      action: @selector(archiveProject:)
               keyEquivalent: @""];
  [fileMenu addItem: [NSMenuItem separatorItem]];
  [fileMenu addItemWithTitle: _(@"Import Subtitles...")
                      action: @selector(importSubtitles:)
               keyEquivalent: @""];
  [fileMenu addItemWithTitle: _(@"Export Subtitles...")
                      action: @selector(exportSubtitles:)
               keyEquivalent: @""];

  NSMenuItem *editItem = [[NSMenuItem alloc] init];
  [editItem setTitle: _(@"Edit")];
  [mainMenu addItem: editItem];
  [editItem release];

  NSMenu *editMenu = [[NSMenu alloc] initWithTitle: _(@"Edit")];
  [editItem setSubmenu: editMenu];
  [editMenu release];

  [editMenu addItemWithTitle: _(@"Undo")
                      action: @selector(undo:)
               keyEquivalent: @"z"];
  [editMenu addItemWithTitle: _(@"Redo")
                      action: @selector(redo:)
               keyEquivalent: @"Z"];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Cut")
                      action: @selector(cut:)
               keyEquivalent: @"x"];
  [editMenu addItemWithTitle: _(@"Copy")
                      action: @selector(copy:)
               keyEquivalent: @"c"];
  [editMenu addItemWithTitle: _(@"Paste")
                      action: @selector(paste:)
               keyEquivalent: @"v"];
  [editMenu addItemWithTitle: _(@"Delete")
                      action: @selector(delete:)
               keyEquivalent: @""];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Duplicate")
                      action: @selector(duplicateSelected:)
               keyEquivalent: @"d"];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Select All")
                      action: @selector(selectAll:)
               keyEquivalent: @"a"];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Deselect All")
                      action: @selector(deselectAll:)
               keyEquivalent: @"A"];
  [[editMenu itemAtIndex: [editMenu numberOfItems] - 1]
    setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Rename Media...")
                      action: @selector(renameMedia:)
               keyEquivalent: @""];
  [editMenu addItemWithTitle: _(@"Replace Media")
                      action: @selector(replaceMedia:)
               keyEquivalent: @"r"];

  NSMenuItem *timelineItem = [[NSMenuItem alloc] init];
  [timelineItem setTitle: _(@"Timeline")];
  [mainMenu addItem: timelineItem];
  [timelineItem release];

  NSMenu *timelineMenu = [[NSMenu alloc] initWithTitle: _(@"Timeline")];
  [timelineItem setSubmenu: timelineMenu];
  [timelineMenu release];

  [timelineMenu addItemWithTitle: _(@"Play/Pause")
                          action: @selector(toggleTimelinePlayback:)
                   keyEquivalent: @"l"];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [timelineMenu addItemWithTitle: _(@"Split at Playhead")
                          action: @selector(splitAtPlayhead:)
                   keyEquivalent: @"b"];
  [timelineMenu addItemWithTitle: _(@"Add Freeze Frame")
                          action: @selector(addFreezeFrame:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Delete Selected")
                          action: @selector(deleteSelected:)
                   keyEquivalent: @"\b"];
  [timelineMenu addItemWithTitle: _(@"Ripple Delete")
                          action: @selector(rippleDeleteSelected:)
                   keyEquivalent: @"\b"];
  [[timelineMenu itemAtIndex: [timelineMenu numberOfItems] - 1] setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  /* The timeline view takes bare [ ] , and . for these; a bare key
   * cannot be a menu equivalent, or it would fire while typing in a
   * text field, so the menu only lists them. */
  [timelineMenu addItemWithTitle: _(@"Trim Start to Playhead")
                          action: @selector(trimStartToPlayhead:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Trim End to Playhead")
                          action: @selector(trimEndToPlayhead:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Nudge Left")
                          action: @selector(nudgeLeft:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Nudge Right")
                          action: @selector(nudgeRight:)
                   keyEquivalent: @""];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [timelineMenu addItemWithTitle: _(@"Add Title")
                          action: @selector(addTitle:)
                   keyEquivalent: @"y"];
  [timelineMenu addItemWithTitle: _(@"Add Transition")
                          action: @selector(addTransition:)
                   keyEquivalent: @"t"];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  /* Markers sit on the ruler; the timeline view also takes a bare M. */
  [timelineMenu addItemWithTitle: _(@"Add Marker")
                          action: @selector(addMarkerAtPlayhead:)
                   keyEquivalent: @"M"];
  [[timelineMenu itemAtIndex: [timelineMenu numberOfItems] - 1]
    setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [timelineMenu addItemWithTitle: _(@"Next Marker")
                          action: @selector(goToNextMarker:)
                   keyEquivalent: @"'"];
  [timelineMenu addItemWithTitle: _(@"Previous Marker")
                          action: @selector(goToPreviousMarker:)
                   keyEquivalent: @";"];

  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [timelineMenu addItemWithTitle: _(@"Go to Start")
                          action: @selector(goToStart:)
                   keyEquivalent: [NSString stringWithFormat: @"%C",
                                     (unichar)NSHomeFunctionKey]];
  [timelineMenu addItemWithTitle: _(@"Go to End")
                          action: @selector(goToEnd:)
                   keyEquivalent: [NSString stringWithFormat: @"%C",
                                     (unichar)NSEndFunctionKey]];
  [timelineMenu addItemWithTitle: _(@"Previous Edit")
                          action: @selector(goToPreviousEdit:)
                   keyEquivalent: [NSString stringWithFormat: @"%C",
                                     (unichar)NSUpArrowFunctionKey]];
  [timelineMenu addItemWithTitle: _(@"Next Edit")
                          action: @selector(goToNextEdit:)
                   keyEquivalent: [NSString stringWithFormat: @"%C",
                                     (unichar)NSDownArrowFunctionKey]];

  [timelineMenu addItem: [NSMenuItem separatorItem]];
  /* Multicam: the number keys in the timeline cut between cameras. */
  [timelineMenu addItemWithTitle: _(@"Synchronize Clips by Audio")
                          action: @selector(synchronizeClipsByAudio:)
                   keyEquivalent: @""];
  for (NSInteger angle = 1; angle <= 4; angle++)
    {
      NSMenuItem *item = (NSMenuItem *)
        [timelineMenu addItemWithTitle:
                        [NSString stringWithFormat: _(@"Cut to Angle %ld"),
                                  (long)angle]
                                action: @selector(cutToAngle:)
                         keyEquivalent: @""];
      [item setTag: angle];
    }
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [timelineMenu addItemWithTitle: _(@"Match Durations")
                          action: @selector(matchDurations:)
                   keyEquivalent: @""];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  NSMenuItem *addTrackItem = [[NSMenuItem alloc] initWithTitle: _(@"Add Track")
                                                        action: NULL
                                                 keyEquivalent: @""];
  [timelineMenu addItem: addTrackItem];
  [addTrackItem release];
  NSMenu *addTrackMenu = [[NSMenu alloc] initWithTitle: _(@"Add Track")];
  [addTrackItem setSubmenu: addTrackMenu];
  [addTrackMenu release];
  /* The tag is the track kind; a video track is an overlay layer, as the
   * storyline stays the one main track. */
  NSArray *trackChoices = @[
    @[ _(@"Video Track"), @(VETrackKindOverlay) ],
    @[ _(@"Audio Track"), @(VETrackKindMusic) ],
    @[ _(@"Title Track"), @(VETrackKindTitles) ]
  ];
  for (NSArray *choice in trackChoices)
    {
      NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: choice[0]
                                                  action: @selector(addTrack:)
                                           keyEquivalent: @""];
      [mi setTag: [choice[1] integerValue]];
      [addTrackMenu addItem: mi];
      [mi release];
    }
  [timelineMenu addItemWithTitle: _(@"Remove Track")
                          action: @selector(removeCurrentTrack:)
                   keyEquivalent: @""];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  /* The bare N other editors use cannot be a menu equivalent: GNUstep
     consults the main menu before the first responder, so it would fire
     while typing in text fields. VETimelineView handles bare N itself. */
  [timelineMenu addItemWithTitle: _(@"Toggle Snapping")
                          action: @selector(toggleSnapping:)
                   keyEquivalent: @"p"];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [timelineMenu addItemWithTitle: _(@"Zoom In")
                          action: @selector(zoomIn:)
                   keyEquivalent: @"+"];
  [timelineMenu addItemWithTitle: _(@"Zoom Out")
                          action: @selector(zoomOut:)
                   keyEquivalent: @"-"];

  NSMenuItem *viewItem = [[NSMenuItem alloc] init];
  [viewItem setTitle: _(@"View")];
  [mainMenu addItem: viewItem];
  [viewItem release];

  NSMenu *viewMenu = [[NSMenu alloc] initWithTitle: _(@"View")];
  [viewItem setSubmenu: viewMenu];
  [viewMenu release];

  [viewMenu addItemWithTitle: _(@"Enter Full Screen")
                      action: @selector(toggleFullScreen:)
               keyEquivalent: @"F"];
  [[viewMenu itemAtIndex: [viewMenu numberOfItems] - 1]
    setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [viewMenu addItemWithTitle: _(@"Show Inspector")
                      action: @selector(toggleInspector:)
               keyEquivalent: @"I"];
  [[viewMenu itemAtIndex: [viewMenu numberOfItems] - 1]
    setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [viewMenu addItem: [NSMenuItem separatorItem]];
  [viewMenu addItemWithTitle: _(@"Zoom to Fit All")
                      action: @selector(zoomToFitAll:)
               keyEquivalent: @"0"];
  [viewMenu addItemWithTitle: _(@"Zoom to Selection")
                      action: @selector(zoomToSelection:)
               keyEquivalent: @""];
  [viewMenu addItem: [NSMenuItem separatorItem]];

  NSMenuItem *snapToGridItem = [[NSMenuItem alloc] init];
  [snapToGridItem setTitle: _(@"Snap to Grid")];
  NSMenu *snapMenu = [[NSMenu alloc] initWithTitle: _(@"Snap to Grid")];
  [snapToGridItem setSubmenu: snapMenu];
  [viewMenu addItem: snapToGridItem];
  [snapToGridItem release];
  [snapMenu release];

  NSArray *gridItems = @[
    @{ @"title": _(@"Off"), @"tag": @0 },
    @{ @"title": _(@"1 second"), @"tag": @100 },
    @{ @"title": _(@"0.5 seconds"), @"tag": @50 },
    @{ @"title": _(@"0.1 seconds"), @"tag": @10 }
  ];
  for (NSDictionary *itemInfo in gridItems)
    {
      NSMenuItem *mi = [[NSMenuItem alloc]
        initWithTitle: itemInfo[@"title"]
               action: @selector(setGridInterval:)
        keyEquivalent: @""];
      [mi setTag: [itemInfo[@"tag"] integerValue]];
      [mi setTarget: nil];
      [snapMenu addItem: mi];
      [mi release];
    }

  NSMenuItem *safeAreasItem = [[NSMenuItem alloc] init];
  [safeAreasItem setTitle: _(@"Safe Areas")];
  NSMenu *safeAreasMenu = [[NSMenu alloc] initWithTitle: _(@"Safe Areas")];
  [safeAreasItem setSubmenu: safeAreasMenu];
  [viewMenu addItem: safeAreasItem];
  [safeAreasItem release];
  [safeAreasMenu release];

  NSArray *safeAreaItems = @[
    @{ @"title": _(@"Off"), @"tag": @0 },
    @{ @"title": _(@"Broadcast"), @"tag": @1 },
    @{ @"title": _(@"Standard"), @"tag": @2 }
  ];
  for (NSDictionary *itemInfo in safeAreaItems)
    {
      NSMenuItem *mi = [[NSMenuItem alloc]
        initWithTitle: itemInfo[@"title"]
               action: @selector(setSafeAreaMode:)
        keyEquivalent: @""];
      [mi setTag: [itemInfo[@"tag"] integerValue]];
      [mi setTarget: nil];
      [safeAreasMenu addItem: mi];
      [mi release];
    }

  NSMenuItem *sortByItem = [[NSMenuItem alloc] init];
  [sortByItem setTitle: _(@"Sort By")];
  NSMenu *sortMenu = [[NSMenu alloc] initWithTitle: _(@"Sort By")];
  [sortByItem setSubmenu: sortMenu];
  [viewMenu addItem: sortByItem];
  [sortByItem release];
  [sortMenu release];

  NSArray *sortItems = @[
    @{ @"title": _(@"Name"), @"tag": @0 },
    @{ @"title": _(@"Date Added"), @"tag": @3 },
    @{ @"title": _(@"Duration"), @"tag": @2 },
    @{ @"title": _(@"Kind"), @"tag": @1 },
    @{ @"title": _(@"Size"), @"tag": @4 }
  ];
  for (NSDictionary *itemInfo in sortItems)
    {
      NSMenuItem *mi = [[NSMenuItem alloc]
        initWithTitle: itemInfo[@"title"]
               action: @selector(sortByTag:)
        keyEquivalent: @""];
      [mi setTag: [itemInfo[@"tag"] integerValue]];
      [mi setTarget: nil];
      [sortMenu addItem: mi];
      [mi release];
    }

  [viewMenu addItem: [NSMenuItem separatorItem]];
  [viewMenu addItemWithTitle: _(@"Find Clip")
                     action: @selector(findClip:)
              keyEquivalent: @"f"];

  NSMenuItem *labelColorsItem = [[NSMenuItem alloc] init];
  [labelColorsItem setTitle: _(@"Label Colors")];
  NSMenu *labelColorsMenu = [[NSMenu alloc] initWithTitle: _(@"Label Colors")];
  [labelColorsItem setSubmenu: labelColorsMenu];
  [viewMenu addItem: labelColorsItem];
  [labelColorsItem release];
  [labelColorsMenu release];

  [VEMenuChoices addLabelColorsToMenu: labelColorsMenu
                               target: self
                            action: @selector(setClipColorLabel:)];

  NSMenuItem *windowItem = [[NSMenuItem alloc] init];
  [windowItem setTitle: _(@"Window")];
  [mainMenu addItem: windowItem];
  [windowItem release];

  NSMenu *windowMenu = [[NSMenu alloc] initWithTitle: _(@"Window")];
  [windowItem setSubmenu: windowMenu];
  /* AppKit appends every open window to this menu. */
  [NSApp setWindowsMenu: windowMenu];
  [windowMenu release];

  [windowMenu addItemWithTitle: _(@"Minimize")
                        action: @selector(performMiniaturize:)
                 keyEquivalent: @"m"];
  [windowMenu addItemWithTitle: _(@"Zoom")
                        action: @selector(performZoom:)
                 keyEquivalent: @""];
  [windowMenu addItem: [NSMenuItem separatorItem]];
  [windowMenu addItemWithTitle: _(@"Subtitles")
                        action: @selector(showSubtitles:)
                 keyEquivalent: @""];
  [windowMenu addItemWithTitle: _(@"Mixer")
                        action: @selector(showMixer:)
                 keyEquivalent: @""];
  [windowMenu addItemWithTitle: _(@"Focus Media Browser")
                        action: @selector(focusMediaBrowser:)
                 keyEquivalent: @"B"];
  [[windowMenu itemAtIndex: [windowMenu numberOfItems] - 1] setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [windowMenu addItemWithTitle: _(@"Focus Timeline")
                        action: @selector(focusTimeline:)
                 keyEquivalent: @"T"];
  [[windowMenu itemAtIndex: [windowMenu numberOfItems] - 1] setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];

  [NSApp setMainMenu: mainMenu];
  [mainMenu release];
}

/* Documents that were open with unsaved changes when VideoEdit last ended
 * unexpectedly are offered back before anything else is opened. */
- (void)checkForRecoveryFiles
{
  VERecoveryStore *store = [VERecoveryStore defaultStore];
  NSArray<VERecoveryRecord *> *records = [store recordsLeftByEndedProcesses];
  if ([records count] == 0)
    {
      [self createNewDocument];
      return;
    }

  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (VERecoveryRecord *record in records)
    [names addObject: record.originalURL != nil
                        ? [[record.originalURL path] lastPathComponent]
                        : @"an untitled project"];

  NSAlert *alert = [[NSAlert alloc] init];
  alert.messageText = _(@"Recover unsaved changes?");
  alert.informativeText = [NSString stringWithFormat:
    _(@"VideoEdit ended unexpectedly while these projects had unsaved "
      @"changes: %@."), [names componentsJoinedByString: @", "]];
  [alert addButtonWithTitle: _(@"Recover")];
  [alert addButtonWithTitle: _(@"Discard")];
  NSInteger result = [alert runModal];
  [alert release];

  if (result != NSAlertFirstButtonReturn)
    {
      for (VERecoveryRecord *record in records)
        [store removeRecordWithIdentifier: record.identifier];
      [self createNewDocument];
      return;
    }

  NSDocumentController *dc = [NSDocumentController sharedDocumentController];
  for (VERecoveryRecord *record in records)
    {
      VideoDocument *doc = [[VideoDocument alloc] init];
      [doc restoreFromRecoveryRecord: record];
      [dc addDocument: doc];
      [doc makeWindowControllers];
      [doc showWindows];
      [doc release];
    }
}

- (void)createNewDocument
{
  VideoDocument *doc = [[VideoDocument alloc] init];
  NSDocumentController *dc = [NSDocumentController sharedDocumentController];
  [dc addDocument: doc];
  [doc makeWindowControllers];
  [doc showWindows];
  [doc release];
}

/* A film's format is chosen before it is started; the project that opens
 * by itself at launch keeps the default one. */
- (void)newDocument:(id)sender
{
  (void)sender;
  NewProjectDialogController *dialog =
    [[NewProjectDialogController alloc] init];
  [dialog runModal];
  VEProjectTemplate *chosen = dialog.selectedTemplate;
  if (chosen != nil)
    [self newDocumentFromTemplate: chosen];
  [dialog release];
}

- (void)newDocumentFromTemplate:(VEProjectTemplate *)projectTemplate
{
  VideoDocument *doc = [[VideoDocument alloc] init];
  if (projectTemplate != nil)
    {
      VEProject *project = [projectTemplate newProject];
      [doc replaceProject: project];
    }
  NSDocumentController *dc = [NSDocumentController sharedDocumentController];
  [dc addDocument: doc];
  [doc makeWindowControllers];
  [doc showWindows];
  [doc release];
}

/* The project and every file it uses, zipped next to each other. It has
 * to have been saved first: an unsaved project has no file to archive. */
- (void)archiveProject:(id)sender
{
  (void)sender;
  VideoDocument *document = [self currentVideoDocument];
  if (document == nil)
    return;
  if (document.fileURL == nil)
    {
      NSAlert *alert = [[NSAlert alloc] init];
      alert.messageText = _(@"Save the project first");
      alert.informativeText =
        _(@"An archive holds the project file and its media, so the "
          @"project has to be saved before it can be archived.");
      [alert runModal];
      [alert release];
      return;
    }

  NSSavePanel *panel = [NSSavePanel savePanel];
  [panel setTitle: _(@"Archive Project")];
  [panel setRequiredFileType: @"zip"];
  NSString *suggested = [[[document.fileURL path] lastPathComponent]
                          stringByDeletingPathExtension];
  if ([panel runModalForDirectory: nil
                             file: [suggested stringByAppendingPathExtension: @"zip"]]
        != NSOKButton)
    return;

  NSURL *archiveURL = [NSURL fileURLWithPath: [panel filename]];
  VEArchiveWriter *writer =
    [VEArchiveWriter writerWithProject: document.project
                            projectURL: document.fileURL
                            archiveURL: archiveURL];
  writer.completionHandler = ^(NSURL *url, NSError *error) {
    if (error != nil)
      {
        [VEErrorPanel presentMessage: _(@"The project could not be archived.")
                         explanation: [error localizedDescription]
                              detail: [error localizedRecoverySuggestion]];
      }
    else
      {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = _(@"The project was archived");
        alert.informativeText = [url path];
        [alert runModal];
        [alert release];
      }
    [writer release];
  };
  if (![writer start])
    [writer release];
}

/* Subtitles are written against the finished film, so they belong to
 * the project in front. */
- (void)importSubtitles:(id)sender
{
  (void)sender;
  VideoDocument *document = [self currentVideoDocument];
  if (document == nil)
    return;

  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle: _(@"Import Subtitles")];
  [panel setPrompt: _(@"Import")];
  [panel setCanChooseFiles: YES];
  [panel setCanChooseDirectories: NO];
  [panel setAllowsMultipleSelection: NO];
  [panel setAllowedFileTypes: @[ @"srt" ]];
  if ([panel runModal] != NSOKButton || [panel URL] == nil)
    return;

  NSError *error = nil;
  if (![document importSubtitlesFromURL: [panel URL] error: &error])
    [VEErrorPanel presentError: error];
}

- (void)exportSubtitles:(id)sender
{
  (void)sender;
  VideoDocument *document = [self currentVideoDocument];
  if (document == nil)
    return;
  if ([document.project.subtitles count] == 0)
    {
      [VEErrorPanel presentMessage: _(@"This project has no subtitles.")
                       explanation: _(@"Import an SRT file first; the "
                                      "subtitles are then written back out "
                                      "from here.")
                            detail: nil];
      return;
    }

  NSSavePanel *panel = [NSSavePanel savePanel];
  [panel setTitle: _(@"Export Subtitles")];
  [panel setRequiredFileType: @"srt"];
  if ([panel runModalForDirectory: nil file: @"subtitles.srt"] != NSOKButton)
    return;

  NSError *error = nil;
  if (![document exportSubtitlesToURL:
          [NSURL fileURLWithPath: [panel filename]] error: &error])
    [VEErrorPanel presentError: error];
}

- (void)showSubtitles:(id)sender
{
  (void)sender;
  [[VESubtitlePanel sharedPanel]
    showForDocument: [self currentVideoDocument]];
}

- (void)showMixer:(id)sender
{
  (void)sender;
  [[VEMixerPanel sharedPanel] showForDocument: [self currentVideoDocument]];
}

- (void)showPreferences:(id)sender
{
  (void)sender;
  [[VEPreferencesPanel sharedPanel] show];
}

- (void)openDocument:(id)sender
{
  (void)sender;
  [[NSDocumentController sharedDocumentController] openDocument: sender];
}

/* Menu actions go to the project whose window is in front, now that
 * several projects can be open at once; nil when none is. */
- (VideoDocument *)currentVideoDocument
{
  /* The document controller only knows the main window's document; with
   * the Mixer, Subtitles or Preferences window main it has none, and Window
   * > Mixer said no project was open. The frontmost project window in the
   * window order is the project in front. */
  NSDocumentController *controller = [NSDocumentController sharedDocumentController];
  NSDocument *doc = [controller currentDocument];
  if ([doc isKindOfClass: [VideoDocument class]])
    return (VideoDocument *)doc;
  for (NSWindow *window in [NSApp orderedWindows])
    {
      doc = [controller documentForWindow: window];
      if ([doc isKindOfClass: [VideoDocument class]])
        return (VideoDocument *)doc;
    }
  return nil;
}

- (void)saveDocument:(id)sender
{
  (void)sender;
  [[self currentVideoDocument] saveDocument: sender];
}

- (void)saveDocumentAs:(id)sender
{
  (void)sender;
  [[self currentVideoDocument] saveDocumentAs: sender];
}

- (void)undo:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController handleUndo: sender];
}

- (void)redo:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController handleRedo: sender];
}

- (void)cut:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController cut: sender];
}

- (void)copy:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController copy: sender];
}

- (void)paste:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController paste: sender];
}

- (void)delete:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController deleteSelected: sender];
}

/* The viewer owns the full screen window; the menu reaches it through
 * the project in front. */
- (void)toggleFullScreen:(id)sender
{
  [[self currentVideoDocument].mainWindowController.viewerController
    toggleFullscreen: sender];
}

- (void)duplicateSelected:(id)sender
{
  [[self currentVideoDocument].mainWindowController duplicateSelected: sender];
}

- (void)deselectAll:(id)sender
{
  [[self currentVideoDocument].mainWindowController deselectAll: sender];
}

- (void)selectAll:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController selectAll: sender];
}

- (void)replaceMedia:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController replaceMedia: sender];
}

- (void)importMedia:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController importMedia: sender];
}

#pragma mark - Timeline menu actions

- (void)addMarkerAtPlayhead:(id)sender
{
  [[self currentVideoDocument].timelineController addMarkerAtPlayhead: sender];
}

- (void)goToNextMarker:(id)sender
{
  [[self currentVideoDocument].timelineController goToNextMarker: sender];
}

- (void)goToPreviousMarker:(id)sender
{
  [[self currentVideoDocument].timelineController goToPreviousMarker: sender];
}

- (void)goToStart:(id)sender
{
  [[self currentVideoDocument].timelineController goToStart: sender];
}

- (void)goToEnd:(id)sender
{
  [[self currentVideoDocument].timelineController goToEnd: sender];
}

- (void)goToNextEdit:(id)sender
{
  [[self currentVideoDocument].timelineController goToNextEdit: sender];
}

- (void)goToPreviousEdit:(id)sender
{
  [[self currentVideoDocument].timelineController goToPreviousEdit: sender];
}

- (void)splitAtPlayhead:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController splitAtPlayhead: sender];
}

- (void)addFreezeFrame:(id)sender
{
  [[self currentVideoDocument].mainWindowController addFreezeFrame: sender];
}

- (void)deleteSelected:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController deleteSelected: sender];
}

- (void)rippleDeleteSelected:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController rippleDeleteSelected: sender];
}

- (void)toggleSnapping:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController toggleSnapping: sender];
}

- (void)zoomIn:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController zoomIn: sender];
}

- (void)zoomOut:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController zoomOut: sender];
}
- (void)sortByTag:(id)sender
{
  [[self currentVideoDocument].mainWindowController sortByTag: sender];
}

- (void)findClip:(id)sender
{
  [[self currentVideoDocument].mainWindowController findClip: sender];
}

- (void)setClipColorLabel:(id)sender
{
  VideoDocument *doc = [self currentVideoDocument];
  if (doc == nil)
    return;

  NSString *hex = [sender representedObject];
  [doc.timelineController setLabelColorHex: hex onSelectedClips: YES];
}

- (void)setGridInterval:(id)sender
{
  [[self currentVideoDocument].mainWindowController setGridInterval: sender];
}

- (void)setSafeAreaMode:(id)sender
{
  [[self currentVideoDocument].mainWindowController setSafeAreaMode: sender];
}

- (void)addTitle:(id)sender
{
  [[self currentVideoDocument].mainWindowController addTitle: sender];
}

- (void)addTransition:(id)sender
{
  [[self currentVideoDocument].mainWindowController addTransition: sender];
}

- (void)toggleTimelinePlayback:(id)sender
{
  [[self currentVideoDocument].mainWindowController toggleTimelinePlayback: sender];
}

- (void)toggleInspector:(id)sender
{
  [[self currentVideoDocument].mainWindowController toggleInspector: sender];
}

- (void)trimStartToPlayhead:(id)sender
{
  [[self currentVideoDocument].mainWindowController trimStartToPlayhead: sender];
}

- (void)trimEndToPlayhead:(id)sender
{
  [[self currentVideoDocument].mainWindowController trimEndToPlayhead: sender];
}

- (void)nudgeLeft:(id)sender
{
  [[self currentVideoDocument].mainWindowController nudgeLeft: sender];
}

- (void)nudgeRight:(id)sender
{
  [[self currentVideoDocument].mainWindowController nudgeRight: sender];
}

- (void)showRecordPanel:(id)sender
{
  (void)sender;
  VideoDocument *document = [self currentVideoDocument];
  if (document == nil)
    {
      NSBeep();
      return;
    }
  [[VECapturePanel sharedPanel] showForDocument: document];
}

- (void)synchronizeClipsByAudio:(id)sender
{
  [[self currentVideoDocument].mainWindowController
    synchronizeClipsByAudio: sender];
}

- (void)cutToAngle:(id)sender
{
  [[self currentVideoDocument].mainWindowController cutToAngle: sender];
}

- (void)renameMedia:(id)sender
{
  [[self currentVideoDocument].mainWindowController renameMedia: sender];
}

- (void)focusMediaBrowser:(id)sender
{
  (void)sender;
  MainWindowController *controller =
    [self currentVideoDocument].mainWindowController;
  [[controller window] makeFirstResponder:
    (NSResponder *)[controller mediaBrowser]];
}

- (void)focusTimeline:(id)sender
{
  (void)sender;
  MainWindowController *controller =
    [self currentVideoDocument].mainWindowController;
  [[controller window] makeFirstResponder:
    (NSResponder *)[controller timelineView]];
}

- (void)showExportPanel:(id)sender
{
  (void)sender;
  [[self currentVideoDocument].mainWindowController showExportPanel: sender];
}

#pragma mark - NSMenuItemValidation

/* While a panel is key, untargeted menu items resolve to this delegate
 * instead of the document's window controller, so the snapping checkmark
 * is looked up there. */
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  if (item.action == @selector(toggleSnapping:)
      || item.action == @selector(toggleInspector:))
    {
      VideoDocument *doc = [self currentVideoDocument];
      if (doc == nil)
        {
          [item setState: NSOffState];
          return NO;
        }
      return [doc.mainWindowController validateMenuItem: item];
    }
  return YES;
}

/* The first document is created after the recovery check below, which may
 * offer a recovered project instead of an empty one. */
- (BOOL)applicationShouldOpenUntitledFile:(NSApplication *)sender
{
  (void)sender;
  return NO;
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification
{
  (void)aNotification;
  [self buildMenu];
  [NSApp activateIgnoringOtherApps: YES];
  /* A project passed on the command line or from the file manager has
   * already been opened by now and needs no empty document beside it. */
  if ([[[NSDocumentController sharedDocumentController] documents] count] == 0)
    [self checkForRecoveryFiles];
}

#pragma mark - Recent projects

- (void)updateOpenRecentMenu
{
  [[VERecentProjectsController sharedController]
    updateOpenRecentMenu: _openRecentMenu
                  target: self
                  action: @selector(openRecentProject:)];
}

- (void)recentProjectsDidChange:(NSNotification *)notification
{
  (void)notification;
  [self updateOpenRecentMenu];
}

- (void)openRecentProject:(id)sender
{
  NSURL *url = [sender representedObject];
  if (url == nil)
    return;
  NSError *error = nil;
  id document = [[NSDocumentController sharedDocumentController]
    openDocumentWithContentsOfURL: url display: YES error: &error];
  /* A project whose file is gone must not stay in the list, or the same
   * dead entry is offered forever. */
  if (document == nil)
    {
      [[VERecentProjectsController sharedController]
        removeRecentProjectURL: url];
      if (error != nil)
        [VEErrorPanel presentError: error];
    }
}

- (void)clearRecentProjects:(id)sender
{
  (void)sender;
  [[VERecentProjectsController sharedController] clearRecentProjects];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_openRecentMenu release];
  [mainWindowController release];
  [super dealloc];
}

@end

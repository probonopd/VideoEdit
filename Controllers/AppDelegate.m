/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppDelegate.h"
#import "VEAgentController.h"
#import "VERecentProjectsController.h"
#import "VideoDocument.h"
#import "AppearanceMetrics.h"
#import "VEArchivePanel.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VEPreferencesPanel.h"
#import "VEMixerPanel.h"
#import "VESubtitlePanel.h"
#import "NewProjectDialogController.h"
#import "VEProjectTemplate.h"
#import "VERecoveryStore.h"
#import "VEProject.h"
#import "MainWindowController+Clips.h"
#import "VEClipMenu.h"
#import "VEHelpPanel.h"
#import "VECapturePanel.h"
#import "VEBuildOptions.h"
#if VE_UPLOAD
#import "VELiveCoordinator.h"
#import "VEUploadCoordinator.h"
#import "VEUploadErrors.h"
#endif
#import "ViewerController.h"
#import "VETimelineView.h"
#import "VEBuildOptions.h"
#if VE_SPEECH
#import "AppDelegate+Speech.h"
#import "VETranscriptTexts.h"
#endif
#import "TimelineController.h"
#import "TimelineController+Range.h"

@implementation AppDelegate

@synthesize mainWindowController;

static NSString *KeyFromCharacter(unichar character)
{
  return [NSString stringWithCharacters: &character length: 1];
}

- (NSMenu *)addMenuWithTitle:(NSString *)title to:(NSMenu *)mainMenu
{
  NSMenuItem *item =
    (NSMenuItem *)[mainMenu addItemWithTitle: title
                                      action: NULL
                               keyEquivalent: @""];
  NSMenu *menu = [[NSMenu alloc] initWithTitle: title];
  [item setSubmenu: menu];
  return [menu autorelease];
}

- (void)addShiftedItemWithTitle:(NSString *)title
                         action:(SEL)action
                            key:(NSString *)key
                             to:(NSMenu *)menu
{
  NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle: title
                                                   action: action
                                            keyEquivalent: key];
  [item setKeyEquivalentModifierMask:
    (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
}

/* A submenu of values for one action: @[ title, tag ] each. */
- (void)addSubmenuWithTitle:(NSString *)title
                     action:(SEL)action
                    choices:(NSArray<NSArray *> *)choices
                         to:(NSMenu *)menu
{
  NSMenu *submenu = [self addMenuWithTitle: title to: menu];
  for (NSArray *choice in choices)
    {
      NSMenuItem *item = (NSMenuItem *)[submenu addItemWithTitle: choice[0]
                                                          action: action
                                                   keyEquivalent: @""];
      [item setTag: [choice[1] integerValue]];
    }
}

/* The property list has one description, in English. */
- (void)showAboutPanel:(id)sender
{
  (void)sender;
  [NSApp orderFrontStandardAboutPanelWithOptions: @{
    @"ApplicationDescription":
      _(@"Cut films from your videos, photos and music") }];
}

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
                     action: @selector(showAboutPanel:)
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

  [fileMenu addItemWithTitle: _(@"New Project...")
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

  [fileMenu addItem: [NSMenuItem separatorItem]];
  [fileMenu addItemWithTitle: _(@"Import Media...")
                      action: @selector(importMedia:)
               keyEquivalent: @"i"];
  [fileMenu addItemWithTitle: _(@"Record...")
                      action: @selector(showRecordPanel:)
               keyEquivalent: @"R"];
  [[fileMenu itemAtIndex: [fileMenu numberOfItems] - 1]
    setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [[fileMenu addItemWithTitle: _(@"Record Voice-Over...")
                       action: @selector(recordVoiceOver:)
                keyEquivalent: @""] setTarget: [VECapturePanel sharedPanel]];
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
#if VE_UPLOAD
  [[fileMenu addItemWithTitle: UL(@"Upload to YouTube...")
                       action: @selector(uploadToYouTube:)
                keyEquivalent: @""] setTarget: self];
#endif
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

  NSMenu *editMenu = [self addMenuWithTitle: _(@"Edit") to: mainMenu];
  [editMenu addItemWithTitle: _(@"Undo")
                      action: @selector(undo:)
               keyEquivalent: @"z"];
  [self addShiftedItemWithTitle: _(@"Redo")
                         action: @selector(redo:)
                            key: @"Z"
                             to: editMenu];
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
               keyEquivalent: @"\b"];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Duplicate")
                      action: @selector(duplicateSelected:)
               keyEquivalent: @"d"];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Select All")
                      action: @selector(selectAll:)
               keyEquivalent: @"a"];
  [self addShiftedItemWithTitle: _(@"Deselect All")
                         action: @selector(deselectAll:)
                            key: @"A"
                             to: editMenu];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: _(@"Find Clip...")
                      action: @selector(findClip:)
               keyEquivalent: @"f"];
  [editMenu addItemWithTitle: _(@"Rename Media...")
                      action: @selector(renameMedia:)
               keyEquivalent: @""];

  /* The bare keys the timeline takes, such as [ and ] for trimming, cannot
   * be menu equivalents: they would fire while typing in a text field.
   * Help > Keyboard Shortcuts lists them. */
  [VEClipMenu addItemsToMenu:
    [self addMenuWithTitle: _(@"Clip") to: mainMenu]];

  NSMenu *timelineMenu = [self addMenuWithTitle: _(@"Timeline") to: mainMenu];
  /* What is selected in the library. */
  [timelineMenu addItemWithTitle: _(@"Insert at Playhead")
                          action: @selector(insertMediaAtPlayhead:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Append to Film")
                          action: @selector(appendMediaToFilm:)
                   keyEquivalent: @""];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [timelineMenu addItemWithTitle: _(@"Add Title")
                          action: @selector(addTitle:)
                   keyEquivalent: @"y"];
  /* Markers sit on the ruler; the timeline view also takes a bare M. */
  [self addShiftedItemWithTitle: _(@"Add Marker")
                         action: @selector(addMarkerAtPlayhead:)
                            key: @"M"
                             to: timelineMenu];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  /* The timeline takes a bare I and O. */
  [timelineMenu addItemWithTitle: _(@"Mark In")
                          action: @selector(markIn:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Mark Out")
                          action: @selector(markOut:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Clear In and Out")
                          action: @selector(clearInAndOut:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Ripple Delete Range")
                          action: @selector(rippleDeleteRange:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Lift Range")
                          action: @selector(liftRange:)
                   keyEquivalent: @""];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [VEClipMenu addAddTrackItemsToMenu:
    [self addMenuWithTitle: _(@"Add Track") to: timelineMenu]];
  [timelineMenu addItemWithTitle: _(@"Remove Track")
                          action: @selector(removeCurrentTrack:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Mute Track")
                          action: @selector(toggleTrackMuted:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Solo Track")
                          action: @selector(toggleTrackSoloed:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Hide Track")
                          action: @selector(toggleTrackHidden:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Mute All")
                          action: @selector(muteAllTracks:)
                   keyEquivalent: @""];
  [timelineMenu addItemWithTitle: _(@"Solo All")
                          action: @selector(soloAllTracks:)
                   keyEquivalent: @""];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  /* Multicam: the number keys in the timeline cut between cameras. */
  [timelineMenu addItemWithTitle: _(@"Synchronize Clips by Audio")
                          action: @selector(synchronizeClipsByAudio:)
                   keyEquivalent: @""];
  NSMutableArray *angles = [NSMutableArray array];
  for (NSInteger angle = 1; angle <= 4; angle++)
    [angles addObject: @[ [NSString stringWithFormat: _(@"Angle %ld"),
                                    (long)angle], @(angle) ]];
  [self addSubmenuWithTitle: _(@"Cut to Angle")
                     action: @selector(cutToAngle:)
                    choices: angles
                         to: timelineMenu];
#if VE_SPEECH
  NSMenu *speechMenu = [self addMenuWithTitle: TL(@"Speech")
                                           to: timelineMenu];
  [AppDelegate addSpeechItemsToMenu: speechMenu];
  [speechMenu addItem: [NSMenuItem separatorItem]];
  [AppDelegate addWordItemsToMenu: speechMenu];
#endif
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  /* The bare N other editors use cannot be a menu equivalent: GNUstep
     consults the main menu before the first responder, so it would fire
     while typing in text fields. VETimelineView handles bare N itself. */
  [timelineMenu addItemWithTitle: _(@"Snapping")
                          action: @selector(toggleSnapping:)
                   keyEquivalent: @"p"];
  /* The tag is the distance in hundredths of a second. */
  [self addSubmenuWithTitle: _(@"Snap to Grid")
                     action: @selector(setGridInterval:)
                    choices: @[ @[ _(@"Off"), @0 ],
                                @[ _(@"1 second"), @100 ],
                                @[ _(@"0.5 seconds"), @50 ],
                                @[ _(@"0.1 seconds"), @10 ] ]
                         to: timelineMenu];
  [timelineMenu addItem: [NSMenuItem separatorItem]];
  [timelineMenu addItemWithTitle: _(@"Zoom In")
                          action: @selector(zoomIn:)
                   keyEquivalent: @"+"];
  [timelineMenu addItemWithTitle: _(@"Zoom Out")
                          action: @selector(zoomOut:)
                   keyEquivalent: @"-"];
  [timelineMenu addItemWithTitle: _(@"Zoom to Fit All")
                          action: @selector(zoomToFitAll:)
                   keyEquivalent: @"0"];
  [timelineMenu addItemWithTitle: _(@"Zoom to Selection")
                          action: @selector(zoomToSelection:)
                   keyEquivalent: @""];

  NSMenu *playbackMenu = [self addMenuWithTitle: _(@"Playback") to: mainMenu];
  [playbackMenu addItemWithTitle: _(@"Play/Pause")
                          action: @selector(toggleTimelinePlayback:)
                   keyEquivalent: @"l"];
  [playbackMenu addItem: [NSMenuItem separatorItem]];
  [playbackMenu addItemWithTitle: _(@"Go to Start")
                          action: @selector(goToStart:)
                   keyEquivalent: KeyFromCharacter(NSHomeFunctionKey)];
  [playbackMenu addItemWithTitle: _(@"Go to End")
                          action: @selector(goToEnd:)
                   keyEquivalent: KeyFromCharacter(NSEndFunctionKey)];
  [playbackMenu addItem: [NSMenuItem separatorItem]];
  [playbackMenu addItemWithTitle: _(@"Previous Edit")
                          action: @selector(goToPreviousEdit:)
                   keyEquivalent: KeyFromCharacter(NSUpArrowFunctionKey)];
  [playbackMenu addItemWithTitle: _(@"Next Edit")
                          action: @selector(goToNextEdit:)
                   keyEquivalent: KeyFromCharacter(NSDownArrowFunctionKey)];
  [playbackMenu addItemWithTitle: _(@"Previous Frame")
                          action: @selector(goToPreviousFrame:)
                   keyEquivalent: KeyFromCharacter(NSLeftArrowFunctionKey)];
  [playbackMenu addItemWithTitle: _(@"Next Frame")
                          action: @selector(goToNextFrame:)
                   keyEquivalent: KeyFromCharacter(NSRightArrowFunctionKey)];
  [playbackMenu addItem: [NSMenuItem separatorItem]];
  [playbackMenu addItemWithTitle: _(@"Previous Marker")
                          action: @selector(goToPreviousMarker:)
                   keyEquivalent: @";"];
  [playbackMenu addItemWithTitle: _(@"Next Marker")
                          action: @selector(goToNextMarker:)
                   keyEquivalent: @"'"];

  NSMenu *viewMenu = [self addMenuWithTitle: _(@"View") to: mainMenu];
  [self addShiftedItemWithTitle: _(@"Enter Full Screen")
                         action: @selector(toggleFullScreen:)
                            key: @"F"
                             to: viewMenu];
  [self addShiftedItemWithTitle: _(@"Inspector")
                         action: @selector(toggleInspector:)
                            key: @"I"
                             to: viewMenu];
#if VE_SPEECH
  [self addShiftedItemWithTitle: TL(@"Transcript")
                         action: @selector(showTranscript:)
                            key: @"E"
                             to: viewMenu];
#endif
  [viewMenu addItem: [NSMenuItem separatorItem]];
  [self addSubmenuWithTitle: _(@"Safe Areas")
                     action: @selector(setSafeAreaMode:)
                    choices: @[ @[ _(@"Off"), @(VESafeAreaModeOff) ],
                                @[ _(@"Broadcast"), @(VESafeAreaModeBroadcast) ],
                                @[ _(@"Standard"), @(VESafeAreaModeStandard) ] ]
                         to: viewMenu];
  [self addSubmenuWithTitle: _(@"Sort Media By")
                     action: @selector(sortByTag:)
                    choices: @[ @[ _(@"Name"), @0 ],
                                @[ _(@"Date Added"), @3 ],
                                @[ _(@"Duration"), @2 ],
                                @[ _(@"Kind"), @1 ],
                                @[ _(@"Size"), @4 ] ]
                         to: viewMenu];

  NSMenu *windowMenu = [self addMenuWithTitle: _(@"Window") to: mainMenu];
  /* AppKit appends every open window to this menu. */
  [NSApp setWindowsMenu: windowMenu];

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
  [windowMenu addItemWithTitle: _(@"Go to Media Library")
                        action: @selector(focusMediaBrowser:)
                 keyEquivalent: @"B"];
  [[windowMenu itemAtIndex: [windowMenu numberOfItems] - 1] setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];
  [windowMenu addItemWithTitle: _(@"Go to Timeline")
                        action: @selector(focusTimeline:)
                 keyEquivalent: @"T"];
  [[windowMenu itemAtIndex: [windowMenu numberOfItems] - 1] setKeyEquivalentModifierMask:
      (NSEventModifierFlagCommand | NSEventModifierFlagShift)];

  NSMenu *helpMenu = [self addMenuWithTitle: _(@"Help") to: mainMenu];
  [helpMenu addItemWithTitle: _(@"How Do I...")
                      action: @selector(showHelpGuide:)
               keyEquivalent: @"?"];
  [helpMenu addItemWithTitle: _(@"Keyboard Shortcuts")
                      action: @selector(showKeyboardShortcuts:)
               keyEquivalent: @""];
  [helpMenu addItemWithTitle: _(@"Glossary")
                      action: @selector(showGlossary:)
               keyEquivalent: @""];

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
                        : _(@"an untitled project")];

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
      [alert setAlertStyle: NSInformationalAlertStyle];
      [alert runModal];
      [alert release];
      return;
    }

  NSSavePanel *panel = [NSSavePanel savePanel];
  [panel setTitle: _(@"Archive Project")];
  [panel setPrompt: _(@"Archive")];
  [panel setAccessoryView: [VEDialogLayout
    noteWithString: _(@"The archive holds the project and a copy of every "
                      @"file it uses.")
             width: METRICS_ALERT_MIN_WIDTH
                    - 2 * METRICS_CONTENT_SIDE_MARGIN]];
  [panel setRequiredFileType: @"zip"];
  NSString *suggested = [[[document.fileURL path] lastPathComponent]
                          stringByDeletingPathExtension];
  if ([panel runModalForDirectory: nil
                             file: [suggested stringByAppendingPathExtension: @"zip"]]
        != NSOKButton)
    return;

  [VEArchivePanel archiveProject: document.project
                      projectURL: document.fileURL
                      archiveURL: [NSURL fileURLWithPath: [panel filename]]];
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
  [panel setPrompt: _(@"Export")];
  [panel setRequiredFileType: @"srt"];
  if ([panel runModalForDirectory: nil file: @"subtitles.srt"] != NSOKButton)
    return;

  NSError *error = nil;
  if (![document exportSubtitlesToURL:
          [NSURL fileURLWithPath: [panel filename]] error: &error])
    [VEErrorPanel presentError: error];
}

#if VE_UPLOAD
/* The film in front, exported for the web and sent to the user's channel;
 * see Upload/DESIGN.md. Nothing is sent before Upload is clicked in the
 * window that this opens. */
- (void)uploadToYouTube:(id)sender
{
  (void)sender;
  VideoDocument *document = [self currentVideoDocument];
  if (document == nil)
    return;
  [[VEUploadCoordinator sharedCoordinator]
    showForProject: document.project
              name: [[document displayName] stringByDeletingPathExtension]
          playhead: [document.timelineController playheadTime]
              file: nil];
}
#endif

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

#pragma mark - Actions of the project in front

/* Untargeted menu items find the project's window controller through the
 * responder chain only while its window is the main one; with the Mixer or
 * another panel in front they end up here and are passed on. */
#define TO_WINDOW(action) \
- (void)action(id)sender \
{ \
  [[self currentVideoDocument].mainWindowController action sender]; \
}
#define TO_TIMELINE(action) \
- (void)action(id)sender \
{ \
  [[self currentVideoDocument].timelineController action sender]; \
}

- (void)undo:(id)sender
{
  [[self currentVideoDocument].mainWindowController handleUndo: sender];
}

- (void)redo:(id)sender
{
  [[self currentVideoDocument].mainWindowController handleRedo: sender];
}

- (void)delete:(id)sender
{
  [[self currentVideoDocument].mainWindowController deleteSelected: sender];
}

/* The viewer owns the full screen window; the menu reaches it through
 * the project in front. */
- (void)toggleFullScreen:(id)sender
{
  [[self currentVideoDocument].mainWindowController.viewerController
    toggleFullscreen: sender];
}

/* File and Edit */
TO_WINDOW(importMedia:)
TO_WINDOW(showExportPanel:)
TO_WINDOW(cut:)
TO_WINDOW(copy:)
TO_WINDOW(paste:)
TO_WINDOW(duplicateSelected:)
TO_WINDOW(selectAll:)
TO_WINDOW(deselectAll:)
TO_WINDOW(findClip:)
TO_WINDOW(renameMedia:)

/* Clip */
TO_WINDOW(splitAtPlayhead:)
TO_WINDOW(trimStartToPlayhead:)
TO_WINDOW(trimEndToPlayhead:)
TO_WINDOW(nudgeLeft:)
TO_WINDOW(nudgeRight:)
TO_WINDOW(setClipSpeed:)
TO_WINDOW(showSpeedDialog:)
TO_WINDOW(goToPreviousKeyframe:)
TO_WINDOW(goToNextKeyframe:)
TO_WINDOW(removeKeyframe:)
TO_WINDOW(toggleClipReversed:)
TO_WINDOW(toggleClipKeepsPitch:)
TO_WINDOW(addFreezeFrame:)
TO_WINDOW(addKeystrokeCaptions:)
TO_WINDOW(zoomToArea:)
TO_WINDOW(hideArea:)
TO_WINDOW(matchColor:)
TO_WINDOW(setWhiteBalance:)
TO_WINDOW(hideAreaFromPlayhead:)
TO_WINDOW(zoomToClicks:)
TO_WINDOW(removeZoom:)
TO_WINDOW(shortenWaiting:)
TO_WINDOW(toggleClipMuted:)
TO_WINDOW(setClipVolume:)
TO_WINDOW(toggleClipFadeIn:)
TO_WINDOW(toggleClipFadeOut:)
TO_WINDOW(toggleClipVoiceEnhanced:)
TO_WINDOW(toggleClipNormalized:)
TO_WINDOW(resetClipVolume:)
TO_WINDOW(rotateClip:)
TO_WINDOW(flipClip:)
TO_WINDOW(setClipFillsFrame:)
TO_WINDOW(resetClipRotation:)
TO_WINDOW(toggleClipEffect:)
TO_WINDOW(applyClipLook:)
TO_WINDOW(removeClipEffects:)
TO_WINDOW(addTransition:)
TO_WINDOW(chooseClipTransition:)
TO_WINDOW(toggleClipPictureFadeIn:)
TO_WINDOW(toggleClipPictureFadeOut:)
TO_WINDOW(removeClipTransitions:)
TO_WINDOW(editClipTitle:)
TO_WINDOW(replaceMedia:)
TO_WINDOW(locateMissingMedia:)
TO_WINDOW(showDurationDialog:)
TO_WINDOW(matchDurations:)
TO_WINDOW(endClipsWithFilm:)
TO_WINDOW(setClipColorLabel:)
TO_WINDOW(deleteSelected:)
TO_WINDOW(rippleDeleteSelected:)
TO_WINDOW(showClipInInspector:)

/* Timeline and View */
TO_WINDOW(insertMediaAtPlayhead:)
TO_WINDOW(appendMediaToFilm:)
TO_WINDOW(addTitle:)
TO_WINDOW(addTrack:)
TO_WINDOW(removeCurrentTrack:)
TO_WINDOW(toggleTrackMuted:)
TO_WINDOW(toggleTrackSoloed:)
TO_WINDOW(toggleTrackHidden:)
TO_WINDOW(muteAllTracks:)
TO_WINDOW(soloAllTracks:)
TO_WINDOW(synchronizeClipsByAudio:)
TO_WINDOW(cutToAngle:)
TO_WINDOW(toggleSnapping:)
TO_WINDOW(setGridInterval:)
TO_WINDOW(zoomIn:)
TO_WINDOW(zoomOut:)
TO_WINDOW(zoomToFitAll:)
TO_WINDOW(zoomToSelection:)
TO_WINDOW(toggleInspector:)
TO_WINDOW(setSafeAreaMode:)
TO_WINDOW(sortByTag:)
TO_TIMELINE(addMarkerAtPlayhead:)
TO_TIMELINE(markIn:)
TO_TIMELINE(markOut:)
TO_TIMELINE(clearInAndOut:)
TO_TIMELINE(rippleDeleteRange:)
TO_TIMELINE(liftRange:)

/* Playback */
TO_WINDOW(toggleTimelinePlayback:)
TO_TIMELINE(goToStart:)
TO_TIMELINE(goToEnd:)
TO_TIMELINE(goToPreviousEdit:)
TO_TIMELINE(goToNextEdit:)
TO_TIMELINE(goToPreviousFrame:)
TO_TIMELINE(goToNextFrame:)
TO_TIMELINE(goToPreviousMarker:)
TO_TIMELINE(goToNextMarker:)

- (void)showRecordPanel:(id)sender
{
  (void)sender;
  [[VECapturePanel sharedPanel] showForDocument: [self currentVideoDocument]];
}

#pragma mark - Help

- (void)showHelpGuide:(id)sender
{
  (void)sender;
  [[VEHelpPanel sharedPanel] showGuide];
}

- (void)showKeyboardShortcuts:(id)sender
{
  (void)sender;
  [[VEHelpPanel sharedPanel] showKeyboardShortcuts];
}

- (void)showGlossary:(id)sender
{
  (void)sender;
  [[VEHelpPanel sharedPanel] showGlossary];
}

#pragma mark - Focus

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

#pragma mark - NSMenuItemValidation

/* What works without a project; everything else is about the one in
 * front. */
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  SEL action = [item action];
  for (NSString *name in @[ @"newDocument:", @"openDocument:",
                            @"openRecentProject:", @"clearRecentProjects:",
                            @"showPreferences:", @"showHelpGuide:",
                            @"showKeyboardShortcuts:" ])
    if (sel_isEqual(action, NSSelectorFromString(name)))
      return YES;

  VideoDocument *document = [self currentVideoDocument];
  if (document == nil)
    {
      [item setState: NSOffState];
      [item setToolTip: _(@"Open a project first.")];
      return NO;
    }
  if (sel_isEqual(action, @selector(saveDocument:))
      || sel_isEqual(action, @selector(saveDocumentAs:)))
    return [document validateMenuItem: item];
#if VE_UPLOAD
  if (sel_isEqual(action, @selector(uploadToYouTube:)))
    return YES;
#endif
  return [document.mainWindowController validateMenuItem: item];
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
  [[VEAgentController sharedController] startIfAllowed];
  /* When the first project is on the screen. */
  [[VECapturePanel sharedPanel]
    performSelector: @selector(offerUnfinishedRecordings)
         withObject: nil afterDelay: 1.0];
#if VE_UPLOAD
  [[VEUploadCoordinator sharedCoordinator]
    performSelector: @selector(offerUnfinishedUpload)
         withObject: nil afterDelay: 1.5];
  /* Not behind a question that the start may ask first. */
  [[VELiveCoordinator sharedCoordinator] clearLeftovers];
  [[VELiveCoordinator sharedCoordinator]
    performSelector: @selector(endBroadcastLeftBehind)
         withObject: nil afterDelay: 2.0];
#endif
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

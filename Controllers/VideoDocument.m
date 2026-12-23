/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VideoDocument.h"

#import <AppKit/AppKit.h>
#import "VEProject.h"
#import "VESubtitleFile.h"
#import "VESubtitlePanel.h"
#import "VEPreferences.h"
#import "VEAssetCommands.h"
#import "VEClipStateCommand.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEEffect.h"
#import "VEMediaEngine.h"
#import "VEMLTEngine.h"
#import "MainWindowController.h"
#import "InspectorController.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VETimelineView.h"
#import "ViewerController.h"
#import "VERelinkDialog.h"
#import "VEErrorPanel.h"
#import "VERecoveryStore.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VEVoicePreparation.h"
#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VEFilmSpeech.h"
#import "VETranscriptController.h"
#endif

/* Long enough to write once for a burst of edits such as a slider drag,
 * short enough that little is lost in a crash. */

@interface VideoDocument ()
@end

@implementation VideoDocument

@synthesize commandStack = _commandStack;
@synthesize engine = _engine;
@synthesize inspectorController = _inspectorController;
@synthesize mainWindowController = _mainWindowController;
@synthesize mediaLibraryController = _mediaLibraryController;
@synthesize timelineController = _timelineController;
@synthesize viewerController = _viewerController;
@synthesize recoveryStore = _recoveryStore;
@synthesize identifier = _identifier;
@synthesize revision = _revision;
@synthesize proposedName = _proposedName;
#if VE_SPEECH
@synthesize speech = _speech;
#endif

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _revision = 1;
      _identifier = [[@"film-" stringByAppendingString:
        [[[[NSUUID UUID] UUIDString] lowercaseString]
          substringToIndex: 8]] retain];
      _project = [[VEProject alloc] init];
      _commandStack = [[VECommandStack alloc] init];
      _engine = (VEMediaEngine *)[[VEMLTEngine alloc] init];
      _isDirty = NO;
      _recoveryStore = [[VERecoveryStore defaultStore] retain];
      _recoveryIdentifier =
        [[[NSProcessInfo processInfo] globallyUniqueString] copy];
      /* Every edit, undo and redo goes through the command stack. */
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(commandStackDidChange:)
               name: VECommandStackDidChangeNotification
             object: _commandStack];
      _voicePreparation =
        [[VEVoicePreparation alloc] initWithDocument: self];
#if VE_SPEECH
      _speech = [[VEFilmSpeech alloc] initWithDocument: self];
#endif
    }
  return self;
}

- (void)commandStackDidChange:(NSNotification *)notification
{
  (void)notification;
  _revision++;
  [self setDirty: YES];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_voicePreparation stop];
  [_voicePreparation release];
#if VE_SPEECH
  [_speech stop];
  [_mainWindowController.transcriptController stop];
  [_speech release];
#endif
  /* An update that is still due keeps its controller alive beyond the
   * document; it must neither run nor find a freed document. */
  [NSObject cancelPreviousPerformRequestsWithTarget: _timelineController];
  [NSObject cancelPreviousPerformRequestsWithTarget: _inspectorController];
  _timelineController.document = nil;
  [_timelineController setTimelineView: nil];
  [_mainWindowController setTimelineController: nil];
  _mediaLibraryController.document = nil;
  [_inspectorController setDocument: nil];
  [_recoveryStore release];
  [_recoveryIdentifier release];
  [_identifier release];
  [_proposedName release];
  [_project release];
  [_commandStack release];
  [_engine release];
  [_mainWindowController release];
  [_inspectorController release];
  [_mediaLibraryController release];
  [_timelineController release];
  [_viewerController release];
  [super dealloc];
}

#pragma mark - NSDocument

- (NSString *)windowNibName
{
  return nil;
}

- (void)makeWindowControllers
{
  _mainWindowController = [[MainWindowController alloc] init];
  [self addWindowController: _mainWindowController];

  _inspectorController = [[InspectorController alloc] init];
  _inspectorController.document = self;

  _mediaLibraryController = [[MediaLibraryController alloc] init];
  _mediaLibraryController.document = self;

  _timelineController = [[TimelineController alloc] init];
  _timelineController.document = self;

  /* Released in -dealloc like the other controllers, so it is owned here
   * too, not only by the window controller that created it. */
  _viewerController = [_mainWindowController.viewerController retain];
  [_viewerController setEngine: (id<VEMediaEngine>)_engine];
  [_viewerController setDelegate: _timelineController];

  [_mainWindowController setInspectorController: _inspectorController];
  [_mainWindowController setMediaLibraryController: _mediaLibraryController];
  [_mainWindowController setTimelineController: _timelineController];

  [_mainWindowController showWindow: nil];
  /* A project read from a file or recovered reaches the engine only now
   * that the timeline controller exists. */
  [_timelineController syncEngineWithTimeline];
  [_viewerController showTimelineAtTime: 0.0];
  /* A project carries its media but not the pictures made from it. */
  [_mediaLibraryController prepareMissingAssetPreviews];

  if (_needsRelinkPrompt)
    {
      _needsRelinkPrompt = NO;
      /* Deferred so the window is really on screen behind the panel. */
      [self performSelector: @selector(showRelinkDialog)
                 withObject: nil
                 afterDelay: 0.0];
    }
}

- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)error
{
  VEProject *loaded = [VEProject projectWithURL: url error: error];
  if (loaded == nil)
    return NO;
  [self replaceProject: loaded];
  [loaded release];
  /* Asking here would stop a project that is not even on screen yet;
   * the question waits until its window is up. */
  _needsRelinkPrompt = [[self missingFiles] count] > 0;
  return YES;
}

- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)error
{
  BOOL ok = [_project writeToURL: url error: error];
  if (ok)
    [self setDirty: NO];
  return ok;
}

/* The toolkit moves the saved project out of the way before it writes the
 * new one, and leaves it there when that fails. The project replaces its
 * own file safely, so it must not: Save As does not touch the old file. */
- (BOOL)writeSafelyToURL:(NSURL *)url
                  ofType:(NSString *)typeName
        forSaveOperation:(NSSaveOperationType)operation
                   error:(NSError **)error
{
  return [super writeSafelyToURL: url
                          ofType: typeName
                forSaveOperation: operation == NSSaveOperation
                                    ? NSSaveAsOperation : operation
                           error: error];
}

- (BOOL)presentError:(NSError *)error
{
  [VEErrorPanel presentError: error];
  return NO;
}

/* The menu still works while the save panel is up, and Save would open
 * another panel on top of it. */
- (void)runModalSavePanelForSaveOperation:(NSSaveOperationType)operation
                                 delegate:(id)delegate
                          didSaveSelector:(SEL)didSaveSelector
                              contextInfo:(void *)contextInfo
{
  if (_savePanelIsUp)
    {
      if (delegate != nil && didSaveSelector != NULL)
        {
          void (*reply)(id, SEL, id, BOOL, void *) =
            (void (*)(id, SEL, id, BOOL, void *))
              [delegate methodForSelector: didSaveSelector];
          reply(delegate, didSaveSelector, self, NO, contextInfo);
        }
      return;
    }
  /* Saving on the way to closing may let go of the document. */
  [[self retain] autorelease];
  _savePanelIsUp = YES;
  [super runModalSavePanelForSaveOperation: operation
                                  delegate: delegate
                           didSaveSelector: didSaveSelector
                               contextInfo: contextInfo];
  _savePanelIsUp = NO;
}

- (NSArray<NSString *> *)writableTypesForSaveOperation:(NSSaveOperationType)operation
{
  return @[ VEProjectFileType ];
}

- (NSString *)fileNameExtensionForType:(NSString *)typeName
                          saveOperation:(NSSaveOperationType)saveOperation
{
  if ([typeName isEqualToString: VEProjectFileType])
    return @"veproject";
  return [super fileNameExtensionForType: typeName saveOperation: saveOperation];
}

#pragma mark - Dirty state

- (void)setDirty:(BOOL)dirty
{
  if (dirty)
    [self scheduleRecoveryWrite];
  if (_isDirty == dirty)
    return;
  _isDirty = dirty;
  /* NSDocument enables Save, marks the window and asks before closing
   * according to its change count. */
  [self updateChangeCount: dirty ? NSChangeDone : NSChangeCleared];
  if (!dirty)
    [self discardRecoveryRecord];
}

#pragma mark - Recovery

- (void)scheduleRecoveryWrite
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(writeRecoveryRecord)
                                             object: nil];
  [self performSelector: @selector(writeRecoveryRecord)
             withObject: nil
             afterDelay: [[VEPreferences sharedPreferences]
                            recoveryDelay]];
}

- (void)writeRecoveryRecord
{
  NSError *error = nil;
  if ([_recoveryStore saveProject: _project
                       identifier: _recoveryIdentifier
                      originalURL: [self fileURL]
                            error: &error])
    {
      _recoveryWriteFailed = NO;
      return;
    }
  /* Every edit tries again; the user hears of it once. */
  if (_recoveryWriteFailed)
    return;
  _recoveryWriteFailed = YES;
  [VEErrorPanel presentMessage:
                  _(@"There is no safety copy of your latest changes.")
                   explanation: [NSString stringWithFormat:
                     _(@"%@ If VideoEdit ended unexpectedly now, what you "
                       @"changed since you last saved would be lost. Save "
                       @"the project."),
                     [error localizedRecoverySuggestion]]
                        detail: [[[error userInfo]
                                   objectForKey: NSUnderlyingErrorKey]
                                   localizedDescription]];
}

- (void)discardRecoveryRecord
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(writeRecoveryRecord)
                                             object: nil];
  [_recoveryStore removeRecordWithIdentifier: _recoveryIdentifier];
}

- (void)restoreFromRecoveryRecord:(VERecoveryRecord *)record
{
  [self replaceProject: record.project];
  /* Saving goes back to the file the work came from, if it had one. */
  if (record.originalURL != nil)
    {
      [self setFileURL: record.originalURL];
      [self setFileType: VEProjectFileType];
    }
  /* Keep updating the same record, so that it is gone once the work is
   * saved or discarded. */
  [_recoveryIdentifier release];
  _recoveryIdentifier = [record.identifier copy];
  [self setDirty: YES];
}

#pragma mark - Name

- (NSString *)displayName
{
  if ([self fileURL] == nil && _proposedName != nil)
    return _proposedName;
  return [super displayName];
}

#pragma mark - Project management

- (void)replaceProject:(VEProject *)newProject
{
  if (newProject == nil)
    return;
  _revision++;
  VEProject *old = _project;
  _project = [newProject retain];
  [old release];

  /* The timeline view holds an unretained (assign) reference to the
   * project. After swapping the document's project, propagate the new
   * pointer so the view does not dereference freed memory. */
  VETimelineView *tlView = [_timelineController timelineView];
  if (tlView != nil)
    tlView.project = _project;
  [_voicePreparation update];
#if VE_SPEECH
  [_speech update];
#endif
}

- (BOOL)importSubtitlesFromURL:(NSURL *)url error:(NSError **)error
{
  NSArray *subtitles = [VESubtitleFile subtitlesFromURL: url error: error];
  if (subtitles == nil)
    return NO;
  if ([subtitles count] == 0)
    {
      /* An empty result means the file is not an SRT, not that the film
       * has no subtitles; the ones in the project stay. */
      if (error != NULL)
        *error = [NSError errorWithDomain: VEProjectErrorDomain
                                     code: VEProjectErrorBadFormat
                                 userInfo:
          @{ NSLocalizedDescriptionKey:
               _(@"No subtitles could be read from this file."),
             NSLocalizedRecoverySuggestionErrorKey:
               _(@"VideoEdit reads SRT files, where each entry has a "
                 @"number, a line with its times and its text.") }];
      return NO;
    }

  VESetSubtitlesCommand *cmd =
    [[VESetSubtitlesCommand alloc] initWithProject: _project
                                         subtitles: subtitles
                                              name: _(@"Import Subtitles")];
  [_commandStack executeCommand: cmd];
  [cmd release];
  [_timelineController syncEngineWithTimeline];
  [_viewerController showTimelineAtTime: [_viewerController position]];
  return YES;
}

- (BOOL)exportSubtitlesToURL:(NSURL *)url error:(NSError **)error
{
  return [VESubtitleFile writeSubtitles: _project.subtitles
                                  toURL: url
                                  error: error];
}

- (NSArray<VEMediaAsset *> *)missingFiles
{
  NSMutableArray<VEMediaAsset *> *missing =
    [NSMutableArray arrayWithArray: [_project missingAssets]];
  for (NSString *path in [_project missingEffectFiles])
    {
      VEMediaAsset *file = [[VEMediaAsset new] autorelease];
      file.name = [path lastPathComponent];
      file.fileURL = [NSURL fileURLWithPath: path];
      [missing addObject: file];
    }
  return missing;
}

/* A command for each clip that uses the LUT. */
- (NSArray<VECommand *> *)commandsToRelinkEffectFile:(NSString *)path
                                                  to:(NSString *)place
{
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  for (VEClip *clip in [_project.timeline allClips])
    if ([[clip.effects valueForKey: @"filePath"] containsObject: path])
      [parts addObject: [[[VEClipStateCommand alloc]
        initWithTimeline: _project.timeline
                  clipID: clip.uniqueID
                    name: _(@"Choose LUT")
                mutation: ^(VEClip *changed) {
                  for (VEEffect *effect in changed.effects)
                    if ([effect.filePath isEqualToString: path])
                      effect.filePath = place;
                }] autorelease]];
  return parts;
}

- (void)showRelinkDialog
{
  NSArray *missing = [self missingFiles];
  if ([missing count] == 0)
    return;
  [VERelinkDialog presentWithAssets: missing delegate: self];
}

#pragma mark - VERelinkDialogDelegate

/* Everything that was found together is one step to undo. */
- (void)relinkDialog:(VERelinkDialog *)dialog
        didFindFiles:(NSDictionary<NSString *, NSURL *> *)places
{
  NSMutableArray<VECommand *> *parts = [NSMutableArray array];
  NSMutableDictionary<NSString *, NSURL *> *media =
    [NSMutableDictionary dictionary];
  for (VEMediaAsset *file in dialog.missingAssets)
    {
      NSURL *place = places[file.uniqueID];
      if (place == nil)
        continue;
      if ([_project assetWithID: file.uniqueID] != nil)
        media[file.uniqueID] = place;
      else
        [parts addObjectsFromArray:
          [self commandsToRelinkEffectFile: [file.fileURL path]
                                        to: [place path]]];
    }
  if ([media count] > 0)
    [parts addObject: [[[VERelinkAssetsCommand alloc]
      initWithProject: _project places: media] autorelease]];
  VEGroupCommand *cmd =
    [[[VEGroupCommand alloc] initWithName: _(@"Locate Missing Media")
                                 commands: parts] autorelease];
  if ([parts count] == 0 || ![_commandStack executeCommand: cmd])
    return;
  /* For the list in the dialog; the project has no asset for a LUT. */
  for (VEMediaAsset *file in dialog.missingAssets)
    if (places[file.uniqueID] != nil
        && [_project assetWithID: file.uniqueID] == nil)
      file.fileURL = places[file.uniqueID];
  /* The dialog is still up. */
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(showRelinkedMedia)
                                             object: nil];
  [self performSelector: @selector(showRelinkedMedia)
             withObject: nil
             afterDelay: 0.0
                inModes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
}

/* The film was made without the files that were gone; both it and the
 * library have to learn about the new place. */
- (void)showRelinkedMedia
{
  [_voicePreparation update];
#if VE_SPEECH
  [_speech update];
#endif
  [_timelineController syncEngineWithTimeline];
  [_viewerController showTimelineAtTime: [_viewerController position]];
  [_mediaLibraryController refreshBrowserAssets];
  [_mediaLibraryController prepareMissingAssetPreviews];
}

- (void)relinkDialogDidIgnoreAsset:(VERelinkDialog *)dialog asset:(VEMediaAsset *)asset
{
  (void)dialog;
  (void)asset;
}

- (void)relinkDialogDidFinish:(VERelinkDialog *)dialog
{
  (void)dialog;
}

/* Closing is an orderly end: the user saved or chose to discard the work,
 * so nothing is left to recover. */
- (void)close
{
  [self discardRecoveryRecord];
  [_voicePreparation stop];
#if VE_SPEECH
  [_speech stop];
  [_mainWindowController.transcriptController stop];
#endif
  [[VESubtitlePanel sharedPanel] forgetDocument: self];
  [super close];
}

#pragma mark - ViewerControllerDelegate

- (void)viewerDidChangeRange:(id)viewer
{
  if (_timelineController && [_timelineController respondsToSelector: @selector(viewerDidChangeRange:)])
    [_timelineController viewerDidChangeRange: viewer];
}

- (void)viewerWillStartPlayback:(id)viewer
{
  (void)viewer;
  VEProxyMode mode = _project.settings.proxyMode;
  if (mode == VEProxyModeAsk)
    {
      NSAlert *alert = [[NSAlert alloc] init];
      [alert setMessageText: _(@"Use Proxy for Playback?")];
      [alert setInformativeText: _(@"Using proxy media (lower resolution) makes playback smoother. Use original media for best quality.")];
      [alert addButtonWithTitle: _(@"Use Proxy")];
      [alert addButtonWithTitle: _(@"Use Original")];
      [alert setAlertStyle: NSInformationalAlertStyle];
      NSInteger result = [alert runModal];
      [alert release];
      if ([_engine respondsToSelector: @selector(setUseProxies:)])
        [(id)_engine setUseProxies: (result == NSAlertFirstButtonReturn) ? YES : NO];
    }
  else
    {
      BOOL useProxy = (mode == VEProxyModeAutomatic);
      if ([_engine respondsToSelector: @selector(setUseProxies:)])
        [(id)_engine setUseProxies: useProxy];
    }
}

- (void)updateEngineProxySetting
{
  VEProxyMode mode = _project.settings.proxyMode;
  BOOL useProxy = (mode == VEProxyModeAutomatic);
  if ([_engine respondsToSelector: @selector(setUseProxies:)])
    [(id)_engine setUseProxies: useProxy];
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VideoDocument.h"

#import <AppKit/AppKit.h>
#import "VEProject.h"
#import "VECommandStack.h"
#import "VEMediaEngine.h"
#import "VEMLTEngine.h"
#import "MainWindowController.h"
#import "InspectorController.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VETimelineView.h"
#import "ViewerController.h"
#import "VERelinkDialog.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"

NSString * const VEAutosaveDidWriteRecoveryNotification =
  @"VEAutosaveDidWriteRecoveryNotification";

static NSString *recoveryExtension = @".veproject.recovery";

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

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _project = [[VEProject alloc] init];
      _commandStack = [[VECommandStack alloc] init];
      _engine = (VEMediaEngine *)[[VEMLTEngine alloc] init];
      _isDirty = NO;
      /* Every edit, undo and redo goes through the command stack. */
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(commandStackDidChange:)
               name: VECommandStackDidChangeNotification
             object: _commandStack];
    }
  return self;
}

- (void)commandStackDidChange:(NSNotification *)notification
{
  (void)notification;
  [self setDirty: YES];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_autosaveTimer invalidate];
  [_autosaveTimer release];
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

  _viewerController = _mainWindowController.viewerController;
  [_viewerController setEngine: (id<VEMediaEngine>)_engine];
  [_viewerController setDelegate: _timelineController];

  [_mainWindowController setInspectorController: _inspectorController];
  [_mainWindowController setMediaLibraryController: _mediaLibraryController];
  [_mainWindowController setTimelineController: _timelineController];

  [_mainWindowController showWindow: nil];
  [self checkForCrashRecovery];
  /* A project read from a file or recovered above reaches the engine only
   * now that the timeline controller exists. */
  [_timelineController syncEngineWithTimeline];
  [_viewerController showTimelineAtTime: 0.0];
}

- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)error
{
  VEProject *loaded = [VEProject projectWithURL: url error: error];
  if (loaded == nil)
    return NO;
  [self replaceProject: loaded];
  if ([loaded hasMissingAssets])
    [self showRelinkDialogForProject: loaded];
  return YES;
}

- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)error
{
  BOOL ok = [_project writeToURL: url error: error];
  if (ok)
    {
      [self setDirty: NO];
      [self deleteRecoveryFile];
    }
  return ok;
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
  if (_isDirty == dirty)
    return;
  _isDirty = dirty;
  /* NSDocument enables Save, marks the window and asks before closing
   * according to its change count. */
  [self updateChangeCount: dirty ? NSChangeDone : NSChangeCleared];
  if (_isDirty)
    [self startAutosaveTimer];
  else
    [self stopAutosaveTimer];
}

- (void)startAutosaveTimer
{
  if (_autosaveTimer != nil)
    return;
  _autosaveTimer = [[NSTimer scheduledTimerWithTimeInterval: 60.0
                                                     target: self
                                                   selector: @selector(autosaveTimerFired:)
                                                   userInfo: nil
                                                    repeats: YES] retain];
}

- (void)stopAutosaveTimer
{
  [_autosaveTimer invalidate];
  [_autosaveTimer release];
  _autosaveTimer = nil;
}

- (void)autosaveTimerFired:(NSTimer *)timer
{
  (void)timer;
  if (_isDirty)
    [self writeRecoveryFile];
}

#pragma mark - Crash recovery

- (void)checkForCrashRecovery
{
  NSArray<NSURL *> *recoveries = [self existingRecoveryFiles];
  if ([recoveries count] == 0)
    return;

  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText: @"Recover Previous Session?"];
  [alert setInformativeText:
    @"VideoEdit found unsaved work from a previous session. "
    @"Would you like to recover it?"];
  [alert addButtonWithTitle: @"Recover"];
  [alert addButtonWithTitle: @"Discard"];
  [alert setAlertStyle: NSWarningAlertStyle];

  NSInteger result = [alert runModal];
  [alert release];

  if (result == NSAlertFirstButtonReturn)
    {
      NSURL *latest = recoveries.lastObject;
      NSError *error = nil;
      VEProject *recovered = [VEProject projectWithURL: latest error: &error];
      if (recovered != nil)
        {
          [self replaceProject: recovered];
          [self setDirty: YES];
        }
    }
  else
    {
      for (NSURL *url in recoveries)
        [[NSFileManager defaultManager] removeItemAtURL: url error: nil];
    }
}

- (NSArray<NSURL *> *)existingRecoveryFiles
{
  NSURL *dir = [self appSupportDirectory];
  if (dir == nil)
    return @[];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *contents = [fm contentsOfDirectoryAtURL: dir
                       includingPropertiesForKeys: @[ NSURLContentModificationDateKey ]
                                          options: 0
                                            error: nil];
  if (contents == nil)
    return @[];

  NSMutableArray *recoveryFiles = [NSMutableArray array];
  for (NSURL *url in contents)
    {
      if ([[url lastPathComponent] hasPrefix: @"~"]
          && [[url pathExtension] isEqualToString: @"veproject"])
        [recoveryFiles addObject: url];
    }
  [recoveryFiles sortUsingComparator: ^NSComparisonResult(NSURL *a, NSURL *b)
    {
      NSDate *da = nil, *db = nil;
      [a getResourceValue: &da forKey: NSURLContentModificationDateKey error: nil];
      [b getResourceValue: &db forKey: NSURLContentModificationDateKey error: nil];
      if (da == nil || db == nil)
        return NSOrderedSame;
      return [da compare: db];
    }];
  return recoveryFiles;
}

+ (NSArray<NSURL *> *)allRecoveryFiles
{
  NSArray *paths = NSSearchPathForDirectoriesInDomains(
    NSApplicationSupportDirectory, NSUserDomainMask, YES);
  if ([paths count] == 0)
    return @[];
  NSString *appSupport = [paths[0] stringByAppendingPathComponent: @"VideoEdit"];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *contents = [fm contentsOfDirectoryAtPath: appSupport error: nil];
  NSMutableArray *recoveryFiles = [NSMutableArray array];
  for (NSString *entry in contents)
    {
      if ([entry hasPrefix: @"~"] && [entry hasSuffix: @".veproject"])
        [recoveryFiles addObject:
          [NSURL fileURLWithPath: [appSupport stringByAppendingPathComponent: entry]]];
    }
  return recoveryFiles;
}

#pragma mark - Project management

- (void)replaceProject:(VEProject *)newProject
{
  if (newProject == nil)
    return;
  VEProject *old = _project;
  _project = [newProject retain];
  [old release];

  /* The timeline view holds an unretained (assign) reference to the
   * project. After swapping the document's project, propagate the new
   * pointer so the view does not dereference freed memory. */
  VETimelineView *tlView = [_timelineController timelineView];
  if (tlView != nil)
    tlView.project = _project;
}

- (void)showRelinkDialogForProject:(VEProject *)project
{
  NSArray *missing = [project missingAssets];
  if ([missing count] == 0)
    return;
  [VERelinkDialog presentWithAssets: missing delegate: self];
}

#pragma mark - VERelinkDialogDelegate

- (void)relinkDialog:(VERelinkDialog *)dialog didRelinkAsset:(VEMediaAsset *)asset toURL:(NSURL *)url
{
  (void)dialog;
  [_project relinkAsset: asset withURL: url];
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

- (void)close
{
  [self stopAutosaveTimer];
  if (_isDirty == NO)
    [self deleteRecoveryFile];
  [super close];
}

#pragma mark - Recovery file

- (NSURL *)appSupportDirectory
{
  NSArray *paths = NSSearchPathForDirectoriesInDomains(
    NSApplicationSupportDirectory, NSUserDomainMask, YES);
  if ([paths count] == 0)
    return nil;
  NSString *appSupport = [paths[0] stringByAppendingPathComponent: @"VideoEdit"];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSError *err = nil;
  if ([fm fileExistsAtPath: appSupport] == NO)
    {
      if ([fm createDirectoryAtPath: appSupport
          withIntermediateDirectories: YES
                           attributes: nil
                                error: &err] == NO)
        return nil;
    }
  return [NSURL fileURLWithPath: appSupport];
}

- (NSString *)recoveryFilenameForURL:(NSURL *)url
{
  NSString *name = [[url URLByDeletingPathExtension] lastPathComponent];
  if (name == nil)
    name = @"Untitled";
  return [NSString stringWithFormat: @"~%@%@", name, recoveryExtension];
}

- (NSURL *)recoveryFileURL
{
  NSURL *dir = [self appSupportDirectory];
  if (dir == nil)
    return nil;
  NSString *name = [self recoveryFilenameForURL: self.fileURL];
  return [NSURL fileURLWithPath: [dir.path stringByAppendingPathComponent: name]];
}

- (void)writeRecoveryFile
{
  NSURL *recoveryURL = [self recoveryFileURL];
  if (recoveryURL == nil)
    return;
  NSError *err = nil;
  if ([_project writeToURL: recoveryURL error: &err] == NO)
    return;
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEAutosaveDidWriteRecoveryNotification
    object: self
    userInfo: @{ @"URL": recoveryURL }];
}

- (void)deleteRecoveryFile
{
  NSURL *recoveryURL = [self recoveryFileURL];
  if (recoveryURL == nil)
    return;
  [[NSFileManager defaultManager] removeItemAtURL: recoveryURL error: nil];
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
      [alert setMessageText: @"Use Proxy for Playback?"];
      [alert setInformativeText: @"Using proxy media (lower resolution) makes playback smoother. Use original media for best quality."];
      [alert addButtonWithTitle: @"Use Proxy"];
      [alert addButtonWithTitle: @"Use Original"];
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

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MediaLibraryController.h"

#import "VideoDocument.h"
#import "VEMediaBrowserView.h"
#import "VEImportQueue.h"
#import "VEErrorPanel.h"
#import "VETextPrompt.h"
#import "TimelineController.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEAssetCommands.h"
#import "VEAddRecordingCommand.h"

@interface MediaLibraryController () <VEMediaBrowserViewDelegate>
@end

/* More files than this out of a folder are not imported unasked. */
static const NSUInteger kManyFiles = 20;

@implementation MediaLibraryController

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _importQueue = [[VEImportQueue alloc] init];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_browserView setActivityStopTarget: nil action: NULL];
  /* The queue may outlive its controller and must not call it then. */
  _importQueue.startHandler = nil;
  [_importQueue release];
  [_shownNames release];
  [_shownIDs release];
  [_browserView release];
  [super dealloc];
}

- (VideoDocument *)document
{
  return _document;
}

- (void)setDocument:(VideoDocument *)document
{
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center removeObserver: self];
  _document = document;
  if (_document == nil)
    {
      /* Nobody is left to receive the files. */
      [_importQueue stopImporting];
      return;
    }
  [center addObserver: self
             selector: @selector(projectDidChange:)
                 name: VECommandStackDidChangeNotification
               object: _document.commandStack];
}

/* Every edit, undo and redo can bring media into the film or take it out,
 * and some change the library itself. */
- (void)projectDidChange:(NSNotification *)notification
{
  (void)notification;
  if (![[_document.project.assets valueForKey: @"name"]
          isEqual: _shownNames]
      || ![[_document.project.assets valueForKey: @"uniqueID"]
             isEqual: _shownIDs])
    [self refreshBrowserAssets];
  else
    [self showUsedMedia];
}

- (void)showUsedMedia
{
  NSMutableSet<NSString *> *used = [NSMutableSet set];
  for (VEClip *clip in [_document.project.timeline allClips])
    if (clip.assetID != nil)
      [used addObject: clip.assetID];
  [_browserView setUsedAssetIDs: used];
}

- (void)setBrowserView:(VEMediaBrowserView *)view
{
  if (_browserView == view)
    return;
  [_browserView release];
  _browserView = [view retain];
  [_browserView setActivityStopTarget: self
                               action: @selector(stopImporting:)];
  [_browserView setAssets: _document.project.assets];
  [self showUsedMedia];
}

- (VEMediaBrowserView *)browserView
{
  return _browserView;
}

- (void)refreshBrowserAssets
{
  NSArray<VEMediaAsset *> *assets = _document.project.assets;
  [_shownNames release];
  _shownNames = [[assets valueForKey: @"name"] copy];
  [_shownIDs release];
  _shownIDs = [[assets valueForKey: @"uniqueID"] copy];
  [_browserView setAssets: assets];
  [self showUsedMedia];
}

- (void)prepareMissingAssetPreviews
{
  if (_document.project == nil)
    return;
  MediaLibraryController *controller = self;
  [_importQueue prepareAssets: _document.project.assets
                   completion: ^(NSArray<VEMediaAsset *> *prepared) {
                     (void)prepared;
                     [controller refreshBrowserAssets];
                     [controller->_document.timelineController
                       refreshAfterModelChange: controller];
                   }];
}

#pragma mark - Import

- (void)importFiles:(NSArray<NSURL *> *)urls
{
  if ([urls count] == 0 || _document == nil)
    return;

  /* A folder stands for the media inside it (SPEC 7). */
  NSArray<NSURL *> *files = [VEImportQueue mediaFilesInURLs: urls];
  if ([files count] == 0)
    {
      [VEErrorPanel presentMessage: _(@"There is nothing to import.")
                       explanation:
        [NSString stringWithFormat:
          _(@"No film, photo or sound was found in %@."),
          [[[urls firstObject] path] lastPathComponent]]
                            detail: nil];
      return;
    }

  NSMutableArray<NSURL *> *unknown = [NSMutableArray array];
  NSMutableArray<VEMediaAsset *> *known = [NSMutableArray array];
  for (NSURL *file in files)
    {
      VEMediaAsset *asset = [self assetForFile: [file path]];
      if (asset != nil)
        [known addObject: asset];
      else
        [unknown addObject: file];
    }
  if ([known count] > 0)
    [_browserView selectAssets: known];
  if ([unknown count] == 0)
    return;

  /* The files of one folder in such number may be the wrong folder. Asked
   * only when the file dialog or the drag this comes from is over. */
  NSString *folder = [[urls firstObject] path];
  if ([urls count] < [files count] && [unknown count] > kManyFiles)
    [self performSelector: @selector(importManyFiles:)
               withObject: @[ unknown, [folder lastPathComponent] ]
               afterDelay: 0.0];
  else
    [self startImport: unknown];
}

- (void)importManyFiles:(NSArray *)filesAndFolder
{
  NSArray<NSURL *> *files = filesAndFolder[0];
  if (_document != nil
      && [self confirmImportOfCount: [files count] from: filesAndFolder[1]])
    [self startImport: files];
}

- (BOOL)confirmImportOfCount:(NSUInteger)count from:(NSString *)folder
{
  NSAlert *alert = [[[NSAlert alloc] init] autorelease];
  [alert setAlertStyle: NSInformationalAlertStyle];
  alert.messageText = [NSString stringWithFormat:
    _(@"Import %lu files from \"%@\"?"), (unsigned long)count, folder];
  alert.informativeText =
    _(@"Every film, photo and sound in the folder and in the folders inside "
      @"it goes into the library. The files themselves stay where they are.");
  [alert addButtonWithTitle: _(@"Import")];
  [alert addButtonWithTitle: _(@"Cancel")];
  return [alert runModal] == NSAlertFirstButtonReturn;
}

- (void)startImport:(NSArray<NSURL *> *)unknown
{
  [self prepareToShowProgress];
  [_importQueue importFiles: unknown
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                          NSDictionary<NSURL *, NSError *> *errors)
    {
      [self handleImportCompletion: assets errors: errors];
    }];
}

- (void)importVoiceOver:(NSURL *)url atTime:(double)time
{
  if (_document == nil)
    return;
  [self prepareToShowProgress];
  [_importQueue importFiles: @[ url ]
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                          NSDictionary<NSURL *, NSError *> *errors)
    {
      if ([assets count] == 0 || _document == nil)
        {
          [self handleImportCompletion: assets errors: errors];
          return;
        }
      VEAddRecordingCommand *cmd =
        [[VEAddRecordingCommand alloc] initWithProject: _document.project
                                                 asset: [assets firstObject]
                                                atTime: time];
      [_document.commandStack executeCommand: cmd];
      [cmd release];
      [self handleImportCompletion: @[] errors: errors];
      [_document.timelineController refreshAfterModelChange: self];
    }];
}

- (VEMediaAsset *)assetForFile:(NSString *)path
{
  path = [path stringByStandardizingPath];
  for (VEMediaAsset *asset in _document.project.assets)
    if ([[[asset.fileURL path] stringByStandardizingPath]
          isEqualToString: path])
      return asset;
  return nil;
}

- (void)importData:(NSData *)data withExtension:(NSString *)extension
{
  if (_document == nil)
    return;
  [self prepareToShowProgress];
  [_importQueue importData: data withExtension: extension
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                          NSDictionary<NSURL *, NSError *> *errors)
    {
      [self handleImportCompletion: assets errors: errors];
    }];
}

- (void)prepareToShowProgress
{
  /* Not retained: the queue belongs to this controller, which clears the
   * handler when it goes. */
  __block MediaLibraryController *controller = self;
  _importQueue.startHandler = ^(NSURL *url, NSInteger number, NSInteger total)
    {
      NSString *name = [[url path] lastPathComponent];
      [controller->_browserView showActivity: total == 1
        ? [NSString stringWithFormat: _(@"Importing %@"), name]
        : [NSString stringWithFormat: _(@"Importing %ld of %ld: %@"),
                    (long)number, (long)total, name]
                                    fraction: (number - 0.5) / total];
    };
}

- (void)stopImporting:(id)sender
{
  (void)sender;
  [_importQueue stopImporting];
}

- (void)handleImportCompletion:(NSArray<VEMediaAsset *> *)assets
                        errors:(NSDictionary<NSURL *, NSError *> *)errors
{
  /* The project may have been closed in the meantime. */
  if (_document == nil)
    return;
  if (![_importQueue isImporting])
    [_browserView showActivity: nil fraction: 0.0];

  [self addImportedAssets: assets];
  if ([errors count] > 0)
    [self tellAboutFailures: errors imported: [assets count]];
}

/* Files that could not be read are said out loud by name, not only
 * logged, and so is that the others are there. */
- (void)tellAboutFailures:(NSDictionary<NSURL *, NSError *> *)errors
                 imported:(NSUInteger)imported
{
  static const NSUInteger named = 5;
  NSMutableArray<NSString *> *lines = [NSMutableArray array];
  NSMutableArray<NSString *> *details = [NSMutableArray array];
  NSArray<NSURL *> *urls = [[errors allKeys] sortedArrayUsingComparator:
    ^NSComparisonResult(NSURL *a, NSURL *b)
    {
      return [[a path] localizedStandardCompare: [b path]];
    }];
  for (NSURL *url in urls)
    {
      NSString *reason = [errors[url] localizedDescription];
      if ([lines count] < named)
        [lines addObject: [urls count] == 1 ? reason
          : [NSString stringWithFormat: @"%@: %@",
                      [[url path] lastPathComponent], reason]];
      [details addObject: [NSString stringWithFormat: @"%@: %@",
                                    [url path], reason]];
    }
  if ([urls count] > named)
    [lines addObject: [NSString stringWithFormat: _(@"And %lu more."),
                                (unsigned long)([urls count] - named)]];
  if (imported > 0)
    [lines addObject: _(@"Everything else was imported.")];

  NSString *message = [urls count] == 1
    ? [NSString stringWithFormat: _(@"%@ could not be imported."),
                [[[urls firstObject] path] lastPathComponent]]
    : [NSString stringWithFormat: _(@"%lu files could not be imported."),
                (unsigned long)[urls count]];
  [VEErrorPanel presentMessage: message
                   explanation: [lines componentsJoinedByString: @"\n"]
                        detail: [details componentsJoinedByString: @"\n"]];
}

/* Through the command stack like every other change to the project, so
 * an import can be taken back and the project knows it has something to
 * save. */
- (void)addImportedAssets:(NSArray<VEMediaAsset *> *)assets
{
  if ([assets count] == 0 || _document == nil)
    return;
  VEAddAssetsCommand *cmd =
    [[VEAddAssetsCommand alloc] initWithProject: _document.project
                                         assets: assets];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshBrowserAssets];
}

#pragma mark - Removal

- (void)removeSelectedAssets
{
  [self removeAssets: [_browserView selectedAssets]];
}

/* The clips that would go with this media, so the user can be asked
 * before it is taken out from under them (SPEC 6). */
- (NSArray<VEClip *> *)clipsUsingAssets:(NSArray<VEMediaAsset *> *)assets
{
  NSMutableArray<NSString *> *assetIDs = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    if (asset.uniqueID != nil)
      [assetIDs addObject: asset.uniqueID];

  NSMutableArray<VEClip *> *used = [NSMutableArray array];
  for (VEClip *clip in [_document.project.timeline allClips])
    if (clip.assetID != nil && [assetIDs containsObject: clip.assetID])
      [used addObject: clip];
  return used;
}

/* Through the command stack: taking media out of a project takes the
 * clips that used it with it, which must be undoable. */
- (void)removeAssets:(NSArray<VEMediaAsset *> *)assets
{
  if ([assets count] == 0 || _document == nil)
    return;

  /* Media that is on the timeline is never taken away silently. */
  NSUInteger inUse = [[self clipsUsingAssets: assets] count];
  if (inUse > 0)
    {
      NSAlert *alert = [[NSAlert alloc] init];
      alert.messageText = [assets count] == 1
        ? [NSString stringWithFormat: _(@"Remove %@ although it is in use?"),
                    [[assets firstObject] name]]
        : _(@"Remove media that is in use?");
      alert.informativeText = inUse == 1
        ? _(@"A clip in this project uses this media and will be removed "
            @"with it. This can be undone.")
        : [NSString stringWithFormat:
            _(@"%lu clips in this project use this media and will be "
              @"removed with it. This can be undone."),
            (unsigned long)inUse];
      [alert addButtonWithTitle: _(@"Remove")];
      [alert addButtonWithTitle: _(@"Cancel")];
      NSInteger answer = [alert runModal];
      [alert release];
      if (answer != NSAlertFirstButtonReturn)
        return;
    }

  NSMutableArray<NSString *> *assetIDs =
    [NSMutableArray arrayWithCapacity: [assets count]];
  for (VEMediaAsset *asset in assets)
    [assetIDs addObject: asset.uniqueID];

  VERemoveAssetsCommand *cmd =
    [[VERemoveAssetsCommand alloc] initWithProject: _document.project
                                          assetIDs: assetIDs];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.timelineController refreshAfterModelChange: self];

  [self refreshBrowserAssets];
}

#pragma mark - Rename

/* Asks for the new name; there is no place in the browser to type it. */
- (void)promptToRenameAsset:(VEMediaAsset *)asset
{
  NSString *name = [VETextPrompt runWithTitle: _(@"Rename Media")
                                        label: _(@"Name:")
                                         text: asset.name];
  if (name != nil)
    [self renameAsset: asset to: name];
}

- (void)renameAsset:(VEMediaAsset *)asset to:(NSString *)newName
{
  if (asset == nil || [newName length] == 0 || _document == nil)
    return;
  VERenameAssetCommand *cmd =
    [[VERenameAssetCommand alloc] initWithProject: _document.project
                                          assetID: asset.uniqueID
                                          newName: newName];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [self refreshBrowserAssets];
}

#pragma mark - VEMediaBrowserViewDelegate

- (void)mediaBrowserDidChangeSelection:(id)browser
{
  (void)browser;
}

- (void)mediaBrowserDidRequestAddToTimeline:(id)browser
{
  (void)browser;
  [self addAssetsToTimeline: [_browserView selectedAssets]];
}

/* Sound plays under the film on the music track at the playhead, every
 * other kind of media follows on the storyline. */
- (void)addAssetsToTimeline:(NSArray<VEMediaAsset *> *)assets
{
  if ([assets count] == 0 || _document == nil)
    return;

  NSMutableArray<VEClip *> *storyline = [NSMutableArray array];
  NSMutableArray<VEClip *> *sound = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    {
      VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
      clip.sourceIn = 0.0;
      clip.sourceOut = asset.durationSeconds > 0.0
        ? asset.durationSeconds
        : _document.project.settings.defaultImageDuration;
      [(asset.mediaType == VEMediaTypeAudio ? sound : storyline)
        addObject: clip];
      [clip release];
    }

  if ([storyline count] > 0)
    {
      VEAddClipsCommand *cmd =
        [[VEAddClipsCommand alloc]
            initWithTimeline: _document.project.timeline
                       clips: storyline];
      [_document.commandStack executeCommand: cmd];
      [cmd release];
    }
  if ([sound count] > 0)
    {
      VEAddClipsCommand *cmd =
        [[VEAddClipsCommand alloc]
            initWithTimeline: _document.project.timeline
                       clips: sound
                     onTrack: VETrackKindMusic
                      atTime: [_document.timelineController playheadTime]];
      [_document.commandStack executeCommand: cmd];
      [cmd release];
    }
  [_document.timelineController refreshAfterModelChange: self];
}

- (void)mediaBrowserDidRequestMissingMedia:(id)browser
{
  (void)browser;
  [_document showRelinkDialog];
}

- (void)mediaBrowser:(id)browser didDropFiles:(NSArray<NSURL *> *)fileURLs
{
  (void)browser;
  [self importFiles: fileURLs];
}

- (void)mediaBrowser:(id)browser requestRenameOfAsset:(VEMediaAsset *)asset
{
  (void)browser;
  [self promptToRenameAsset: asset];
}

- (void)mediaBrowser:(id)browser requestRemovalOfAssets:(NSArray<VEMediaAsset *> *)assets
{
  (void)browser;
  [self removeAssets: assets];
}

- (void)mediaBrowser:(id)browser requestReorderOfAsset:(VEMediaAsset *)asset fromIndex:(NSInteger)fromIndex toIndex:(NSInteger)toIndex
{
  (void)browser;
  if (asset == nil)
    return;

  if (toIndex > fromIndex)
    toIndex -= 1;

  if (toIndex < 0)
    toIndex = 0;

  [_document.project reorderAsset: asset toIndex: toIndex];
  [self refreshBrowserAssets];
}

@end

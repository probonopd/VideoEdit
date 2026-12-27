/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MediaLibraryController.h"
#import "NSString+VEOrder.h"

#import "VEVoiceCache.h"
#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VEFilmSpeech.h"
#endif
#import "VEProxyPreparation.h"
#import "VideoDocument.h"
#import "VEMediaBrowserView.h"
#import "VEImportQueue.h"
#import "VEErrorPanel.h"
#import "VETextPrompt.h"
#import "TimelineController+Adding.h"
#import "VETimelineView.h"
#import "ViewerController.h"
#import "VEProject.h"
#import "VEMediaAsset.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEEditingCommands.h"
#import "VEAssetCommands.h"
#import "VEAddSoundCommand.h"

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
  [_shownPlaces release];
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
      [_importQueue stopReadingSound];
      return;
    }
  [center addObserver: self
             selector: @selector(soundWasRead:)
                 name: VEImportQueueDidReadSoundNotification
               object: _importQueue];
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
  else if (![[self places] isEqual: _shownPlaces])
    {
      /* Missing media was located, or that was undone. */
      [self refreshBrowserAssets];
      [self prepareMissingAssetPreviews];
    }
  else
    [self showUsedMedia];
}

/* The sound of an imported file is read after the file is in the library;
 * its waveform appears where the file is shown. */
- (void)soundWasRead:(NSNotification *)notification
{
  (void)notification;
  [_browserView setNeedsDisplay: YES];
  [[_document.timelineController timelineView] setNeedsDisplay: YES];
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
                               action: @selector(stopActivity:)];
  [_browserView setAssets: _document.project.assets];
  [self showUsedMedia];
}

- (VEMediaBrowserView *)browserView
{
  return _browserView;
}

/* Where the files are; NSNull for one without a file. */
- (NSArray *)places
{
  return [_document.project.assets valueForKey: @"fileURL"];
}

- (void)refreshBrowserAssets
{
  NSArray<VEMediaAsset *> *assets = _document.project.assets;
  [_shownNames release];
  _shownNames = [[assets valueForKey: @"name"] copy];
  [_shownIDs release];
  _shownIDs = [[assets valueForKey: @"uniqueID"] copy];
  [_shownPlaces release];
  _shownPlaces = [[self places] copy];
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
  [self importFiles: urls thenPlace: nil];
}

- (void)importFiles:(NSArray<NSURL *> *)urls
          thenPlace:(void (^)(NSArray<VEMediaAsset *> *assets))place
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
    {
      if (place != nil)
        place(known);
      return;
    }
  void (^done)(NSArray<VEMediaAsset *> *) = nil;
  if (place != nil)
    done = [[^(NSArray<VEMediaAsset *> *imported)
      {
        [self place: place assets: [known arrayByAddingObjectsFromArray:
                                      imported]
            ofFiles: files];
      } copy] autorelease];

  /* The files of one folder in such number may be the wrong folder. Asked
   * only when the file dialog or the drag this comes from is over. */
  NSString *folder = [[urls firstObject] path];
  if ([urls count] < [files count] && [unknown count] > kManyFiles)
    [self performSelector: @selector(importManyFiles:)
               withObject: [NSArray arrayWithObjects: unknown,
                              [folder lastPathComponent], done, nil]
               afterDelay: 0.0];
  else
    [self startImport: unknown thenPlace: done];
}

- (void)place:(void (^)(NSArray<VEMediaAsset *> *))place
       assets:(NSArray<VEMediaAsset *> *)assets
      ofFiles:(NSArray<NSURL *> *)files
{
  NSMutableArray<VEMediaAsset *> *ordered = [NSMutableArray array];
  for (NSURL *file in files)
    for (VEMediaAsset *asset in assets)
      if ([[[asset.fileURL path] stringByStandardizingPath]
            isEqualToString: [[file path] stringByStandardizingPath]]
          && ![ordered containsObject: asset])
        [ordered addObject: asset];
  if ([ordered count] > 0)
    place(ordered);
}

- (void)importManyFiles:(NSArray *)filesAndFolder
{
  NSArray<NSURL *> *files = filesAndFolder[0];
  if (_document != nil
      && [self confirmImportOfCount: [files count] from: filesAndFolder[1]])
    [self startImport: files
            thenPlace: [filesAndFolder count] > 2 ? filesAndFolder[2] : nil];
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
          thenPlace:(void (^)(NSArray<VEMediaAsset *> *))place
{
  [self prepareToShowProgress];
  [_importQueue importFiles: unknown
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                          NSDictionary<NSURL *, NSError *> *errors)
    {
      if (place == nil || _document == nil)
        {
          [self handleImportCompletion: assets errors: errors];
          return;
        }
      place(assets);
      [self finishImportOfCount: [assets count] errors: errors];
    }];
}

- (void)importVoiceOver:(NSURL *)url atTime:(double)time
          enhancesVoice:(BOOL)enhances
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
      /* Into the library and under the film in one step. */
      VEMediaAsset *recording = [assets firstObject];
      VEClip *clip =
        [[VEClip clipWithAssetID: recording.uniqueID] autorelease];
      clip.sourceIn = 0.0;
      clip.sourceOut = recording.durationSeconds;
      if (enhances)
        [VEVoiceRequest setEnhancesVoice: YES ofClip: clip];
      VEAddAssetsCommand *import =
        [[[VEAddAssetsCommand alloc] initWithProject: _document.project
                                              assets: @[ recording ]]
          autorelease];
      VEAddSoundCommand *place =
        [[[VEAddSoundCommand alloc]
          initWithTimeline: _document.project.timeline
                     clips: @[ clip ]
          preferredTrackID: nil
                    atTime: time
                      name: _(@"Voice-Over")] autorelease];
      VEGroupCommand *cmd =
        [[VEGroupCommand alloc] initWithName: _(@"Voice-Over")
                                    commands: @[ import, place ]];
      [_document.commandStack executeCommand: cmd];
      [cmd release];
#if VE_SPEECH
      [_document.speech recordingDidArrive: recording];
#endif
      [self handleImportCompletion: @[] errors: errors];
      TimelineController *controller = _document.timelineController;
      [controller timelineView].selectedClipIDs = @[ clip.uniqueID ];
      [controller refreshAfterModelChange: self];
      [controller setPlayheadTime: time];
      [_document.viewerController showTimelineAtTime: time];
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
      [controller->_browserView setActivityStopToolTip:
        _(@"Leave out the files that have not been imported yet")];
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

- (void)stopActivity:(id)sender
{
  if ([_importQueue isImporting])
    [self stopImporting: sender];
  else
    [_document.proxyPreparation stopMaking];
}

- (void)proxyActivityDidChange
{
  if ([_importQueue isImporting])
    return;
  VEProxyPreparation *proxies = _document.proxyPreparation;
  [_browserView setActivityStopToolTip:
    _(@"Make no more proxies for this project until it is opened again or Proxies is set anew. The proxies that are ready stay in use.")];
  [_browserView showActivity: [proxies activityText]
                    fraction: [proxies activityFraction]];
}

- (void)handleImportCompletion:(NSArray<VEMediaAsset *> *)assets
                        errors:(NSDictionary<NSURL *, NSError *> *)errors
{
  /* The project may have been closed in the meantime. */
  if (_document == nil)
    return;
  [self addImportedAssets: assets];
  [self finishImportOfCount: [assets count] errors: errors];
}

- (void)finishImportOfCount:(NSUInteger)count
                     errors:(NSDictionary<NSURL *, NSError *> *)errors
{
  [self proxyActivityDidChange];
  if ([errors count] > 0)
    [self tellAboutFailures: errors imported: count];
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
      return [[a path] ve_compareAsName: [b path]];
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
                                         text: asset.name
                                      toolTip:
    _(@"The name in the library. The file on the disk keeps its own.")
                                       button: _(@"Rename")];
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

- (void)addAssetsToTimeline:(NSArray<VEMediaAsset *> *)assets
{
  [_document.timelineController addAssets: assets
                                placement: VEAddAtNearestCut];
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

@end

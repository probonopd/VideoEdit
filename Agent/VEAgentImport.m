/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentImport.h"
#import "MediaLibraryController.h"
#import "VEAgentControllerPrivate.h"
#import "VEAgentFolders.h"
#import "VEAgentJobs.h"
#import "VEAgentSupport.h"
#import "VEAssetCommands.h"
#import "VEImportQueue.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VideoDocument.h"

#include <sys/stat.h>

/* As many as the user is not asked about. */
static const NSUInteger kMostFiles = 200;
static const NSTimeInterval kLookAgainAfter = 0.2;
static const NSTimeInterval kLookForFilmAfter = 0.5;

@implementation VEAgentImport
{
  VEImportQueue *_queue;
  NSArray<NSString *> *_paths;
  /* Not the film: the user can close it meanwhile. */
  NSString *_filmID;
  NSString *_job;
  /* Who wants it. */
  NSString *_client;
  BOOL _asking;
  BOOL _cancelled;
  NSArray<VEMediaAsset *> *_assets;
  NSDictionary<NSURL *, NSError *> *_errors;
}

+ (NSString *)problemWithPath:(id)path
{
  struct stat info;
  if (![path isKindOfClass: [NSString class]] || ![path isAbsolutePath])
    return [NSString stringWithFormat:
      @"%@ is not an absolute path of a file on this computer.", path];
  if (stat ([path fileSystemRepresentation], &info) != 0)
    return [NSString stringWithFormat: @"There is no file %@.", path];
  if (!S_ISREG (info.st_mode))
    return [NSString stringWithFormat:
      @"%@ is not a file. Give the paths of the files themselves.", path];
  if (![[VEImportQueue importableFileTypes] containsObject:
         [[path pathExtension] lowercaseString]])
    return [NSString stringWithFormat:
      @"%@ has none of the extensions of films, photos and sounds.", path];
  return nil;
}

+ (NSString *)startWithPaths:(NSArray<NSString *> *)paths
                        film:(VideoDocument *)film
                       error:(NSError **)error
{
  NSString *problem = [paths count] <= kMostFiles ? nil
    : [NSString stringWithFormat:
        @"At most %lu files can be imported at once.",
        (unsigned long) kMostFiles];
  NSMutableOrderedSet<NSString *> *files = [NSMutableOrderedSet orderedSet];
  for (id path in paths)
    {
      if (problem == nil)
        problem = [self problemWithPath: path];
      if (problem != nil)
        {
          if (error != NULL)
            *error = VEAgentError (VEAgentErrorParameters, @"%@", problem);
          return nil;
        }
      [files addObject: [path stringByStandardizingPath]];
    }
  VEAgentImport *import =
    [[[self alloc] initWithPaths: [files array]
                          filmID: film.identifier] autorelease];
  NSString *file = [import fileToAskForInFilm: film];
  NSString *folder = [VEAgentFolders folderOfFile: file];
  if (folder != nil && [[VEAgentFolders sharedFolders]
        answerForFolder: folder client: import->_client] != nil)
    {
      if (error != NULL)
        *error = [self refusalOfFile: file];
      return nil;
    }
  return [import start];
}

- (instancetype)initWithPaths:(NSArray<NSString *> *)paths
                       filmID:(NSString *)filmID
{
  self = [super init];
  if (self != nil)
    {
      _paths = [paths copy];
      _filmID = [filmID copy];
      _client = [[[VEAgentController sharedController] currentClient] copy];
      _queue = [VEImportQueue new];
    }
  return self;
}

- (void)dealloc
{
  [_queue release];
  [_paths release];
  [_filmID release];
  [_client release];
  [_job release];
  [_assets release];
  [_errors release];
  [super dealloc];
}

- (NSString *)start
{
  /* The job lets go of the block, and with it of self, when it is over. */
  _job = [[[VEAgentJobs sharedJobs] startJobNamed: @"Import Media" cancel: ^{
    [self cancel];
  }] copy];
  [self askOrRead];
  return _job;
}

#pragma mark - Asking the user

/* With the path that the assistant gave: where a link leads is not its
 * business. */
+ (NSError *)refusalOfFile:(NSString *)path
{
  return VEAgentError (VEAgentErrorRefused,
    @"The user does not allow you to import from the folder of %@. Do not try "
    @"again. If they want it after all, they can import a file of that folder "
    @"with File > Import Media....", path);
}

/* The first file from a folder that neither the film uses nor the user has
 * allowed. */
- (NSString *)fileToAskForInFilm:(VideoDocument *)film
{
  for (NSString *path in _paths)
    {
      NSString *folder = [VEAgentFolders folderOfFile: path];
      if (folder != nil
          && ![VEAgentFolders project: film.project usesFolder: folder]
          && ![[[VEAgentFolders sharedFolders]
                 answerForFolder: folder client: _client] boolValue])
        return path;
    }
  return nil;
}

- (VideoDocument *)filmOrFinish
{
  NSError *problem = nil;
  VideoDocument *film = [[VEAgentController sharedController]
    documentWithID: _filmID error: &problem];
  if (film == nil)
    [self finish: problem];
  return film;
}

- (void)askOrRead
{
  VideoDocument *film = [self filmOrFinish];
  if (film == nil)
    return;
  NSString *file = [self fileToAskForInFilm: film];
  NSString *folder = [VEAgentFolders folderOfFile: file];
  if (folder == nil)
    {
      [self readForFilm: film];
      return;
    }
  if ([[VEAgentFolders sharedFolders] answerForFolder: folder
                                               client: _client] != nil)
    {
      [self finish: [VEAgentImport refusalOfFile: file]];
      return;
    }
  _asking = YES;
  NSString *shown = [folder stringByAbbreviatingWithTildeInPath];
  [[VEAgentJobs sharedJobs]
       askInJob: _job
       question: [NSString stringWithFormat:
                   _(@"Let the AI agent import from %@?"), shown]
    explanation: [NSString stringWithFormat:
                   _(@"An AI agent wants to take files of the folder %@ into "
                     @"the library. The film uses none of that folder yet. "
                     @"The provider of the AI then learns the names of these "
                     @"files and what VideoEdit recognizes in them."), shown]
           note: [NSString stringWithFormat:
                   @"Waiting for the user: in the window of VideoEdit, below "
                   @"the picture, they are asked whether you may import from "
                   @"the folder of %@. Tell them, then ask for the job again.",
                   file]
         answer: ^(BOOL allowed) {
           _asking = NO;
           [NSObject cancelPreviousPerformRequestsWithTarget: self];
           [[VEAgentFolders sharedFolders] setAllowed: allowed
                                            forFolder: folder
                                               client: _client];
           [self askOrRead];
         }];
  [self performSelector: @selector (lookForFilm) withObject: nil
             afterDelay: kLookForFilmAfter];
}

/* A question about a film that is closed is none. */
- (void)lookForFilm
{
  if ([self filmOrFinish] != nil)
    [self performSelector: @selector (lookForFilm) withObject: nil
               afterDelay: kLookForFilmAfter];
}

#pragma mark - Reading the files

- (void)readForFilm:(VideoDocument *)film
{
  NSMutableArray<NSURL *> *unknown = [NSMutableArray array];
  for (NSString *path in _paths)
    if ([film.mediaLibraryController assetForFile: path] == nil)
      [unknown addObject: [NSURL fileURLWithPath: path]];

  NSString *job = _job;
  NSString *title = [_paths count] == 1
    ? [NSString stringWithFormat: _(@"Importing %@"),
                [_paths[0] lastPathComponent]]
    : [NSString stringWithFormat: _(@"Importing %lu files"),
                (unsigned long) [_paths count]];
  [[VEAgentJobs sharedJobs] showJob: job title: title];
  _queue.progressHandler = ^(NSInteger completed, NSInteger total) {
    [[VEAgentJobs sharedJobs] setProgress: (double) completed / total
                                    ofJob: job];
  };
  [_queue importFiles: unknown
    completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                         NSDictionary<NSURL *, NSError *> *errors) {
      _assets = [assets copy];
      _errors = [errors copy];
      [self performSelector: @selector (takeIn) withObject: nil
                 afterDelay: 0.0];
    }];
}

- (void)cancel
{
  if (_asking)
    {
      _asking = NO;
      [NSObject cancelPreviousPerformRequestsWithTarget: self];
      [self finish: nil];
      return;
    }
  _cancelled = YES;
  [_queue stopImporting];
}

- (void)finish:(id)resultOrError
{
  [[VEAgentJobs sharedJobs] finishJob: _job result: resultOrError];
}

/* The timer is that of the default mode: with a dialog open, or while the
 * user drags, the film stays as it is. */
- (void)takeIn
{
  if (_cancelled)
    {
      [self finish: VEAgentError (VEAgentErrorOperation, @"Cancelled")];
      return;
    }
  VEAgentController *agent = [VEAgentController sharedController];
  VideoDocument *film = [self filmOrFinish];
  if (film == nil)
    return;
  if (![agent filmCanChange: film error: NULL])
    {
      [self performSelector: @selector (takeIn) withObject: nil
                 afterDelay: kLookAgainAfter];
      return;
    }

  /* The user can have imported the same file meanwhile. */
  NSMutableArray<VEMediaAsset *> *added = [NSMutableArray array];
  for (VEMediaAsset *asset in _assets)
    if ([film.mediaLibraryController assetForFile: [asset.fileURL path]]
          == nil)
      [added addObject: asset];
  if ([added count] > 0)
    [agent executeCommand:
             [[[VEAddAssetsCommand alloc] initWithProject: film.project
                                                   assets: added] autorelease]
                   inFilm: film];

  NSMutableArray *imported = [NSMutableArray array];
  NSMutableArray *there = [NSMutableArray array];
  NSMutableArray *failed = [NSMutableArray array];
  for (NSString *path in _paths)
    {
      VEMediaAsset *asset = [film.mediaLibraryController assetForFile: path];
      if (asset != nil)
        [[added containsObject: asset] ? imported : there addObject:
          @{ @"id": asset.uniqueID, @"filmText": asset.name ?: @"",
             @"path": path }];
      else
        [failed addObject: @{ @"path": path, @"reason":
          [_errors[[NSURL fileURLWithPath: path]] localizedDescription]
            ?: @"It was not read." }];
    }
  [self finish: [agent answer: @{ @"imported": imported,
                                  @"alreadyThere": there,
                                  @"failed": failed }
                      forFilm: film]];
}

@end

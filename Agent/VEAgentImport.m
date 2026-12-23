/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentImport.h"
#import "MediaLibraryController.h"
#import "VEAgentControllerPrivate.h"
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

@implementation VEAgentImport
{
  VEImportQueue *_queue;
  NSArray<NSString *> *_paths;
  /* Not the film: the user can close it meanwhile. */
  NSString *_filmID;
  NSString *_job;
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
  return [import startForFilm: film];
}

- (instancetype)initWithPaths:(NSArray<NSString *> *)paths
                       filmID:(NSString *)filmID
{
  self = [super init];
  if (self != nil)
    {
      _paths = [paths copy];
      _filmID = [filmID copy];
      _queue = [VEImportQueue new];
    }
  return self;
}

- (void)dealloc
{
  [_queue release];
  [_paths release];
  [_filmID release];
  [_job release];
  [_assets release];
  [_errors release];
  [super dealloc];
}

- (NSString *)startForFilm:(VideoDocument *)film
{
  NSMutableArray<NSURL *> *unknown = [NSMutableArray array];
  for (NSString *path in _paths)
    if ([film.mediaLibraryController assetForFile: path] == nil)
      [unknown addObject: [NSURL fileURLWithPath: path]];

  _job = [[[VEAgentJobs sharedJobs] startJobNamed: @"Import Media" cancel: ^{
    [self cancel];
  }] copy];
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
  return _job;
}

- (void)cancel
{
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
  NSError *problem = nil;
  VideoDocument *film = [agent documentWithID: _filmID error: &problem];
  if (film == nil)
    {
      [self finish: problem];
      return;
    }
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

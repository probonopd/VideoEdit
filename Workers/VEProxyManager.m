/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProxyManager.h"

#import "VEDecodeSpeed.h"
#import "VEProxyGenerator.h"
#import "VEWaveformStore.h"

#import <sys/stat.h>
#import <sys/time.h>
#include <unistd.h>

NSString * const VEProxyManagerDidChangeNotification =
  @"VEProxyManagerDidChangeNotification";
NSString * const VEProxyManagerFilmsChangedKey = @"films";

/* Raise when proxies are made differently: the old ones are left behind
 * and removed by their age. */
static NSString * const kRecipe = @"5";
static NSString * const kSpeedsFile = @"speeds.plist";
/* What a second of proxy takes on the disk, from films of many kinds. */
static const double kBytesPerSecond = 400000.0;
static const long long kSpareBytes = 1024LL * 1024 * 1024;

/* What the manager knows of an owner. */
@interface VEProxyOwner : NSObject
{
@public
  id owner;   // not retained
  NSArray<VEMediaAsset *> *assets;
  BOOL making;
}
@end

@implementation VEProxyOwner
- (void)dealloc
{
  [assets release];
  [super dealloc];
}
@end

@implementation VEProxyManager
{
  NSMutableArray<VEProxyOwner *> *_owners;
  /* What was measured, by the name of the file as it was then. */
  NSMutableDictionary<NSString *, NSDictionary *> *_speeds;
  NSString *_speedsFolder;
  NSMutableSet<NSString *> *_failed;
  /* Proxies the user removed are not made again behind their back. */
  NSMutableSet<NSString *> *_removed;

  /* The one piece of work under way. */
  NSString *_jobName;
  VEMediaAsset *_jobAsset;
  BOOL _jobMakes;
  VEProxyGenerator *_generator;
  double _fraction;
  NSTask *_task;      // under @synchronized (self)
  BOOL _held;         // under @synchronized (self)
  int _threads;       // under @synchronized (self)

  NSTimer *_timer;
  BOOL (^_busyTest)(void);
  VEFolderSize *_folderSize;
}

@synthesize limitBytes = _limitBytes;
@synthesize daysKept = _daysKept;
@synthesize folderSize = _folderSize;

+ (instancetype)sharedManager
{
  static VEProxyManager *instance = nil;
  @synchronized (self)
    {
      if (instance == nil)
        instance = [[self alloc] init];
    }
  return instance;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _owners = [NSMutableArray new];
      _speeds = [NSMutableDictionary new];
      _failed = [NSMutableSet new];
      _removed = [NSMutableSet new];
      _limitBytes = 20LL * 1024 * 1024 * 1024;
      _daysKept = 30;
      _folderSize = [[VEFolderSize alloc] initWithFolder: ^NSString *{
        return [[VEProxyManager sharedManager] proxyCacheDirectory];
      }];
      /* A proxy in work would be written to its end by a program nobody
       * waits for any more, and lie there half named. */
      [[NSNotificationCenter defaultCenter]
        addObserver: self selector: @selector(applicationWillEnd:)
               name: @"NSApplicationWillTerminateNotification" object: nil];
    }
  return self;
}

- (NSString *)proxyCacheDirectory
{
  NSString *folder = [VEWaveformStore cacheDirectoryForKind: @"Proxies"];
  if (folder == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"There is no folder for the caches"];
  return folder;
}

#pragma mark - Which proxy belongs to a file

/* The name of the proxy of a file as it is now, without extension, or nil
 * when the file is not there. */
static NSString *VEProxyName(VEMediaAsset *asset)
{
  NSString *path = asset.fileURL.path;
  struct stat status;
  if ([path length] == 0
      || stat([path fileSystemRepresentation], &status) != 0)
    return nil;
  NSString *all = [NSString stringWithFormat: @"%@|%lld|%lld.%09ld|%@",
    path, (long long) status.st_size, (long long) status.st_mtim.tv_sec,
    (long) status.st_mtim.tv_nsec, kRecipe];
  return [[[all dataUsingEncoding: NSUTF8StringEncoding] md5Digest]
           hexadecimalRepresentation];
}

- (NSString *)pathForName:(NSString *)name asset:(VEMediaAsset *)asset
{
  (void)asset;
  /* The name says nothing about what is in the file: a film with sound
   * that a QuickTime file cannot hold has a Matroska file as proxy. */
  return [[[self proxyCacheDirectory] stringByAppendingPathComponent: name]
    stringByAppendingPathExtension: @"mov"];
}

- (NSString *)proxyPathForAsset:(VEMediaAsset *)asset
{
  if (asset == nil || asset.mediaType != VEMediaTypeVideo)
    return nil;
  NSString *name = VEProxyName(asset);
  if (name == nil)
    return nil;
  NSString *path = [self pathForName: name asset: asset];
  struct stat status;
  if (stat([path fileSystemRepresentation], &status) != 0)
    return nil;
  /* The time of the file says when it was last used; once a day is
   * exact enough for removing what nobody has used for weeks. */
  if (time(NULL) - status.st_mtim.tv_sec > 24 * 3600)
    utimes([path fileSystemRepresentation], NULL);
  return path;
}

- (BOOL)hasProxyForAsset:(VEMediaAsset *)asset
{
  return [self proxyPathForAsset: asset] != nil;
}

#pragma mark - What was measured

/* Beside the proxies, not among them: their folder holds what can be
 * removed, and its size is what the user is told. */
- (NSString *)speedsDirectory
{
  NSString *folder = [VEWaveformStore cacheDirectoryForKind: @"Decoding"];
  if (folder == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"There is no folder for the caches"];
  return folder;
}

- (void)readSpeeds
{
  NSString *folder = [self speedsDirectory];
  if ([folder isEqualToString: _speedsFolder])
    return;
  ASSIGN(_speedsFolder, folder);
  [_speeds removeAllObjects];
  NSDictionary *kept = [NSDictionary dictionaryWithContentsOfFile:
    [folder stringByAppendingPathComponent: kSpeedsFile]];
  if ([kept isKindOfClass: [NSDictionary class]])
    [_speeds addEntriesFromDictionary: kept];
}

- (void)writeSpeeds
{
  [_speeds writeToFile: [[self speedsDirectory]
                          stringByAppendingPathComponent: kSpeedsFile]
            atomically: YES];
}

- (VEDecodeSpeed *)speedOfAsset:(VEMediaAsset *)asset
{
  NSString *name = VEProxyName(asset);
  if (name == nil)
    return nil;
  [self readSpeeds];
  return [VEDecodeSpeed speedWithPlist: _speeds[name]];
}

- (void)setSpeed:(VEDecodeSpeed *)speed forAsset:(VEMediaAsset *)asset
{
  NSString *name = VEProxyName(asset);
  if (name == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"%@ is not there", asset.fileURL.path];
  [self readSpeeds];
  _speeds[name] = [speed plist];
  [self writeSpeeds];
  [self startNext];
  [self postChange: NO];
}

- (NSString *)placeOfProxyForAsset:(VEMediaAsset *)asset
{
  NSString *name = VEProxyName(asset);
  return name != nil ? [self pathForName: name asset: asset] : nil;
}

- (void)makeAgain
{
  [_failed removeAllObjects];
  [_removed removeAllObjects];
  [self startNext];
}

- (VEProxyState)stateOfAsset:(VEMediaAsset *)asset name:(NSString *)name
{
  if (asset.mediaType != VEMediaTypeVideo || name == nil)
    return VEProxyStateNone;
  struct stat status;
  if (stat([[self pathForName: name asset: asset] fileSystemRepresentation],
           &status) == 0)
    return VEProxyStateReady;
  if (_jobMakes && [name isEqualToString: _jobName])
    return VEProxyStateMaking;
  if ([_failed containsObject: name])
    return VEProxyStateFailed;
  if ([_removed containsObject: name])
    return VEProxyStateNotNeeded;
  /* A proxy has 540 lines: a film that is no larger needs no measuring. */
  if (asset.width > 0 && asset.height > 0
      && MIN(asset.width, asset.height) <= 540)
    return VEProxyStateNotNeeded;
  [self readSpeeds];
  VEDecodeSpeed *speed = [VEDecodeSpeed speedWithPlist: _speeds[name]];
  if (speed == nil)
    return VEProxyStateUnknown;
  return [speed canHaveProxy] && [speed playsBadly]
    ? VEProxyStateWanted : VEProxyStateNotNeeded;
}

- (VEProxyState)stateOfAsset:(VEMediaAsset *)asset
{
  return [self stateOfAsset: asset name: VEProxyName(asset)];
}

- (double)secondsToMakeAssets:(NSArray<VEMediaAsset *> *)assets
{
  double seconds = 0.0;
  for (VEMediaAsset *asset in assets)
    {
      VEDecodeSpeed *speed = [self speedOfAsset: asset];
      double rate = speed.framesPerSecond > 0.0 ? speed.framesPerSecond
        : asset.framesPerSecond > 0.0 ? asset.framesPerSecond : 25.0;
      double decoded = speed != nil ? [speed decodedPerSecond] : rate;
      /* Reading the pictures is most of the work; making them small and
       * writing them is about half as much again. */
      seconds += asset.durationSeconds * rate / MAX(1.0, decoded) * 1.5;
    }
  return seconds;
}

- (long long)bytesOfProxiesForAssets:(NSArray<VEMediaAsset *> *)assets
{
  double seconds = 0.0;
  for (VEMediaAsset *asset in assets)
    seconds += asset.durationSeconds;
  return (long long) (seconds * kBytesPerSecond);
}

#pragma mark - Owners

/* The films of an owner; none for one the manager does not know. */
- (NSArray<VEMediaAsset *> *)assetsOf:(id)owner
{
  VEProxyOwner *entry = [self entryOf: owner];
  return entry != nil ? entry->assets : @[];
}

- (VEProxyOwner *)entryOf:(id)owner
{
  for (VEProxyOwner *entry in _owners)
    if (entry->owner == owner)
      return entry;
  return nil;
}

- (void)setAssets:(NSArray<VEMediaAsset *> *)assets
           making:(BOOL)making
         forOwner:(id)owner
{
  VEProxyOwner *entry = [self entryOf: owner];
  if (assets == nil)
    {
      if (entry != nil)
        [_owners removeObject: entry];
    }
  else
    {
      if (entry == nil)
        {
          entry = [[VEProxyOwner new] autorelease];
          entry->owner = owner;
          [_owners addObject: entry];
          /* A project that is opened gets what it needs, also what was
           * removed before. */
          for (VEMediaAsset *asset in assets)
            {
              NSString *name = VEProxyName(asset);
              if (name != nil)
                [_removed removeObject: name];
            }
        }
      NSMutableArray *films = [NSMutableArray array];
      for (VEMediaAsset *asset in assets)
        if (asset.mediaType == VEMediaTypeVideo)
          [films addObject: asset];
      ASSIGN(entry->assets, films);
      entry->making = making;
    }
  /* A proxy nobody wants any more is not finished. */
  if (_jobName != nil && _jobMakes && ![self isWanted: _jobName])
    [_generator cancel];
  [self startNext];
}

- (BOOL)isWanted:(NSString *)name
{
  for (VEProxyOwner *entry in _owners)
    if (entry->making)
      for (VEMediaAsset *asset in entry->assets)
        if ([VEProxyName(asset) isEqualToString: name])
          return YES;
  return NO;
}

- (NSUInteger)countToMeasureForOwner:(id)owner
{
  NSUInteger count = 0;
  for (VEMediaAsset *asset in [self assetsOf: owner])
    if ([self stateOfAsset: asset] == VEProxyStateUnknown)
      count++;
  return count;
}

- (NSArray<VEMediaAsset *> *)assetsToMakeForOwner:(id)owner
{
  NSMutableArray *left = [NSMutableArray array];
  NSMutableSet *names = [NSMutableSet set];
  for (VEMediaAsset *asset in [self assetsOf: owner])
    {
      NSString *name = VEProxyName(asset);
      VEProxyState state = [self stateOfAsset: asset name: name];
      if ((state == VEProxyStateWanted || state == VEProxyStateMaking)
          && ![names containsObject: name])
        {
          [names addObject: name];
          [left addObject: asset];
        }
    }
  return left;
}

- (VEMediaAsset *)assetInWork
{
  return _jobMakes ? _jobAsset : nil;
}

- (double)fractionInWork
{
  return _jobMakes ? _fraction : 0.0;
}

#pragma mark - Holding

- (void)setBusyTest:(BOOL (^)(void))test
{
  if (test != _busyTest)
    {
      [_busyTest release];
      _busyTest = [test copy];
    }
}

- (BOOL (^)(void))busyTest
{
  return _busyTest;
}

- (BOOL)isHeld
{
  @synchronized (self)
    {
      return _held;
    }
}

- (void)look
{
  BOOL busy = _busyTest != nil && _busyTest();
  BOOL changed = NO;
  @synchronized (self)
    {
      changed = busy != _held;
      _held = busy;
      /* Said again at every look while it is held: a program that has
       * only just been started is not yet in a group of its own, and the
       * first stop went nowhere then. */
      if (_task != nil && [_task isRunning] && (changed || busy))
        {
          if (busy)
            [_task suspend];
          else
            [_task resume];
        }
    }
  if (changed && _jobName != nil)
    [self postChange: NO];
  if (!busy)
    [self startNext];
}

/* A program of the work under way has started (or ended, nil); on the
 * worker's thread. One that starts while something plays waits at once. */
- (void)noteTask:(NSTask *)task
{
  @synchronized (self)
    {
      if (task != nil)
        ASSIGN(_task, task);
      else
        DESTROY(_task);
      if (task != nil && _held)
        [task suspend];
    }
}

- (void)lookFromTimer:(NSTimer *)timer
{
  (void)timer;
  [self look];
}

- (void)watch:(BOOL)wanted
{
  if (wanted && _timer == nil)
    {
      _timer = [[NSTimer timerWithTimeInterval: 0.5 target: self
        selector: @selector(lookFromTimer:) userInfo: nil repeats: YES]
        retain];
      /* While a dialog is open and while the mouse is held, too. */
      for (NSString *mode in @[ NSDefaultRunLoopMode,
                                @"NSModalPanelRunLoopMode",
                                @"NSEventTrackingRunLoopMode" ])
        [[NSRunLoop mainRunLoop] addTimer: _timer forMode: mode];
    }
  else if (!wanted && _timer != nil)
    {
      [_timer invalidate];
      DESTROY(_timer);
    }
}

#pragma mark - Work

- (void)postChange:(BOOL)films
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEProxyManagerDidChangeNotification object: self
    userInfo: @{ VEProxyManagerFilmsChangedKey: @(films) }];
}

/* Whether the disk and the limit have room for the proxy of a film. */
- (BOOL)hasRoomForAsset:(VEMediaAsset *)asset
{
  long long wanted = [self bytesOfProxiesForAssets: @[ asset ]];
  [self prune];
  if ([self bytesOnDisk] + wanted > _limitBytes)
    {
      NSLog(@"VEProxyManager: no proxy of %@, the proxies have reached "
            @"their limit of %lld bytes", asset.fileURL.path, _limitBytes);
      return NO;
    }
  NSDictionary *disk = [[NSFileManager defaultManager]
    attributesOfFileSystemForPath: [self proxyCacheDirectory] error: NULL];
  long long space = [disk[NSFileSystemFreeSize] longLongValue];
  if (disk != nil && space < wanted + kSpareBytes)
    {
      NSLog(@"VEProxyManager: no proxy of %@, the disk has %lld bytes left",
            asset.fileURL.path, space);
      return NO;
    }
  return YES;
}

- (void)startNext
{
  if (_jobName != nil)
    return;
  VEMediaAsset *next = nil;
  NSString *nextName = nil;
  BOOL makes = NO;
  /* Measuring is quick and says what there is to do: all of it first. */
  for (int pass = 0; pass < 2 && next == nil; pass++)
    for (VEProxyOwner *entry in _owners)
      {
        if (next != nil || (pass == 1 && !entry->making))
          continue;
        for (VEMediaAsset *asset in entry->assets)
          {
            NSString *name = VEProxyName(asset);
            VEProxyState state = [self stateOfAsset: asset name: name];
            if (state != (pass == 0 ? VEProxyStateUnknown
                                    : VEProxyStateWanted))
              continue;
            if (pass == 1 && ![self hasRoomForAsset: asset])
              {
                [_failed addObject: name];
                continue;
              }
            next = asset;
            nextName = name;
            makes = pass == 1;
            break;
          }
      }
  [self watch: next != nil];
  if (next == nil)
    return;
  if (_busyTest != nil && _busyTest())
    {
      @synchronized (self)
        {
          _held = YES;
        }
      return;
    }

  ASSIGN(_jobName, nextName);
  ASSIGN(_jobAsset, next);
  _jobMakes = makes;
  _fraction = 0.0;
  NSMutableDictionary *job = [NSMutableDictionary dictionary];
  job[@"name"] = nextName;
  job[@"path"] = next.fileURL.path;
  job[@"duration"] = @(next.durationSeconds);
  if (makes)
    {
      VEDecodeSpeed *speed = [self speedOfAsset: next];
      double rate = speed.framesPerSecond > 0.0 ? speed.framesPerSecond
                                                : next.framesPerSecond;
      VEProxyManager *manager = self;
      _generator = [[VEProxyGenerator alloc]
        initWithFile: next.fileURL.path
        durationSeconds: next.durationSeconds
        framesPerSecond: rate
        proxyPath: [self pathForName: nextName asset: next]];
      _generator.started = ^(NSTask *task) {
        [manager noteTask: task];
      };
      _generator.progress = ^(double fraction) {
        [manager performSelectorOnMainThread: @selector(noteFraction:)
                                  withObject: @[ nextName, @(fraction) ]
                               waitUntilDone: NO];
      };
      job[@"generator"] = _generator;
    }
  @synchronized (self)
    {
      _threads++;
    }
  [NSThread detachNewThreadSelector: @selector(workOn:) toTarget: self
                         withObject: job];
  if (makes)
    [self postChange: NO];
}

- (void)noteFraction:(NSArray *)told
{
  if (![told[0] isEqualToString: _jobName])
    return;
  _fraction = [told[1] doubleValue];
  [self postChange: NO];
}

/* On a thread of its own. */
- (void)workOn:(NSDictionary *)job
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSMutableDictionary *result =
    [NSMutableDictionary dictionaryWithDictionary: job];
  NSError *error = nil;
  VEProxyGenerator *generator = job[@"generator"];
  if (generator != nil)
    {
      if ([generator make: &error])
        result[@"made"] = @YES;
      else if ([generator isCancelled])
        result[@"cancelled"] = @YES;
    }
  else
    {
      VEProxyManager *manager = self;
      VEDecodeSpeed *speed = [VEDecodeSpeed
        measureFile: job[@"path"]
        durationSeconds: [job[@"duration"] doubleValue]
        started: ^(NSTask *task) {
          [manager noteTask: task];
        }
        error: &error];
      if (speed != nil)
        result[@"speed"] = [speed plist];
    }
  if (error != nil)
    result[@"error"] = error;
  [self performSelectorOnMainThread: @selector(workDone:) withObject: result
                      waitUntilDone: NO];
  [pool release];
  @synchronized (self)
    {
      _threads--;
    }
}

- (void)workDone:(NSDictionary *)result
{
  NSString *name = result[@"name"];
  BOOL made = [result[@"made"] boolValue];
  if (![name isEqualToString: _jobName])
    return;   // the manager was reset in the meantime
  if (result[@"speed"] != nil)
    {
      [self readSpeeds];
      _speeds[name] = result[@"speed"];
      [self writeSpeeds];
    }
  else if (!made && ![result[@"cancelled"] boolValue])
    {
      /* The film is shown from its own file, as without proxies. */
      NSLog(@"VEProxyManager: %@",
            [result[@"error"] localizedDescription]);
      [_failed addObject: name];
    }
  DESTROY(_jobName);
  DESTROY(_jobAsset);
  DESTROY(_generator);
  _jobMakes = NO;
  _fraction = 0.0;
  if (made)
    [_folderSize contentsDidChange];
  [self startNext];
  [self postChange: made];
}

#pragma mark - The folder

/* The proxies there are: path, bytes and the time of their last use. */
- (NSArray<NSDictionary *> *)proxiesOnDisk
{
  NSString *folder = [self proxyCacheDirectory];
  NSMutableArray *all = [NSMutableArray array];
  for (NSString *file in [[NSFileManager defaultManager]
                           contentsOfDirectoryAtPath: folder error: NULL])
    {
      NSString *path = [folder stringByAppendingPathComponent: file];
      struct stat status;
      if (stat([path fileSystemRepresentation], &status) != 0)
        continue;
      [all addObject: @{ @"path": path, @"bytes": @(status.st_size),
                         @"used": @((long long) status.st_mtim.tv_sec),
                         @"whole": @([[file pathExtension]
                                       isEqualToString: @"mov"]) }];
    }
  return all;
}

- (long long)bytesOnDisk
{
  long long bytes = 0;
  for (NSDictionary *proxy in [self proxiesOnDisk])
    bytes += [proxy[@"bytes"] longLongValue];
  return bytes;
}

- (void)prune
{
  NSFileManager *files = [NSFileManager defaultManager];
  long long now = time(NULL);
  /* What an open project uses stays, whatever the limit says: it would
   * only be made again. */
  NSMutableSet *held = [NSMutableSet set];
  for (VEProxyOwner *entry in _owners)
    for (VEMediaAsset *asset in entry->assets)
      {
        NSString *name = VEProxyName(asset);
        if (name != nil)
          [held addObject: [self pathForName: name asset: asset]];
      }
  NSArray *all = [[self proxiesOnDisk] sortedArrayUsingComparator:
    ^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
      return [a[@"used"] compare: b[@"used"]];
    }];
  long long bytes = 0;
  for (NSDictionary *proxy in all)
    bytes += [proxy[@"bytes"] longLongValue];
  BOOL removed = NO;
  for (NSDictionary *proxy in all)
    {
      long long age = now - [proxy[@"used"] longLongValue];
      BOOL whole = [proxy[@"whole"] boolValue];
      BOOL goes;
      if (!whole)
        /* What a program that ended badly left half written. One of
         * today may be another VideoEdit's work under way. */
        goes = age > 24 * 3600;
      else if ([held containsObject: proxy[@"path"]])
        goes = NO;
      else
        goes = age > (long long) _daysKept * 24 * 3600
               || bytes > _limitBytes;
      if (!goes)
        continue;
      if ([files removeItemAtPath: proxy[@"path"] error: NULL])
        {
          bytes -= [proxy[@"bytes"] longLongValue];
          removed = YES;
        }
    }
  if (removed)
    [_folderSize contentsDidChange];
}

- (void)removeAllProxies
{
  /* Not made again at once for the projects that are open. */
  for (VEProxyOwner *entry in _owners)
    for (VEMediaAsset *asset in entry->assets)
      {
        NSString *name = VEProxyName(asset);
        VEProxyState state = [self stateOfAsset: asset name: name];
        if (state == VEProxyStateReady || state == VEProxyStateMaking
            || state == VEProxyStateWanted)
          [_removed addObject: name];
      }
  [_generator cancel];
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSDictionary *proxy in [self proxiesOnDisk])
    if ([proxy[@"whole"] boolValue])
      [files removeItemAtPath: proxy[@"path"] error: NULL];
  [_folderSize contentsDidChange];
  [self postChange: YES];
}

- (void)applicationWillEnd:(NSNotification *)notification
{
  (void)notification;
  [self reset];
  /* Until the thread has taken away what it wrote, for three seconds at
   * most. */
  for (int i = 0; i < 300; i++)
    {
      @synchronized (self)
        {
          if (_threads == 0)
            break;
        }
      usleep(10000);
    }
}

- (void)reset
{
  [_generator cancel];
  @synchronized (self)
    {
      if (_task != nil && [_task isRunning])
        {
          [_task terminate];
          [_task resume];
        }
      _held = NO;
    }
  [_owners removeAllObjects];
  [_failed removeAllObjects];
  [_removed removeAllObjects];
  DESTROY(_jobName);
  DESTROY(_jobAsset);
  DESTROY(_generator);
  DESTROY(_speedsFolder);
  [_speeds removeAllObjects];
  _jobMakes = NO;
  [self watch: NO];
}

@end

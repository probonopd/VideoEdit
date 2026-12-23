/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEVoiceCache.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEToolLocator.h"
#import "VEWaveformStore.h"
#import "VoiceEnhancer.h"

#import <errno.h>
#import <signal.h>
#import <sys/stat.h>
#import <sys/time.h>
#import <unistd.h>

NSString * const VEVoiceCacheDidChangeNotification =
  @"VEVoiceCacheDidChangeNotification";

/* A film that was not opened for this long gets its sound made again. */
static const double kDaysToKeep = 30.0;

#pragma mark - Requests

@interface VEVoiceRequest ()
/* The name of the processed file. */
@property (nonatomic, copy) NSString *fileName;
@end

@implementation VEVoiceRequest

- (instancetype)initWithPath:(NSString *)path
                    settings:(VoiceEnhanceSettings *)settings
{
  struct stat info;
  if (path == nil || stat([path fileSystemRepresentation], &info) != 0
      || access([path fileSystemRepresentation], R_OK) != 0)
    {
      [self release];
      return nil;
    }
  self = [super init];
  if (self != nil)
    {
      _sourcePath = [path copy];
      _settings = [settings copy];
      /* A file that was written anew is another one. FNV-1a, because the
       * hash of a string may differ from one run to the next. */
      NSString *source = [NSString stringWithFormat: @"%@|%lld|%lld.%09ld",
        path, (long long)info.st_size, (long long)info.st_mtime,
        (long)info.st_mtim.tv_nsec];
      unsigned long long hash = 14695981039346656037ULL;
      for (const char *c = [source UTF8String]; *c != '\0'; c++)
        hash = (hash ^ (unsigned char)*c) * 1099511628211ULL;
      _fileName = [[NSString alloc] initWithFormat: @"%016llx-%@.wav", hash,
                                    [settings identifier]];
    }
  return self;
}

- (void)dealloc
{
  [_sourcePath release];
  [_settings release];
  [_fileName release];
  [super dealloc];
}

- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass: [VEVoiceRequest class]]
    && [[other fileName] isEqualToString: _fileName];
}

- (NSUInteger)hash
{
  return [_fileName hash];
}

+ (VoiceEnhanceSettings *)settingsOfClip:(VEClip *)clip
{
  return [VoiceEnhanceSettings settingsWithDictionary: clip.voiceSettings]
    ?: [VoiceEnhanceSettings defaultSettings];
}

+ (void)setEnhancesVoice:(BOOL)on ofClip:(VEClip *)clip
{
  if (on && clip.voiceSettings == nil)
    clip.voiceSettings = [[self settingsOfClip: clip] dictionaryRepresentation];
  clip.enhancesVoice = on;
}

+ (instancetype)requestForSoundOfClip:(VEClip *)clip
                            inProject:(VEProject *)project
{
  VEMediaAsset *asset = [project assetWithID: clip.assetID];
  if (asset == nil || !asset.hasAudio || clip.isFrozen)
    return nil;
  return [[[self alloc] initWithPath: asset.fileURL.path
                            settings: [self settingsOfClip: clip]] autorelease];
}

+ (instancetype)requestForClip:(VEClip *)clip inProject:(VEProject *)project
{
  return clip.enhancesVoice ? [self requestForSoundOfClip: clip
                                                inProject: project] : nil;
}

+ (NSArray<VEVoiceRequest *> *)requestsOfProject:(VEProject *)project
{
  NSMutableArray *requests = [NSMutableArray array];
  for (VEClip *clip in [project.timeline allClips])
    {
      VEVoiceRequest *request = [self requestForClip: clip inProject: project];
      if (request != nil && ![requests containsObject: request])
        [requests addObject: request];
    }
  return requests;
}

@end

#pragma mark - Cache

@implementation VEVoiceCache
{
  NSString *_cacheDirectory;
  /* What each owner needs, by the owner's address. */
  NSMutableDictionary<NSValue *, NSArray<VEVoiceRequest *> *> *_wanted;
  NSMutableArray<VEVoiceRequest *> *_waiting;
  NSMutableDictionary<NSString *, NSError *> *_errors;
  VEVoiceRequest *_current;
  VoiceEnhancer *_enhancer;
}

+ (instancetype)sharedCache
{
  static VEVoiceCache *cache = nil;
  @synchronized (self)
    {
      if (cache == nil)
        cache = [self new];
    }
  return cache;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _wanted = [NSMutableDictionary new];
      _waiting = [NSMutableArray new];
      _errors = [NSMutableDictionary new];
      _cacheDirectory =
        [[VEWaveformStore cacheDirectoryForKind: @"Voices"] copy];
      _modelPath = [[[NSBundle mainBundle] pathForResource: @"std"
                                                    ofType: @"rnnn"
                                               inDirectory: @"VoiceModel"] copy];
      [self removeFilesUnusedForDays: kDaysToKeep];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(applicationWillTerminate:)
               name: @"NSApplicationWillTerminateNotification"
             object: nil];
    }
  return self;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
  (void)notification;
  [_enhancer cancel];
}

- (NSString *)completePathOfRequest:(VEVoiceRequest *)request
{
  return [_cacheDirectory stringByAppendingPathComponent: request.fileName];
}

- (NSString *)pathOfRequest:(VEVoiceRequest *)request
{
  if (request == nil)
    return nil;
  NSString *path = [self completePathOfRequest: request];
  /* The date says when it was used last. */
  return utimes([path fileSystemRepresentation], NULL) == 0 ? path : nil;
}

- (VEVoiceState)stateOfRequest:(VEVoiceRequest *)request
{
  if ([request isEqual: _current])
    return VEVoiceStateRunning;
  if ([_waiting containsObject: request])
    return VEVoiceStateWaiting;
  if ([self pathOfRequest: request] != nil)
    return VEVoiceStateReady;
  return request != nil && _errors[request.fileName] != nil
    ? VEVoiceStateFailed : VEVoiceStateNone;
}

- (double)progressOfRequest:(VEVoiceRequest *)request
{
  switch ([self stateOfRequest: request])
    {
    case VEVoiceStateRunning: return _enhancer.progress;
    case VEVoiceStateReady: return 1.0;
    default: return 0.0;
    }
}

- (NSError *)errorOfRequest:(VEVoiceRequest *)request
{
  return request != nil ? _errors[request.fileName] : nil;
}

- (void)didChange
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEVoiceCacheDidChangeNotification object: self];
}

#pragma mark - Work

- (BOOL)isWanted:(VEVoiceRequest *)request
{
  for (NSArray *requests in [_wanted allValues])
    if ([requests containsObject: request])
      return YES;
  return NO;
}

- (void)setRequests:(NSArray<VEVoiceRequest *> *)requests forOwner:(id)owner
{
  NSValue *key = [NSValue valueWithNonretainedObject: owner];
  NSArray *before = [[_wanted[key] retain] autorelease];
  if ([requests count] > 0)
    _wanted[key] = [[requests copy] autorelease];
  else
    [_wanted removeObjectForKey: key];
  if ([before ?: @[] isEqualToArray: requests ?: @[]])
    return;

  for (VEVoiceRequest *request in [[_waiting copy] autorelease])
    if (![self isWanted: request])
      [_waiting removeObject: request];
  if (_current != nil && ![self isWanted: _current])
    [_enhancer cancel];
  for (VEVoiceRequest *request in requests)
    {
      if ([before containsObject: request]
          || [_waiting containsObject: request]
          || [self pathOfRequest: request] != nil)
        continue;
      [_errors removeObjectForKey: request.fileName];
      /* One that is being given up right now starts again after it. */
      if (![request isEqual: _current])
        [_waiting addObject: request];
    }
  [self startNext];
  [self didChange];
}

- (void)startNext
{
  if (_current != nil || [_waiting count] == 0)
    return;
  _current = [_waiting[0] retain];
  [_waiting removeObjectAtIndex: 0];
  _enhancer = [[VoiceEnhancer alloc]
    initWithFFmpegPath: [VEToolLocator pathOfExecutable: @"ffmpeg"]
             modelPath: _modelPath
             inputPath: _current.sourcePath
            outputPath: [self completePathOfRequest: _current]
              settings: _current.settings];
  /* MLT turns mono down when it makes it stereo, but not always. */
  _enhancer.alwaysStereo = YES;
  /* This object lives as long as the application. */
  __block VEVoiceCache *cache = self;
  _enhancer.progressHandler = ^(double progress) {
    (void)progress;
    [cache didChange];
  };
  _enhancer.completionHandler = ^(NSError *error) {
    [cache didEndWithError: error];
  };
  [_enhancer start];
}

- (void)didEndWithError:(NSError *)error
{
  VEVoiceRequest *request = [_current autorelease];
  _current = nil;
  [_enhancer autorelease];
  _enhancer = nil;
  if (error != nil && [error code] == VoiceEnhancerErrorCancelled)
    {
      /* Somebody changed their mind and back again before it had stopped. */
      if ([self isWanted: request])
        [_waiting insertObject: request atIndex: 0];
    }
  else if (error != nil)
    {
      NSLog(@"Enhance Voice: %@: %@\n%@", request.sourcePath,
            [error localizedDescription],
            [error userInfo][VoiceEnhancerDetailKey]);
      NSMutableDictionary *info =
        [NSMutableDictionary dictionaryWithDictionary: [error userInfo]];
      info[NSLocalizedDescriptionKey] = _([error localizedDescription]);
      _errors[request.fileName] = [NSError errorWithDomain: [error domain]
                                                      code: [error code]
                                                  userInfo: info];
    }
  [self startNext];
  [self didChange];
}

#pragma mark - Cleaning up

- (void)removeFilesUnusedForDays:(double)days
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *mark = [VoiceEnhancer unfinishedFileMark];
  NSDate *oldest = [NSDate dateWithTimeIntervalSinceNow: -days * 86400.0];
  for (NSString *name in [files contentsOfDirectoryAtPath: _cacheDirectory
                                                    error: NULL])
    {
      NSString *path = [_cacheDirectory stringByAppendingPathComponent: name];
      NSRange found = [name rangeOfString: mark];
      BOOL useless;
      if (found.location != NSNotFound)
        {
          /* The number of the process that was writing it stands there. */
          pid_t writer = [[name substringFromIndex: NSMaxRange(found)] intValue];
          useless = kill(writer, 0) != 0 && errno == ESRCH;
        }
      else
        useless = [[[files attributesOfItemAtPath: path error: NULL]
                     fileModificationDate] compare: oldest]
                    == NSOrderedAscending;
      if (useless)
        [files removeItemAtPath: path error: NULL];
    }
}

@end

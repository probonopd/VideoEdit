/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProxyGenerator.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

#import <sys/select.h>
#import <sys/wait.h>
#import <unistd.h>

@interface VEProxyGenerator ()
@property (nonatomic, strong) VEMediaAsset *asset;
@property (nonatomic, copy) NSString *proxyPath;
@property (nonatomic, copy) NSString *cacheDir;
@property (nonatomic, strong) NSTask *task;
@property (nonatomic, strong) NSThread *workerThread;
@property (nonatomic, assign) BOOL cancelled;
@end

@implementation VEProxyGenerator

- (instancetype)initWithAsset:(VEMediaAsset *)asset
                   proxyPath:(NSString *)proxyPath
         proxyCacheDirectory:(NSString *)cacheDir
{
  self = [super init];
  if (self != nil)
    {
      _asset = asset;
      _proxyPath = [proxyPath copy];
      _cacheDir = [cacheDir copy];
      _cancelled = NO;
    }
  return self;
}

- (void)generateWithCompletion:(void (^)(BOOL, NSError *))completion
{
  if (_asset.fileURL == nil)
    {
      if (completion)
        {
          NSError *error =
            [NSError errorWithDomain: @"VEProxyGenerator"
                                code: 1
                            userInfo: @{ NSLocalizedDescriptionKey:
                                           _(@"Asset has no file URL.") }];
          completion(NO, error);
        }
      return;
    }

  _workerThread =
    [[NSThread alloc] initWithTarget: self
                            selector: @selector(workerThreadMain:)
                              object: [completion copy]];
  _workerThread.name = @"VEProxyGenerator";
  [_workerThread start];
}

- (void)workerThreadMain:(void (^)(BOOL, NSError *))completion
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  NSString *ffmpegPath = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpegPath == nil)
    {
      [self deliverCompletionOnMain: NO
                              error: [NSError errorWithDomain: @"VEProxyGenerator"
                                                          code: 1
                                                      userInfo: @{ NSLocalizedDescriptionKey:
                                                                       _(@"ffmpeg not found on PATH.") }]
                         completion: completion];
      [pool release];
      return;
    }

  NSString *srcPath = _asset.fileURL.path;
  NSString *dstPath = _proxyPath;

  if (dstPath == nil)
    {
      dstPath =
        [_cacheDir stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"%@.mp4", _asset.uniqueID]];
    }

  NSMutableArray<NSString *> *args = [NSMutableArray array];
  [args addObject: @"-nostdin"];
  [args addObject: @"-loglevel"];
  [args addObject: @"error"];
  [args addObject: @"-y"];
  [args addObject: @"-i"];
  [args addObject: srcPath];
  [args addObject: @"-vf"];
  [args addObject: @"scale=-2:540"];
  [args addObject: @"-c:v"];
  [args addObject: @"libx264"];
  [args addObject: @"-preset"];
  [args addObject: @"ultrafast"];
  [args addObject: @"-crf"];
  [args addObject: @"28"];
  /* A keyframe every second: with the encoder's own 250 frames every
   * step of scrubbing decodes five seconds on average to show one
   * picture. Costs four percent of the file. */
  [args addObject: @"-g"];
  [args addObject: @"25"];
  [args addObject: @"-c:a"];
  [args addObject: @"aac"];
  [args addObject: @"-b:a"];
  [args addObject: @"128k"];
  [args addObject: @"-shortest"];
  [args addObject: @"-progress"];
  [args addObject: @"pipe:1"];
  [args addObject: @"-nostats"];
  [args addObject: dstPath];

  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = ffmpegPath;
  task.arguments = args;

  NSPipe *stdoutPipe = [NSPipe pipe];
  NSPipe *stderrPipe = [NSPipe pipe];
  task.standardOutput = stdoutPipe;
  task.standardError = stderrPipe;

  @try
    {
      [task launchRegistered];
    }
  @catch (NSException *exception)
    {
      [self deliverCompletionOnMain: NO
                              error: [NSError errorWithDomain: @"VEProxyGenerator"
                                                          code: 2
                                                      userInfo: @{ NSLocalizedDescriptionKey:
                                                                       [NSString stringWithFormat:
                                                                             _(@"Failed to launch ffmpeg: %@"),
                                                                             exception.reason ?: exception.name] }]
                         completion: completion];
      [pool release];
      return;
    }

  /* -cancel comes from another thread. */
  @synchronized (self)
    {
      self.task = task;
    }

  [self drainPipe: stdoutPipe.fileHandleForReading];
  [self drainPipe: stderrPipe.fileHandleForReading];

  [task waitUntilExit];

  @synchronized (self)
    {
      self.task = nil;
    }

  if (_cancelled)
    {
      [[NSFileManager defaultManager] removeItemAtPath: dstPath error: nil];
      [self deliverCompletionOnMain: NO
                              error: [NSError errorWithDomain: @"VEProxyGenerator"
                                                          code: 3
                                                      userInfo: @{ NSLocalizedDescriptionKey:
                                                                       _(@"Proxy generation was cancelled.") }]
                         completion: completion];
      [pool release];
      return;
    }

  int status = [task terminationStatus];
  if (status == 0 && [[NSFileManager defaultManager] fileExistsAtPath: dstPath])
    {
      self.proxyPath = dstPath;
      [self deliverCompletionOnMain: YES error: nil completion: completion];
    }
  else
    {
      [self deliverCompletionOnMain: NO
                              error: [NSError errorWithDomain: @"VEProxyGenerator"
                                                          code: 4
                                                      userInfo: @{ NSLocalizedDescriptionKey:
                                                                       [NSString stringWithFormat:
                                                                             _(@"ffmpeg exited with status %d"),
                                                                             status] }]
                         completion: completion];
    }

  [pool release];
}

- (void)drainPipe:(NSFileHandle *)handle
{
  NSMutableData *buffer = [NSMutableData dataWithCapacity: 4096];
  fd_set readSet;
  FD_ZERO(&readSet);
  int fd = handle.fileDescriptor;
  FD_SET(fd, &readSet);

  struct timeval timeout = { 0, 100000 };
  while (select(fd + 1, &readSet, NULL, NULL, &timeout) > 0)
    {
      uint8_t chunk[4096];
      ssize_t got = read(fd, chunk, sizeof(chunk));
      if (got <= 0)
        break;
      [buffer appendBytes: chunk length: (NSUInteger) got];
      [buffer setLength: 0];
    }
}

- (void)deliverCompletionOnMain:(BOOL)success
                           error:(NSError *)error
                      completion:(void (^)(BOOL, NSError *))completion
{
  if (completion == nil)
    return;
  [self performSelectorOnMainThread: @selector(deliverCompletion:)
                         withObject: @{ @"success": @(success),
                                        @"error": error ?: [NSNull null],
                                        @"completion": completion }
                      waitUntilDone: NO];
}

- (void)deliverCompletion:(NSDictionary *)info
{
  void (^completion)(BOOL, NSError *) = info[@"completion"];
  BOOL success = [info[@"success"] boolValue];
  NSError *error = info[@"error"];
  if ([error isKindOfClass: [NSNull class]])
    error = nil;
  completion(success, error);
}

- (void)cancel
{
  _cancelled = YES;
  @synchronized (self)
    {
      if (_task != nil && _task.isRunning)
        [_task terminate];
    }
}

@end

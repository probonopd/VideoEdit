/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEArchiveWriter.h"
#import "VEProject.h"
#import "VEMediaAsset.h"

static NSString *VEPathOfExecutable(NSString *name)
{
  const char *pathEnv = getenv("PATH");
  NSString *searchPath = pathEnv && *pathEnv
    ? @(pathEnv)
    : @"/usr/local/bin:/usr/bin:/bin";
  for (NSString *dir in [searchPath componentsSeparatedByString: @":"])
    {
      if (!dir.length)
        continue;
      NSString *candidate = [dir stringByAppendingPathComponent: name];
      if ([[NSFileManager defaultManager] isExecutableFileAtPath: candidate])
        return candidate;
    }
  return nil;
}

@implementation VEArchiveWriter
{
  VEProject *_project;
  NSURL *_projectURL;
  NSURL *_archiveURL;

  NSLock *_lock;
  BOOL _cancelled;
  BOOL _finished;
  NSThread *_workerThread;
  NSTask *_zipTask;
  NSString *_tempDir;
}

+ (instancetype)writerWithProject:(VEProject *)project
                      projectURL:(NSURL *)projectURL
                      archiveURL:(NSURL *)archiveURL
{
  VEArchiveWriter *w = [[self alloc] init];
  if (w)
    {
      w->_project = project;
      w->_projectURL = projectURL;
      w->_archiveURL = archiveURL;
      w->_lock = [NSLock new];
    }
  return w;
}

- (void)dealloc
{
  [self cancel];
  [_lock release];
  [super dealloc];
}

- (BOOL)start
{
  [_lock lock];
  if (_finished)
    {
      [_lock unlock];
      return NO;
    }
  _finished = NO;
  _cancelled = NO;
  [_lock unlock];

  _workerThread = [[NSThread alloc] initWithTarget: self
                                          selector: @selector(workerMain)
                                            object: nil];
  _workerThread.name = @"VEArchiveWriter";
  [_workerThread start];
  return YES;
}

- (void)cancel
{
  [_lock lock];
  if (_finished)
    {
      [_lock unlock];
      return;
    }
  _cancelled = YES;
  if (_zipTask && _zipTask.isRunning)
    [_zipTask terminate];
  [_lock unlock];
}

- (void)workerMain
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  NSFileManager *fm = [NSFileManager defaultManager];

  NSString *uuidStr = [[NSUUID UUID] UUIDString];
  NSString *archiveDirName = [NSString stringWithFormat: @"VideoEdit-archive-%@", uuidStr];
  _tempDir = [[NSTemporaryDirectory() stringByAppendingPathComponent: archiveDirName] retain];

  if (![fm createDirectoryAtPath: _tempDir
      withIntermediateDirectories: YES
                       attributes: nil
                            error: nil])
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 1
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                @"Could not create temp directory." }]
            tempDir: nil];
      [pool release];
      return;
    }

  NSString *projectName = [_projectURL lastPathComponent];
  if (!projectName)
    projectName = @"project.veproject";
  NSString *projectCopyPath = [_tempDir stringByAppendingPathComponent: projectName];

  NSError *copyError = nil;
  if (![fm copyItemAtURL: _projectURL
                   toURL: [NSURL fileURLWithPath: projectCopyPath]
                   error: &copyError])
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 2
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                @"Could not copy project file." }]
            tempDir: _tempDir];
      [pool release];
      return;
    }

  NSArray<NSURL *> *mediaURLs = [_project mediaFileURLs];
  NSInteger totalItems = 1 + [mediaURLs count];
  NSInteger currentItem = 0;

  for (NSURL *mediaURL in mediaURLs)
    {
      [_lock lock];
      if (_cancelled)
        {
          [_lock unlock];
          [self finishWithError:
                  [NSError errorWithDomain: @"VEArchiveWriter"
                                       code: 3
                                   userInfo: @{ NSLocalizedDescriptionKey:
                                                    @"Archive cancelled." }]
                tempDir: _tempDir];
          [pool release];
          return;
        }
      [_lock unlock];

      currentItem++;
      double fraction = (double)currentItem / (double)totalItems;
      [self deliverProgress: fraction
            statusMessage: [NSString stringWithFormat: @"Copying %@...",
                                                     mediaURL.lastPathComponent]];

      NSString *destPath = [_tempDir stringByAppendingPathComponent:
                                        [mediaURL lastPathComponent]];
      NSError *mediaCopyError = nil;
      if (![fm copyItemAtURL: mediaURL
                        toURL: [NSURL fileURLWithPath: destPath]
                        error: &mediaCopyError])
        {
          NSString *destPath2 = [self uniqueFilePath: destPath
                                           fromURL: mediaURL];
          if (![fm copyItemAtURL: mediaURL
                            toURL: [NSURL fileURLWithPath: destPath2]
                            error: nil])
            {
              [self deliverProgress: fraction
                    statusMessage: [NSString stringWithFormat:
                                              @"Skipped (not found): %@",
                                              mediaURL.lastPathComponent]];
            }
        }
    }

  [self deliverProgress: 1.0 statusMessage: @"Creating archive..."];

  NSString *zipPath = VEPathOfExecutable(@"zip");
  if (!zipPath)
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 4
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                @"zip command not found." }]
            tempDir: _tempDir];
      [pool release];
      return;
    }

  _zipTask = [NSTask new];
  _zipTask.launchPath = zipPath;
  NSString *archiveName = [[_archiveURL lastPathComponent]
                            stringByDeletingPathExtension];
  if (![archiveName hasSuffix: @".zip"])
    archiveName = [archiveName stringByAppendingPathExtension: @"zip"];
  _zipTask.currentDirectoryPath = _tempDir;
  _zipTask.arguments = @[@"-r", archiveName, @"."];
  _zipTask.environment = @{ @"ZIPOPTS": @"-1" };

  NSPipe *stdoutPipe = [NSPipe pipe];
  NSPipe *stderrPipe = [NSPipe pipe];
  _zipTask.standardOutput = stdoutPipe;
  _zipTask.standardError = stderrPipe;

  @try
    {
      [_zipTask launch];
    }
  @catch (NSException *exc)
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 5
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                [NSString stringWithFormat:
                                                      @"Could not start zip: %@",
                                                      exc.reason ?: exc.name] }]
            tempDir: _tempDir];
      [pool release];
      return;
    }

  [_zipTask waitUntilExit];

  [_lock lock];
  BOOL wasCancelled = _cancelled;
  [_lock unlock];

  NSData *stderrData = [[stderrPipe fileHandleForReading] readDataToEndOfFile];
  NSString *stderrStr = [[NSString alloc] initWithData: stderrData
                                              encoding: NSUTF8StringEncoding];
  [stderrStr release];

  if (wasCancelled)
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 3
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                @"Archive cancelled." }]
            tempDir: _tempDir];
      [pool release];
      return;
    }

  if (_zipTask.terminationStatus != 0)
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 6
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                @"zip command failed." }]
            tempDir: _tempDir];
      [pool release];
      return;
    }

  NSString *createdZipPath = [_tempDir stringByAppendingPathComponent: archiveName];
  NSURL *finalURL = [NSURL fileURLWithPath: createdZipPath];

  if (![fm fileExistsAtPath: createdZipPath])
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 7
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                @"Archive was not created." }]
            tempDir: _tempDir];
      [pool release];
      return;
    }

  NSError *moveError = nil;
  if ([fm fileExistsAtPath: _archiveURL.path])
    [fm removeItemAtURL: _archiveURL error: nil];
  if (![fm moveItemAtURL: finalURL toURL: _archiveURL error: &moveError])
    {
      [self finishWithError:
              [NSError errorWithDomain: @"VEArchiveWriter"
                                   code: 8
                               userInfo: @{ NSLocalizedDescriptionKey:
                                                @"Could not move archive to final location." }]
            tempDir: _tempDir];
      [pool release];
      return;
    }

  [self finishWithError: nil tempDir: _tempDir];
  [pool release];
}

- (NSString *)uniqueFilePath:(NSString *)path fromURL:(NSURL *)url
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *base = [path stringByDeletingPathExtension];
  NSString *ext = [path pathExtension];
  NSInteger counter = 1;
  NSString *candidate = path;
  while ([fm fileExistsAtPath: candidate])
    {
      candidate = [NSString stringWithFormat: @"%@_%@.%@",
                                             base,
                                             @(counter).stringValue,
                                             ext];
      counter++;
    }
  return candidate;
}

- (void)deliverProgress:(double)fraction statusMessage:(NSString *)message
{
  if (!self.progressHandler)
    return;
  [self performSelectorOnMainThread: @selector(deliverProgressOnMain:)
                         withObject: @{ @"fraction": @(fraction),
                                        @"message": message }
                      waitUntilDone: NO];
}

- (void)deliverProgressOnMain:(NSDictionary *)info
{
  if (self.progressHandler)
    self.progressHandler([info[@"fraction"] doubleValue],
                        info[@"message"]);
}

- (void)finishWithError:(NSError *)error tempDir:(NSString *)tempDir
{
  [_lock lock];
  _finished = YES;
  if (tempDir)
    {
      [[NSFileManager defaultManager] removeItemAtPath: tempDir error: nil];
    }
  [_lock unlock];

  [self performSelectorOnMainThread: @selector(deliverCompletionOnMain:)
                         withObject: error
                      waitUntilDone: NO];
}

- (void)deliverCompletionOnMain:(NSError *)error
{
  if (self.completionHandler)
    self.completionHandler(_archiveURL, error);
}

@end

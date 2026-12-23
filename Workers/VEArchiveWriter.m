/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEArchiveWriter.h"
#import "VENumberText.h"
#import "VEToolLocator.h"
#import "VEProject.h"
#import "NSTask+VELaunch.h"

#include <unistd.h>

NSString * const VEArchiveErrorDomain = @"VEArchiveErrorDomain";

/* The names of so many missing files fit into a message. */
static const NSUInteger kNamedFiles = 5;
/* The exit status of zip when its output could not be written. */
static const int kZipCouldNotWrite = 14;

static NSError *ArchiveError(VEArchiveError code, NSString *message,
                             NSString *detail)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  info[NSLocalizedDescriptionKey] = message;
  if ([detail length] > 0)
    info[NSLocalizedRecoverySuggestionErrorKey] = detail;
  return [NSError errorWithDomain: VEArchiveErrorDomain code: code
                         userInfo: info];
}

@implementation VEArchiveWriter
{
  NSString *_projectName;
  /* The project as it goes into the archive, and where the files are that
   * it names: name in the archive -> path. */
  NSDictionary *_plist;
  NSMutableDictionary<NSString *, NSString *> *_files;

  /* The hidden folder beside the archive in which it grows. */
  NSString *_workingPath;

  NSConditionLock *_finished;
  NSLock *_lock;
  BOOL _started;
  BOOL _cancelled;
  NSTask *_zipTask;
}

@synthesize archiveURL = _archiveURL;
@synthesize totalBytes = _totalBytes;
@synthesize completionHandler = _completionHandler;

+ (instancetype)writerWithProject:(VEProject *)project
                      projectURL:(NSURL *)projectURL
                      archiveURL:(NSURL *)archiveURL
{
  VEArchiveWriter *writer = [[self alloc] init];
  writer->_projectName =
    [[[projectURL lastPathComponent] stringByDeletingPathExtension] copy];
  writer->_archiveURL = [archiveURL retain];
  /* Taken now: the project may be edited while the archive is made. */
  [writer readProject: project];
  writer->_workingPath = [[[[archiveURL path] stringByDeletingLastPathComponent]
    stringByAppendingPathComponent: [@".VideoEdit-" stringByAppendingString:
      [[NSProcessInfo processInfo] globallyUniqueString]]] copy];
  return writer;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _files = [NSMutableDictionary new];
      _lock = [NSLock new];
      _finished = [[NSConditionLock alloc] initWithCondition: NO];
    }
  return self;
}

- (void)dealloc
{
  [_projectName release];
  [_archiveURL release];
  [_plist release];
  [_files release];
  [_workingPath release];
  [_finished release];
  [_lock release];
  [_zipTask release];
  [_completionHandler release];
  [super dealloc];
}

/* Every file gets a name of its own beside the project. */
- (void)readProject:(VEProject *)project
{
  NSMutableDictionary<NSString *, NSString *> *names =
    [NSMutableDictionary dictionary];
  NSMutableSet<NSString *> *taken = [NSMutableSet set];
  _plist = [[project plistRepresentationWithFiles: ^NSString *(NSString *path) {
    NSString *name = names[path];
    if (name != nil)
      return name;
    NSString *file = [path lastPathComponent];
    NSString *extension = [file pathExtension];
    NSString *stem = [file stringByDeletingPathExtension];
    /* Some disks do not tell "a.jpg" from "A.JPG". */
    for (int number = 2; [taken containsObject: [file lowercaseString]];
         number++)
      {
        file = [NSString stringWithFormat: @"%@ %d", stem, number];
        if ([extension length] > 0)
          file = [file stringByAppendingPathExtension: extension];
      }
    [taken addObject: [file lowercaseString]];
    name = [VEProjectMediaFolder stringByAppendingPathComponent: file];
    names[path] = name;
    _files[name] = path;
    return name;
  }] retain];

  for (NSString *path in [_files allValues])
    _totalBytes += [[[NSFileManager defaultManager]
      attributesOfItemAtPath: [path stringByResolvingSymlinksInPath]
                       error: NULL] fileSize];
}

- (BOOL)start
{
  if (_started)
    return NO;
  _started = YES;
  /* The thread keeps the writer until it is through. */
  NSThread *thread = [[NSThread alloc] initWithTarget: self
                                             selector: @selector(workerMain)
                                               object: nil];
  [thread setName: @"VEArchiveWriter"];
  [thread start];
  [thread release];
  return YES;
}

- (void)cancel
{
  [_lock lock];
  _cancelled = YES;
  if ([_zipTask isRunning])
    [_zipTask terminate];
  [_lock unlock];
}

- (BOOL)isCancelled
{
  [_lock lock];
  BOOL cancelled = _cancelled;
  [_lock unlock];
  return cancelled;
}

/* The media is only stored, so the archive grows to its size; zip writes it
 * under a name of its own first. */
- (double)progress
{
  if (_totalBytes == 0)
    return 0.0;
  NSFileManager *fm = [NSFileManager defaultManager];
  unsigned long long written = 0;
  for (NSString *name in [fm contentsOfDirectoryAtPath: _workingPath
                                                 error: NULL])
    written += [[fm attributesOfItemAtPath:
      [_workingPath stringByAppendingPathComponent: name] error: NULL]
        fileSize];
  return MIN((double)written / _totalBytes, 1.0);
}

- (void)waitUntilFinished
{
  if (!_started)
    return;
  [_finished lockWhenCondition: YES];
  [_finished unlock];
}

- (void)workerMain
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  /* What goes in, and beside its destination what comes out. */
  NSString *stage = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [@"VideoEdit-" stringByAppendingString:
      [[NSProcessInfo processInfo] globallyUniqueString]]];

  NSError *error = [self missingMediaError];
  if (error == nil)
    error = [self archiveFrom: stage working: _workingPath];
  [fm removeItemAtPath: stage error: NULL];
  [fm removeItemAtPath: _workingPath error: NULL];
  [_finished lock];
  [_finished unlockWithCondition: YES];

  [self performSelectorOnMainThread: @selector(finishWithError:)
                         withObject: error
                      waitUntilDone: NO];
  [pool release];
}

- (NSError *)missingMediaError
{
  NSMutableArray<NSString *> *missing = [NSMutableArray array];
  for (NSString *path in [_files allValues])
    if (![[NSFileManager defaultManager] isReadableFileAtPath: path])
      [missing addObject: path];
  if ([missing count] == 0)
    return nil;

  [missing sortUsingSelector: @selector(localizedCaseInsensitiveCompare:)];
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (NSString *path in missing)
    if ([names count] < kNamedFiles)
      [names addObject: [path lastPathComponent]];
  if ([missing count] > kNamedFiles)
    [names addObject: [NSString stringWithFormat: _(@"and %lu more"),
                       (unsigned long)([missing count] - kNamedFiles)]];
  /* A list, with what to do about it below. */
  [names insertObject: _(@"These files cannot be found:") atIndex: 0];
  [names addObject:
    _(@"Open the project again to show where they are now, or remove them "
      @"from the library if the film does not need them.")];
  return ArchiveError(VEArchiveErrorMissingMedia,
    [names componentsJoinedByString: @"\n"],
    [missing componentsJoinedByString: @"\n"]);
}

/* nil when the archive is in its place. */
- (NSError *)archiveFrom:(NSString *)stage working:(NSString *)working
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSError *cause = nil;

  NSString *zip = [VEToolLocator pathOfExecutable: @"zip"];
  if (zip == nil)
    return ArchiveError(VEArchiveErrorFailed,
                        _(@"zip command not found."), nil);
  if (![fm createDirectoryAtPath: working withIntermediateDirectories: NO
                      attributes: nil error: &cause])
    return ArchiveError(VEArchiveErrorFailed,
      _(@"Files cannot be changed in this folder. Choose another one."),
      [cause localizedDescription]);

  cause = [self checkRoomIn: working];
  if (cause != nil)
    return cause;

  NSString *folder = [stage stringByAppendingPathComponent: _projectName];
  if (![self fillFolder: folder error: &cause])
    return ArchiveError(VEArchiveErrorFailed,
      _(@"The files could not be prepared."), [cause localizedDescription]);

  NSString *result = [working stringByAppendingPathComponent: @"film.zip"];
  NSPipe *output = [NSPipe pipe];
  [_lock lock];
  if (!_cancelled)
    {
      _zipTask = [NSTask new];
      [_zipTask setLaunchPath: zip];
      [_zipTask setCurrentDirectoryPath: stage];
      /* Films and photos do not get any smaller, so they are only stored;
       * links are followed. */
      [_zipTask setArguments:
        @[ @"-q", @"-r", @"-0", result,
           [@"./" stringByAppendingString: _projectName] ]];
      [_zipTask setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
      /* One pipe for both, so that neither can fill up unread. */
      [_zipTask setStandardOutput: output];
      [_zipTask setStandardError: output];
      [_zipTask launchRegistered];
    }
  [_lock unlock];

  NSString *complaint = nil;
  if (_zipTask != nil)
    {
      NSData *said = [[output fileHandleForReading] readDataToEndOfFile];
      [_zipTask waitUntilExit];
      complaint = [[[NSString alloc] initWithData: said
                                         encoding: NSUTF8StringEncoding]
                     autorelease];
    }
  if ([self isCancelled])
    return ArchiveError(VEArchiveErrorCancelled, _(@"Archive cancelled."), nil);
  if ([_zipTask terminationStatus] == kZipCouldNotWrite)
    return ArchiveError(VEArchiveErrorDiskFull,
                        _(@"There is no room left on the disk."), complaint);
  if ([_zipTask terminationStatus] != 0)
    return ArchiveError(VEArchiveErrorFailed, _(@"zip command failed."),
                        complaint);

  if (rename([result fileSystemRepresentation],
             [[_archiveURL path] fileSystemRepresentation]) != 0)
    return ArchiveError(VEArchiveErrorFailed,
      _(@"Could not move archive to final location."),
      [NSString stringWithUTF8String: strerror(errno)]);
  return nil;
}

/* Nothing is packed for half an hour only to fail at the end. */
- (NSError *)checkRoomIn:(NSString *)folder
{
  NSFileManager *fm = [NSFileManager defaultManager];
  unsigned long long free =
    [[fm attributesOfFileSystemForPath: folder error: NULL]
      [NSFileSystemFreeSize] unsignedLongLongValue];
  if (_totalBytes <= free)
    return nil;
  return ArchiveError(VEArchiveErrorDiskFull,
    [VENumberText stringWithFormat:
      _(@"The archive needs %.1f GB, but only %.1f GB are free on this "
        @"disk."), _totalBytes / 1e9, free / 1e9], nil);
}

/* The project and links to its files: they are read where they are, so no
 * second copy of the whole film is needed. */
- (BOOL)fillFolder:(NSString *)folder error:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm createDirectoryAtPath:
             [folder stringByAppendingPathComponent: VEProjectMediaFolder]
     withIntermediateDirectories: YES attributes: nil error: error])
    return NO;
  for (NSString *name in _files)
    if (symlink([[_files[name] stringByStandardizingPath]
                  fileSystemRepresentation],
                [[folder stringByAppendingPathComponent: name]
                  fileSystemRepresentation]) != 0)
      {
        *error = [NSError errorWithDomain: NSPOSIXErrorDomain code: errno
                                 userInfo:
          @{ NSLocalizedDescriptionKey:
               [NSString stringWithUTF8String: strerror(errno)] }];
        return NO;
      }
  NSString *project = [[folder stringByAppendingPathComponent: _projectName]
                        stringByAppendingPathExtension: @"veproject"];
  NSData *data = [NSPropertyListSerialization
    dataWithPropertyList: _plist format: NSPropertyListXMLFormat_v1_0
                 options: 0 error: error];
  return data != nil && [data writeToFile: project
                                  options: NSDataWritingAtomic error: error];
}

- (void)finishWithError:(NSError *)error
{
  /* The handler usually holds the writer; let go of it here, or neither
   * would ever be freed. */
  void (^handler)(NSURL *, NSError *) = [_completionHandler retain];
  self.completionHandler = nil;
  if (handler != nil)
    handler(_archiveURL, error);
  [handler release];
}

@end

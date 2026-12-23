/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SRPrivate.h"

#include <curl/curl.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <unistd.h>

/* How often a connection that breaks is taken up again while something still
 * arrives in between. */
static const int kAttempts = 5;
static const NSTimeInterval kSecondsBetweenReports = 0.2;

/* The work, on a thread of its own, which keeps it alive. The download is
 * its owner's; it is not retained and only used on the owner's thread. */
@interface SRTransfer : NSObject
{
@public
  SRDownload *_download;
  id<SRDownloadDelegate> _delegate;
@private
  SRModel *_model;
  NSThread *_owner;
  NSString *_address, *_path, *_part;
  int _file;
  unsigned long long _have, _told;
  NSTimeInterval _reported;
  volatile BOOL _cancelled;
  BOOL _ended;
}
- (instancetype)initWithModel:(SRModel *)model;
- (void)cancel;
- (void)run;
@end

static void SRStartCurl(void)
{
  curl_global_init(CURL_GLOBAL_DEFAULT);
}

/* The files of transfers that were cancelled and are not at their end yet;
 * curl looks only now and then whether it should stop. */
static NSCountedSet *gStopping = nil;

@implementation SRTransfer

- (instancetype)initWithModel:(SRModel *)model
{
  self = [super init];
  if (self != nil)
    {
      static pthread_once_t once = PTHREAD_ONCE_INIT;
      pthread_once(&once, SRStartCurl);
      _model = [model retain];
      _owner = [[NSThread currentThread] retain];
      _address = [[model.address absoluteString] copy];
      _path = [model.destination copy];
      _part = [[_path stringByAppendingPathExtension: @"part"] copy];
      _file = -1;
    }
  return self;
}

- (void)dealloc
{
  [_model release];
  [_owner release];
  [_address release];
  [_path release];
  [_part release];
  [super dealloc];
}

- (void)cancel
{
  @synchronized ([SRTransfer class])
    {
      if (_cancelled)
        return;
      _cancelled = YES;
      if (_ended)
        return;
      if (gStopping == nil)
        gStopping = [NSCountedSet new];
      [gStopping addObject: _part];
    }
}

/* Whether another one of this program is about to let go of the file. */
- (BOOL)isStopping
{
  @synchronized ([SRTransfer class])
    {
      return [gStopping countForObject: _part] > (_cancelled ? 1u : 0u);
    }
}

- (void)end
{
  if (_file >= 0)
    close(_file);
  @synchronized ([SRTransfer class])
    {
      _ended = YES;
      if (_cancelled)
        [gStopping removeObject: _part];
    }
}

#pragma mark On the thread of the owner

- (void)tellProgress:(NSNumber *)bytes
{
  if (!_cancelled && [_delegate respondsToSelector:
                        @selector(download:didAdvanceTo:of:)])
    [_delegate download: _download
           didAdvanceTo: [bytes unsignedLongLongValue] of: _model.size];
}

- (void)tellEnd:(NSArray *)error
{
  id<SRDownloadDelegate> delegate = _delegate;
  SRDownload *download = [[_download retain] autorelease];
  _delegate = nil;
  if ([delegate respondsToSelector: @selector(downloadDidFinish:error:)])
    [delegate downloadDidFinish: download error: [error lastObject]];
}

#pragma mark On its own thread

- (void)report
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  if (_have < _model.size && now - _reported < kSecondsBetweenReports)
    return;
  _reported = now;
  _told = _have;
  [self performSelector: @selector(tellProgress:) onThread: _owner
             withObject: @(_have) waitUntilDone: NO modes: SRRunLoopModes()];
}

static size_t SRReceive(char *bytes, size_t size, size_t count, void *context)
{
  SRTransfer *self = context;
  size_t all = size * count, written = 0;
  /* More than the model has is an answer of somebody else. */
  if (self->_have + all > self->_model.size)
    return 0;
  while (written < all)
    {
      ssize_t n = write(self->_file, bytes + written, all - written);
      if (n < 0 && errno == EINTR)
        continue;
      if (n <= 0)
        return 0;
      written += n;
    }
  self->_have += all;
  @autoreleasepool { [self report]; }
  return all;
}

static int SRLook(void *context, curl_off_t all, curl_off_t now,
                  curl_off_t up, curl_off_t upNow)
{
  (void)all; (void)now; (void)up; (void)upNow;
  SRTransfer *self = context;
  /* What came right after the last report, when nothing follows it. */
  if (self->_told != self->_have)
    @autoreleasepool { [self report]; }
  return self->_cancelled;
}

- (NSError *)downloadError:(NSString *)detail
{
  return SRMakeError(SRErrorDownload,
                     @"The speech model could not be downloaded.", detail);
}

- (NSError *)errorOfDisk:(int)number
{
  if (number == ENOSPC || number == EDQUOT)
    return SRMakeError(SRErrorNoSpace,
      @"There is not enough space for the speech model.", _path);
  return [self downloadError:
    [NSString stringWithFormat: @"%@: %s", _part, strerror(number)]];
}

- (NSError *)cancelledError
{
  return SRMakeError(SRErrorCancelled, @"The download was cancelled.", nil);
}

- (NSError *)startOver
{
  if (ftruncate(_file, 0) != 0 || lseek(_file, 0, SEEK_SET) < 0)
    return [self errorOfDisk: errno];
  _have = 0;
  return nil;
}

- (NSError *)fetch
{
  CURL *curl = curl_easy_init();
  if (curl == NULL)
    return [self downloadError: @"libcurl does not start"];
  char message[CURL_ERROR_SIZE] = "";
  curl_easy_setopt(curl, CURLOPT_URL, [_address UTF8String]);
  curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
  curl_easy_setopt(curl, CURLOPT_FAILONERROR, 1L);
  curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1L);
  curl_easy_setopt(curl, CURLOPT_USERAGENT, "SpeechRecognition/1");
  curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 30L);
  /* Nothing at all for a minute */
  curl_easy_setopt(curl, CURLOPT_LOW_SPEED_LIMIT, 1L);
  curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, 60L);
  curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, message);
  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, SRReceive);
  curl_easy_setopt(curl, CURLOPT_WRITEDATA, self);
  curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
  curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, SRLook);
  curl_easy_setopt(curl, CURLOPT_XFERINFODATA, self);

  NSError *error = nil;
  int left = kAttempts;
  while (error == nil && _have < _model.size)
    {
      unsigned long long before = _have;
      curl_easy_setopt(curl, CURLOPT_RESUME_FROM_LARGE, (curl_off_t)_have);
      errno = 0;
      CURLcode code = curl_easy_perform(curl);
      int number = errno;
      if (_cancelled)
        error = [self cancelledError];
      else if (code == CURLE_RANGE_ERROR)
        error = [self startOver];
      else if (code == CURLE_WRITE_ERROR)
        error = number != 0 ? [self errorOfDisk: number]
          : [self downloadError: @"The answer is longer than the model"];
      else if (code == CURLE_OK && _have < _model.size)
        error = [self downloadError: @"The answer is shorter than the model"];
      else if (code == CURLE_HTTP_RETURNED_ERROR)
        error = [self downloadError: @(message)];
      else if (code != CURLE_OK)
        {
          if (_have > before)
            left = kAttempts;
          if (--left == 0 || _have == 0)
            error = [self downloadError: message[0] != '\0' ? @(message)
                                          : @(curl_easy_strerror(code))];
          else
            sleep(1);
        }
    }
  curl_easy_cleanup(curl);
  return error;
}

- (NSError *)load
{
  if ([_model isInstalled])
    return nil;
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *folder = [_path stringByDeletingLastPathComponent];
  NSError *error = nil;
  if (![files createDirectoryAtPath: folder withIntermediateDirectories: YES
                         attributes: nil error: &error])
    return [self downloadError: [error localizedDescription]];

  _file = open([_part fileSystemRepresentation],
               O_RDWR | O_CREAT | O_CLOEXEC, 0644);
  if (_file < 0)
    return [self errorOfDisk: errno];
  /* Asked before the lock is tried: it is let go of first. */
  BOOL stopping = [self isStopping];
  while (flock(_file, LOCK_EX | LOCK_NB) != 0)
    {
      if (_cancelled)
        return [self cancelledError];
      if (stopping)
        {
          usleep(50000);
          stopping = [self isStopping];
          continue;
        }
      return SRMakeError(SRErrorDownload,
        @"The speech model is already being downloaded.", _part);
    }
  off_t end = lseek(_file, 0, SEEK_END);
  _have = end > 0 ? end : 0;
  if (_have > _model.size && (error = [self startOver]) != nil)
    return error;

  NSNumber *space = [files attributesOfFileSystemForPath: folder
                             error: NULL][NSFileSystemFreeSize];
  if (space != nil
      && [space unsignedLongLongValue] < _model.size - _have)
    return [self errorOfDisk: ENOSPC];

  [self report];
  if ((error = [self fetch]) != nil)
    return error;
  if (fsync(_file) != 0)
    return [self errorOfDisk: errno];
  NSString *checksum = SRChecksumOfFile(_part, &_cancelled);
  if (_cancelled)
    return [self cancelledError];
  if (![checksum isEqualToString: _model.checksum])
    {
      unlink([_part fileSystemRepresentation]);
      return SRMakeError(SRErrorDownload,
        @"The speech model arrived damaged. Please download it again.",
        checksum);
    }
  if (rename([_part fileSystemRepresentation],
             [_path fileSystemRepresentation]) != 0)
    return [self errorOfDisk: errno];
  [SRModel noteDownloadedFile: _path];
  return nil;
}

- (void)run
{
  @autoreleasepool
    {
      NSError *error = [self load];
      [self end];
      [self performSelector: @selector(tellEnd:) onThread: _owner
                 withObject: error != nil ? @[ error ] : @[]
              waitUntilDone: NO modes: SRRunLoopModes()];
    }
}

@end

@implementation SRDownload

@synthesize model = _model;

- (instancetype)initWithModel:(SRModel *)model
                     delegate:(id<SRDownloadDelegate>)delegate
{
  self = [super init];
  if (self != nil)
    {
      _model = [model retain];
      SRTransfer *transfer = [[SRTransfer alloc] initWithModel: model];
      transfer->_download = self;
      transfer->_delegate = delegate;
      _transfer = transfer;
      [NSThread detachNewThreadSelector: @selector(run) toTarget: transfer
                             withObject: nil];
    }
  return self;
}

- (void)dealloc
{
  SRTransfer *transfer = _transfer;
  transfer->_download = nil;
  transfer->_delegate = nil;
  [transfer release];
  [_model release];
  [super dealloc];
}

- (id<SRDownloadDelegate>)delegate
{
  return ((SRTransfer *)_transfer)->_delegate;
}

- (void)setDelegate:(id<SRDownloadDelegate>)delegate
{
  ((SRTransfer *)_transfer)->_delegate = delegate;
}

- (void)cancel
{
  [(SRTransfer *)_transfer cancel];
}

@end

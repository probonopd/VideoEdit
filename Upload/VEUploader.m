/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploader.h"
#import "VEUploadAccount.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#import "VEUploadHTTP.h"
#import "VEUploadMetadata.h"
#import "VEUploadStore.h"
#include <math.h>

static NSString * const kJobFile = @"upload.plist";
static const unsigned long long kLargestFilm = 256ULL << 30;
static const unsigned long long kPieceUnit = 256 * 1024;
/* YouTube does not say how long a session lives. */
static const NSTimeInterval kLongestSession = 7 * 24 * 3600.0;
static const NSUInteger kLargestCaptions = 20 * 1024 * 1024;

@implementation VEUploadJob

- (void)dealloc
{
  [_path release];
  [_modified release];
  [_metadata release];
  [_thumbnailPath release];
  [_captionsPath release];
  [_captionsLanguage release];
  [_sessionURL release];
  [_sessionOpened release];
  [_videoID release];
  [super dealloc];
}

+ (instancetype)jobWithFile:(NSString *)path
                   metadata:(VEUploadMetadata *)metadata
{
  NSDictionary *attributes =
    [[NSFileManager defaultManager] attributesOfItemAtPath: path error: NULL];
  if (attributes == nil)
    return nil;
  VEUploadJob *job = [[[self alloc] init] autorelease];
  job.path = path;
  job.size = [attributes fileSize];
  job.modified = [attributes fileModificationDate];
  job.metadata = [[metadata copy] autorelease];
  return job;
}

+ (instancetype)pendingJobInStore:(VEUploadStore *)store
{
  NSDictionary *plist = [store plistNamed: kJobFile];
  if (![[plist objectForKey: @"path"] isKindOfClass: [NSString class]]
      || ![[plist objectForKey: @"metadata"]
            isKindOfClass: [NSDictionary class]])
    return nil;
  VEUploadJob *job = [[[self alloc] init] autorelease];
  job.path = [plist objectForKey: @"path"];
  job.size = [[plist objectForKey: @"size"] unsignedLongLongValue];
  job.modified = [plist objectForKey: @"modified"];
  job.metadata =
    [VEUploadMetadata metadataWithPlist: [plist objectForKey: @"metadata"]];
  job.thumbnailPath = [plist objectForKey: @"thumbnail"];
  job.captionsPath = [plist objectForKey: @"captions"];
  job.captionsLanguage = [plist objectForKey: @"captionsLanguage"];
  job.removesFileWhenDone = [[plist objectForKey: @"removesFile"] boolValue];
  job.sessionURL = [plist objectForKey: @"session"];
  job.sessionOpened = [plist objectForKey: @"sessionOpened"];
  job.videoID = [plist objectForKey: @"video"];
  return job;
}

- (BOOL)saveInStore:(VEUploadStore *)store error:(NSError **)error
{
  NSMutableDictionary *plist = [NSMutableDictionary dictionary];
  [plist setObject: _path forKey: @"path"];
  [plist setObject: [NSNumber numberWithUnsignedLongLong: _size]
            forKey: @"size"];
  [plist setObject: _modified forKey: @"modified"];
  [plist setObject: [_metadata plist] forKey: @"metadata"];
  [plist setObject: [NSNumber numberWithBool: _removesFileWhenDone]
            forKey: @"removesFile"];
  NSDictionary *optional = @{ @"thumbnail": _thumbnailPath ?: [NSNull null],
    @"captions": _captionsPath ?: [NSNull null],
    @"captionsLanguage": _captionsLanguage ?: [NSNull null],
    @"session": _sessionURL ?: [NSNull null],
    @"sessionOpened": _sessionOpened ?: [NSNull null],
    @"video": _videoID ?: [NSNull null] };
  for (NSString *key in optional)
    if ([optional objectForKey: key] != [NSNull null])
      [plist setObject: [optional objectForKey: key] forKey: key];
  return [store writePlist: plist named: kJobFile error: error];
}

- (void)discardFromStore:(VEUploadStore *)store
{
  NSFileManager *manager = [NSFileManager defaultManager];
  [store removeFileNamed: kJobFile];
  if (_removesFileWhenDone)
    [manager removeItemAtPath: _path error: NULL];
  /* These were only ever made for the upload, inside the store. */
  for (NSString *path in @[ _thumbnailPath ?: @"", _captionsPath ?: @"" ])
    if ([path hasPrefix: [store.directory stringByAppendingString: @"/"]])
      [manager removeItemAtPath: path error: NULL];
}

- (NSError *)problemWithFile
{
  NSDictionary *attributes =
    [[NSFileManager defaultManager] attributesOfItemAtPath: _path error: NULL];
  if (attributes == nil || [attributes fileSize] == 0)
    return VEUploadMakeError(VEUploadErrorFileMissing, nil);
  if ([attributes fileSize] != _size
      || fabs([[attributes fileModificationDate]
                timeIntervalSinceDate: _modified]) > 1.0)
    return VEUploadMakeError(VEUploadErrorFileChanged, nil);
  if (_size > kLargestFilm)
    return VEUploadMakeError(VEUploadErrorFileTooLarge, nil);
  return nil;
}

@end

@implementation VEUploadResult

- (void)dealloc
{
  [_videoID release];
  [_link release];
  [_privacyStatus release];
  [_warnings release];
  [super dealloc];
}

@end

@implementation VEUploader
{
  VEUploadJob *_job;
  VEUploadAccount *_account;
  VEUploadStore *_store;
  VEUploadHTTP *_http;
  NSLock *_lock;
  VEUploaderPhase _phase;
  unsigned long long _confirmed;
  unsigned long long _flying;
  NSError *_waitingFor;
  BOOL _running;
  BOOL _started;
  /* For the speed: when and how much, a few seconds apart. */
  NSMutableArray *_samples;
  NSTimeInterval _lastNotice;
  NSString *_privacy;
}

- (instancetype)initWithJob:(VEUploadJob *)job
                    account:(VEUploadAccount *)account
                      store:(VEUploadStore *)store
{
  self = [super init];
  if (self != nil)
    {
      _job = [job retain];
      _account = [account retain];
      _store = [store retain];
      _http = [[VEUploadHTTP alloc] initWithEndpoints: account.endpoints];
      _lock = [[NSLock alloc] init];
      _samples = [[NSMutableArray alloc] init];
      _pieceSize = 8 * 1024 * 1024;
      _pauseScale = 1.0;
    }
  return self;
}

- (void)dealloc
{
  [_job release];
  [_account release];
  [_store release];
  [_http release];
  [_lock release];
  [_samples release];
  [_waitingFor release];
  [_privacy release];
  [_changeHandler release];
  [_completionHandler release];
  [super dealloc];
}

#pragma mark - What the window reads

- (VEUploaderPhase)phase
{
  [_lock lock];
  VEUploaderPhase phase = _phase;
  [_lock unlock];
  return phase;
}

- (unsigned long long)bytesSent
{
  [_lock lock];
  unsigned long long sent = _confirmed + _flying;
  [_lock unlock];
  return sent > _job.size ? _job.size : sent;
}

- (unsigned long long)bytesTotal
{
  return _job.size;
}

- (NSError *)waitingFor
{
  [_lock lock];
  NSError *error = [[_waitingFor retain] autorelease];
  [_lock unlock];
  return error;
}

- (BOOL)isRunning
{
  [_lock lock];
  BOOL running = _running;
  [_lock unlock];
  return running;
}

- (NSTimeInterval)secondsRemaining
{
  NSTimeInterval remaining = -1.0;
  [_lock lock];
  if (_phase == VEUploaderPhaseSending && [_samples count] >= 2)
    {
      NSArray *first = [_samples objectAtIndex: 0];
      NSArray *last = [_samples lastObject];
      double seconds = [[last objectAtIndex: 0] doubleValue]
        - [[first objectAtIndex: 0] doubleValue];
      double bytes = [[last objectAtIndex: 1] doubleValue]
        - [[first objectAtIndex: 1] doubleValue];
      if (seconds >= 3.0 && bytes > 0.0)
        remaining = ((double)_job.size - [[last objectAtIndex: 1] doubleValue])
          / (bytes / seconds);
    }
  [_lock unlock];
  return remaining;
}

/* On the upload's thread. */
- (void)noteChange:(BOOL)now
{
  NSTimeInterval time = [NSDate timeIntervalSinceReferenceDate];
  [_lock lock];
  BOOL due = now || time - _lastNotice >= 0.25;
  if (due)
    _lastNotice = time;
  if (_phase == VEUploaderPhaseSending)
    {
      /* A sample each second, the last half minute of them. */
      if ([_samples count] == 0
          || time - [[[_samples lastObject] objectAtIndex: 0] doubleValue] >= 1.0)
        [_samples addObject: @[ [NSNumber numberWithDouble: time],
          [NSNumber numberWithUnsignedLongLong: _confirmed + _flying] ]];
      while ([_samples count] > 30)
        [_samples removeObjectAtIndex: 0];
    }
  else
    [_samples removeAllObjects];
  [_lock unlock];
  if (due)
    VEUploadOnMain(^{
      if (self.changeHandler != nil)
        self.changeHandler();
    });
}

- (void)enter:(VEUploaderPhase)phase
{
  [_lock lock];
  _phase = phase;
  if (phase != VEUploaderPhaseWaiting)
    {
      [_waitingFor release];
      _waitingFor = nil;
    }
  [_lock unlock];
  [self noteChange: YES];
}

#pragma mark - Start and end

- (void)start
{
  if (_completionHandler == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"an upload nobody hears the end of"];
  if (_pieceSize == 0 || _pieceSize % kPieceUnit != 0)
    [NSException raise: NSInvalidArgumentException
                format: @"pieces are multiples of 256 KiB"];
  [_lock lock];
  BOOL again = _started;
  _started = YES;
  _running = YES;
  [_lock unlock];
  if (again)
    return;
  [NSThread detachNewThreadSelector: @selector(run)
                           toTarget: self
                         withObject: nil];
}

- (void)cancel
{
  [_http cancel];
}

- (void)run
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSError *error = nil;
  VEUploadResult *result = [self upload: &error];
  /* Errors on the way that were waited out do not count at the end. */
  if (result != nil)
    error = nil;
  else if ([_http isCancelled])
    error = VEUploadMakeError(VEUploadErrorCancelled, nil);
  /* Finished or given up by the user: nothing to go on with. */
  if (result != nil || [error code] == VEUploadErrorCancelled)
    [_job discardFromStore: _store];
  [_lock lock];
  _running = NO;
  _phase = VEUploaderPhaseOver;
  [_lock unlock];
  VEUploadOnMain(^{
    self.completionHandler(result, error);
  });
  [pool release];
}

#pragma mark - Waiting

/* Sleeps before the next try: 1, 2, 4 ... 64 seconds, or what the answer
 * asked for. NO when the upload was cancelled meanwhile. */
- (BOOL)pauseAfter:(NSError *)error attempt:(int)attempt retryAfter:(double)asked
{
  [_lock lock];
  _phase = VEUploaderPhaseWaiting;
  [_waitingFor release];
  _waitingFor = [error retain];
  _flying = 0;
  [_lock unlock];
  [self noteChange: YES];

  double seconds = pow(2.0, attempt < 6 ? attempt : 6);
  /* Not all at the same moment after an outage. */
  seconds += (double)arc4random_uniform(1000) / 1000.0;
  if (asked > seconds)
    seconds = asked < 600.0 ? asked : 600.0;
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds * _pauseScale];
  while ([end timeIntervalSinceNow] > 0.0)
    {
      if ([_http isCancelled])
        return NO;
      [NSThread sleepForTimeInterval: 0.05];
    }
  return ![_http isCancelled];
}

static BOOL IsBusy(NSInteger status)
{
  return status == 500 || status == 502 || status == 503 || status == 504;
}

static NSError *ErrorOf(VEUploadResponse *response)
{
  return VEUploadErrorForAnswer(response.status, response.body,
                                [response.headers objectForKey: @"date"]);
}

/* Sends a request until an answer comes that is not "try again": a lost
 * connection and a busy service are waited out for as long as the user
 * lets it. Nil with an error when cancelled or refused for good. */
- (VEUploadResponse *)insist:(VEUploadRequest *(^)(void))make
                       error:(NSError **)error
{
  for (int attempt = 0; ; attempt++)
    {
      VEUploadResponse *response = [_account sendAuthorized: make()
                                                       with: _http
                                                      error: error];
      if (response != nil && !IsBusy(response.status))
        return response;
      if (response != nil)
        *error = ErrorOf(response);
      if (!VEUploadErrorIsTemporary(*error))
        return nil;
      if (![self pauseAfter: *error
                    attempt: attempt
                 retryAfter: [[response.headers objectForKey: @"retry-after"]
                               doubleValue]])
        {
          *error = VEUploadMakeError(VEUploadErrorCancelled, nil);
          return nil;
        }
    }
}

#pragma mark - The film

- (NSString *)typeOfFile
{
  NSDictionary *types = @{ @"mp4": @"video/mp4", @"m4v": @"video/mp4",
    @"mov": @"video/quicktime", @"mkv": @"video/x-matroska",
    @"webm": @"video/webm", @"avi": @"video/x-msvideo" };
  return [types objectForKey: [[_job.path pathExtension] lowercaseString]]
    ?: @"application/octet-stream";
}

- (BOOL)openSession:(NSError **)error
{
  [self enter: VEUploaderPhaseStarting];
  NSString *url = [_account.endpoints.uploadBase stringByAppendingString:
    @"/videos?uploadType=resumable&part=snippet%2Cstatus"];
  VEUploadResponse *response = [self insist: ^{
    VEUploadRequest *request = [VEUploadRequest requestWithMethod: @"POST"
                                                              URL: url];
    [request setJSONBody: [_job.metadata videoResource]];
    [request.headers setObject: [NSString stringWithFormat: @"%llu", _job.size]
                        forKey: @"X-Upload-Content-Length"];
    [request.headers setObject: [self typeOfFile]
                        forKey: @"X-Upload-Content-Type"];
    return request;
  } error: error];
  if (response == nil)
    return NO;
  if (response.status != 200)
    {
      *error = ErrorOf(response);
      return NO;
    }
  NSString *session = [response.headers objectForKey: @"location"];
  /* The token goes wherever this points, so it must be Google's. */
  if ([session length] == 0 || ![_account.endpoints allowsURL: session])
    {
      *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
                                 @"no session address of Google");
      return NO;
    }
  _job.sessionURL = session;
  _job.sessionOpened = [NSDate date];
  return [_job saveInStore: _store error: error];
}

/* The answer to a piece or to the question how far it got: sets the
 * offset on 308 and the video on 200 and 201. */
- (BOOL)read:(VEUploadResponse *)response
      offset:(unsigned long long *)offset
       error:(NSError **)error
{
  if (response.status == 308)
    {
      /* "bytes=0-1048575": that many have arrived. None: nothing has. */
      NSString *range = [response.headers objectForKey: @"range"];
      NSRange dash = range == nil ? NSMakeRange(NSNotFound, 0)
        : [range rangeOfString: @"-" options: NSBackwardsSearch];
      *offset = dash.location == NSNotFound ? 0
        : strtoull([[range substringFromIndex: dash.location + 1] UTF8String],
                   NULL, 10) + 1;
      if (*offset > _job.size)
        {
          *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer, range);
          return NO;
        }
      return YES;
    }
  if (response.status == 200 || response.status == 201)
    {
      NSDictionary *video = [response JSON];
      NSString *videoID = [video objectForKey: @"id"];
      if (![videoID isKindOfClass: [NSString class]] || [videoID length] == 0)
        {
          *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
                                     @"a video without an id");
          return NO;
        }
      id status = [video objectForKey: @"status"];
      if ([status isKindOfClass: [NSDictionary class]]
          && [[status objectForKey: @"privacyStatus"]
               isKindOfClass: [NSString class]])
        _privacy = [[status objectForKey: @"privacyStatus"] copy];
      _job.videoID = videoID;
      *offset = _job.size;
      return YES;
    }
  *error = response.status == 404
    ? VEUploadMakeError(VEUploadErrorSessionExpired, nil) : ErrorOf(response);
  return NO;
}

- (BOOL)askHowFar:(unsigned long long *)offset error:(NSError **)error
{
  VEUploadResponse *response = [self insist: ^{
    VEUploadRequest *request = [VEUploadRequest requestWithMethod: @"PUT"
                                                              URL: _job.sessionURL];
    request.emptyBody = YES;
    [request.headers setObject:
      [NSString stringWithFormat: @"bytes */%llu", _job.size]
                        forKey: @"Content-Range"];
    return request;
  } error: error];
  return response != nil
    && [self read: response offset: offset error: error];
}

/* A session that YouTube does not know any more is begun again from the
 * first byte, but only once in a run: twice means something else is wrong. */
- (BOOL)reopenAfter:(NSError *)problem
              count:(int *)count
              error:(NSError **)error
{
  if ([problem code] != VEUploadErrorSessionExpired || *count > 0)
    {
      *error = problem;
      return NO;
    }
  (*count)++;
  _job.sessionURL = nil;
  return [self openSession: error];
}

- (BOOL)sendFilm:(NSError **)error
{
  unsigned long long offset = 0;
  int reopened = 0;
  NSError *problem = nil;
  if (_job.sessionURL != nil
      && -[_job.sessionOpened timeIntervalSinceNow] > kLongestSession)
    _job.sessionURL = nil;
  if (_job.sessionURL == nil)
    {
      if (![self openSession: error])
        return NO;
    }
  else if (![self askHowFar: &offset error: &problem])
    {
      if (![self reopenAfter: problem count: &reopened error: error])
        return NO;
      offset = 0;
    }

  int attempt = 0;
  while (_job.videoID == nil)
    {
      [_lock lock];
      _confirmed = offset;
      _flying = 0;
      _phase = VEUploaderPhaseSending;
      [_waitingFor release];
      _waitingFor = nil;
      [_lock unlock];
      [self noteChange: YES];

      unsigned long long length = _job.size - offset;
      if (length > _pieceSize)
        length = _pieceSize;
      VEUploadRequest *request =
        [VEUploadRequest requestWithMethod: @"PUT" URL: _job.sessionURL];
      request.bodyFile = _job.path;
      request.bodyOffset = offset;
      request.bodyLength = length;
      request.timeout = 0.0;
      [request.headers setObject: [self typeOfFile] forKey: @"Content-Type"];
      [request.headers setObject: [NSString stringWithFormat:
        @"bytes %llu-%llu/%llu", offset, offset + length - 1, _job.size]
                          forKey: @"Content-Range"];
      __block VEUploader *uploader = self;
      request.progress = ^(unsigned long long sent) {
        [uploader->_lock lock];
        uploader->_flying = sent;
        [uploader->_lock unlock];
        [uploader noteChange: NO];
      };

      problem = nil;
      VEUploadResponse *response = [_account sendAuthorized: request
                                                       with: _http
                                                      error: &problem];
      if (response != nil && !IsBusy(response.status))
        {
          if (![self read: response offset: &offset error: &problem])
            {
              if (![self reopenAfter: problem count: &reopened error: error])
                return NO;
              offset = 0;
              continue;
            }
          attempt = 0;
          if (![_job saveInStore: _store error: error])
            return NO;
          continue;
        }
      if (response != nil)
        problem = ErrorOf(response);

      /* The connection broke or YouTube is busy: wait, ask how much of
       * the piece arrived, go on behind it. */
      if (!VEUploadErrorIsTemporary(problem))
        {
          *error = problem;
          return NO;
        }
      if (![self pauseAfter: problem
                    attempt: attempt++
                 retryAfter: [[response.headers objectForKey: @"retry-after"]
                               doubleValue]])
        {
          *error = VEUploadMakeError(VEUploadErrorCancelled, nil);
          return NO;
        }
      if (![self askHowFar: &offset error: &problem])
        {
          if (![self reopenAfter: problem count: &reopened error: error])
            return NO;
          offset = 0;
        }
    }
  [_lock lock];
  _confirmed = _job.size;
  _flying = 0;
  [_lock unlock];
  return [_job saveInStore: _store error: error];
}

#pragma mark - What goes with it

- (NSError *)sendThumbnail
{
  [self enter: VEUploaderPhaseThumbnail];
  NSDictionary *attributes = [[NSFileManager defaultManager]
    attributesOfItemAtPath: _job.thumbnailPath error: NULL];
  if (attributes == nil)
    return VEUploadMakeError(VEUploadErrorThumbnailRefused,
                             @"the picture is gone");
  NSString *url = [NSString stringWithFormat: @"%@/thumbnails/set?videoId=%@",
    _account.endpoints.uploadBase, [VEUploadHTTP percentEncode: _job.videoID]];
  NSError *error = nil;
  VEUploadResponse *response = [self insist: ^{
    VEUploadRequest *request = [VEUploadRequest requestWithMethod: @"POST"
                                                              URL: url];
    request.bodyFile = _job.thumbnailPath;
    request.bodyLength = [attributes fileSize];
    request.timeout = 300.0;
    [request.headers setObject: @"image/jpeg" forKey: @"Content-Type"];
    return request;
  } error: &error];
  if (response == nil)
    return error;
  if (response.status == 200)
    return nil;
  error = ErrorOf(response);
  return VEUploadMakeError(VEUploadErrorThumbnailRefused,
    [[error userInfo] objectForKey: VEUploadErrorReasonKey]);
}

- (NSError *)sendCaptions
{
  [self enter: VEUploaderPhaseCaptions];
  NSData *file = [NSData dataWithContentsOfFile: _job.captionsPath];
  if (file == nil || [file length] == 0 || [file length] > kLargestCaptions)
    return VEUploadMakeError(VEUploadErrorCaptionsRefused,
                             @"no subtitles, or more than 20 MiB");
  NSDictionary *snippet = @{ @"snippet": @{
    @"videoId": _job.videoID,
    @"language": _job.captionsLanguage ?: @"en",
    @"name": @"" } };
  NSString *boundary = [@"videoedit-" stringByAppendingString:
                          [VEUploadSecrets randomToken]];
  NSMutableData *body = [NSMutableData data];
  [body appendData: [[NSString stringWithFormat:
    @"--%@\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n", boundary]
      dataUsingEncoding: NSASCIIStringEncoding]];
  [body appendData: [NSJSONSerialization dataWithJSONObject: snippet
                                                    options: 0
                                                      error: NULL]];
  [body appendData: [[NSString stringWithFormat:
    @"\r\n--%@\r\nContent-Type: application/octet-stream\r\n\r\n", boundary]
      dataUsingEncoding: NSASCIIStringEncoding]];
  [body appendData: file];
  [body appendData: [[NSString stringWithFormat: @"\r\n--%@--\r\n", boundary]
                      dataUsingEncoding: NSASCIIStringEncoding]];
  NSString *url = [_account.endpoints.uploadBase stringByAppendingString:
    @"/captions?uploadType=multipart&part=snippet"];
  NSError *error = nil;
  VEUploadResponse *response = [self insist: ^{
    VEUploadRequest *request = [VEUploadRequest requestWithMethod: @"POST"
                                                              URL: url];
    request.body = body;
    request.timeout = 300.0;
    [request.headers setObject: [NSString stringWithFormat:
      @"multipart/related; boundary=%@", boundary] forKey: @"Content-Type"];
    return request;
  } error: &error];
  if (response == nil)
    return error;
  if (response.status == 200 || response.status == 201)
    return nil;
  error = ErrorOf(response);
  return VEUploadMakeError(VEUploadErrorCaptionsRefused,
    [[error userInfo] objectForKey: VEUploadErrorReasonKey]);
}

- (VEUploadResult *)upload:(NSError **)error
{
  if (_job.videoID == nil)
    {
      *error = [_job problemWithFile];
      if (*error != nil)
        return nil;
      if (![self sendFilm: error])
        return nil;
    }
  /* The film is up. What follows cannot undo that; what fails is told. */
  NSMutableArray *warnings = [NSMutableArray array];
  if (_job.thumbnailPath != nil)
    {
      NSError *warning = [self sendThumbnail];
      if ([warning code] == VEUploadErrorCancelled)
        warning = nil;
      if (warning != nil)
        [warnings addObject: warning];
    }
  if (_job.captionsPath != nil && ![_http isCancelled])
    {
      NSError *warning = [self sendCaptions];
      if ([warning code] == VEUploadErrorCancelled)
        warning = nil;
      if (warning != nil)
        [warnings addObject: warning];
    }
  VEUploadResult *result = [[[VEUploadResult alloc] init] autorelease];
  result.videoID = _job.videoID;
  result.link = [_account.endpoints.watchBase
                  stringByAppendingString: _job.videoID];
  result.privacyStatus = _privacy;
  result.warnings = warnings;
  return result;
}

#pragma mark - Afterwards

+ (NSDictionary *)stateOfVideo:(NSString *)videoID
                       account:(VEUploadAccount *)account
                          http:(VEUploadHTTP *)http
                         error:(NSError **)error
{
  NSError *ignored = nil;
  if (error == NULL)
    error = &ignored;
  NSString *url = [NSString stringWithFormat:
    @"%@/videos?part=status%%2CprocessingDetails&id=%@",
    account.endpoints.apiBase, [VEUploadHTTP percentEncode: videoID]];
  VEUploadResponse *response =
    [account sendAuthorized: [VEUploadRequest requestWithMethod: @"GET"
                                                            URL: url]
                       with: http
                      error: error];
  if (response == nil)
    return nil;
  if (response.status != 200)
    {
      *error = ErrorOf(response);
      return nil;
    }
  NSArray *items = [[response JSON] objectForKey: @"items"];
  NSMutableDictionary *state = [NSMutableDictionary dictionary];
  if (![items isKindOfClass: [NSArray class]] || [items count] == 0)
    {
      /* Not listed: removed by its owner or by YouTube. */
      [state setObject: @"deleted" forKey: @"uploadStatus"];
      return state;
    }
  NSDictionary *video = [items objectAtIndex: 0];
  id status = [video objectForKey: @"status"];
  id processing = [video objectForKey: @"processingDetails"];
  if ([status isKindOfClass: [NSDictionary class]])
    for (NSString *key in @[ @"uploadStatus", @"privacyStatus",
                             @"failureReason", @"rejectionReason" ])
      if ([[status objectForKey: key] isKindOfClass: [NSString class]])
        [state setObject: [status objectForKey: key] forKey: key];
  if ([processing isKindOfClass: [NSDictionary class]]
      && [[processing objectForKey: @"processingStatus"]
           isKindOfClass: [NSString class]])
    [state setObject: [processing objectForKey: @"processingStatus"]
              forKey: @"processingStatus"];
  return state;
}

+ (NSString *)sentenceForState:(NSDictionary *)state final:(BOOL *)final
{
  NSString *upload = [state objectForKey: @"uploadStatus"];
  NSString *processing = [state objectForKey: @"processingStatus"];
  BOOL ignored = NO;
  if (final == NULL)
    final = &ignored;
  *final = YES;
  if ([upload isEqualToString: @"rejected"])
    {
      NSString *why = [state objectForKey: @"rejectionReason"];
      if ([why isEqualToString: @"duplicate"])
        return UL(@"YouTube has rejected the video: the channel already "
                  @"has the same one.");
      if ([why isEqualToString: @"length"])
        return UL(@"YouTube has rejected the video: it is too long for "
                  @"this channel. Channels that are verified by phone may "
                  @"upload more than 15 minutes.");
      if ([why isEqualToString: @"copyright"]
          || [why isEqualToString: @"claim"]
          || [why isEqualToString: @"trademark"])
        return UL(@"YouTube has rejected the video because of a claim on "
                  @"its content. YouTube Studio says more.");
      return UL(@"YouTube has rejected the video. YouTube Studio says "
                @"why.");
    }
  if ([upload isEqualToString: @"failed"]
      || [processing isEqualToString: @"failed"]
      || [processing isEqualToString: @"terminated"])
    return UL(@"YouTube could not process the video. Export the film "
              @"again as MP4 and upload that.");
  if ([upload isEqualToString: @"deleted"])
    return UL(@"The video is not on YouTube any more.");
  if ([upload isEqualToString: @"processed"]
      || [processing isEqualToString: @"succeeded"])
    return UL(@"YouTube has processed the video. It can be watched.");
  *final = NO;
  return UL(@"YouTube is processing the video. Until it is done, the "
            @"link shows it in low quality or not yet at all.");
}

@end

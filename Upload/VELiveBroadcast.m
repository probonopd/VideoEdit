/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VELiveBroadcast.h"
#import "VELiveSettings.h"
#import "VEUploadAccount.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#import "VEUploadHTTP.h"
#import "VEUploadStore.h"

static NSString * const kLeftFile = @"live-event.plist";

@implementation VELiveEvent
@synthesize broadcastID = _broadcastID;
@synthesize streamID = _streamID;
@synthesize title = _title;
@synthesize target = _target;
@synthesize watchURL = _watchURL;

- (void)dealloc
{
  [_broadcastID release];
  [_streamID release];
  [_title release];
  [_target release];
  [_watchURL release];
  [super dealloc];
}
@end

@implementation VELiveBroadcast
{
  VEUploadAccount *_account;
  VEUploadHTTP *_http;
}

- (instancetype)initWithAccount:(VEUploadAccount *)account
                           http:(VEUploadHTTP *)http
{
  self = [super init];
  if (self != nil)
    {
      _account = [account retain];
      _http = [http retain];
    }
  return self;
}

- (void)dealloc
{
  [_account release];
  [_http release];
  [super dealloc];
}

#pragma mark - What YouTube says no with

static NSError *LiveError(VEUploadErrorCode code, NSString *what,
                          NSString *todo, NSString *detail)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  [info setObject: what forKey: NSLocalizedDescriptionKey];
  [info setObject: todo forKey: NSLocalizedRecoverySuggestionErrorKey];
  if ([detail length] > 0)
    [info setObject: detail forKey: VEUploadErrorReasonKey];
  return [NSError errorWithDomain: VEUploadErrorDomain code: code
                         userInfo: info];
}

+ (NSError *)errorForStatus:(NSInteger)status
                       body:(NSData *)body
                       date:(NSString *)date
{
  NSError *general = VEUploadErrorForAnswer(status, body, date);
  NSString *detail = [[general userInfo] objectForKey: VEUploadErrorReasonKey];
  NSString *reason = @"";
  id json = [body length] > 0
    ? [NSJSONSerialization JSONObjectWithData: body options: 0 error: NULL]
    : nil;
  if ([json isKindOfClass: [NSDictionary class]]
      && [[json objectForKey: @"error"] isKindOfClass: [NSDictionary class]])
    {
      id list = [[json objectForKey: @"error"] objectForKey: @"errors"];
      if ([list isKindOfClass: [NSArray class]] && [list count] > 0
          && [[list objectAtIndex: 0] isKindOfClass: [NSDictionary class]]
          && [[[list objectAtIndex: 0] objectForKey: @"reason"]
               isKindOfClass: [NSString class]])
        reason = [[list objectAtIndex: 0] objectForKey: @"reason"];
    }
  BOOL (^is)(NSString *) = ^BOOL(NSString *name)
    {
      return [reason isEqualToString: name];
    };
  if (is(@"liveStreamingNotEnabled"))
    return LiveError(VEUploadErrorNotAllowed,
      UL(@"This channel is not enabled for live streaming."),
      UL(@"Enable it once in the browser: on youtube.com choose Create > "
         @"Go live and follow the steps. YouTube then takes up to 24 hours "
         @"before the first stream is possible. Nothing was streamed and "
         @"nothing was recorded."), detail);
  if (is(@"livePermissionBlocked"))
    return LiveError(VEUploadErrorNotAllowed,
      UL(@"YouTube does not let this channel stream live at the moment."),
      UL(@"Live streaming is blocked for the channel, for example after a "
         @"warning. YouTube Studio says why and for how long. You can "
         @"still record without streaming."), detail);
  if (is(@"insufficientLivePermissions"))
    return LiveError(VEUploadErrorNotAllowed,
      UL(@"This account may not start live streams for the channel."),
      UL(@"Sign in with the account that owns the channel, or have "
         @"yourself made a manager of it."), detail);
  if (is(@"userBroadcastsExceedLimit")
      || is(@"concurrentBroadcastsExceedLimit")
      || is(@"sharedIngestionBroadcastsExceedLimit"))
    return LiveError(VEUploadErrorChannelLimit,
      UL(@"This channel has too many live streams planned or running."),
      UL(@"End or delete streams in YouTube Studio under Content > Live, "
         @"then try again."), detail);
  if (is(@"userRequestsExceedRateLimit"))
    return LiveError(VEUploadErrorChannelLimit,
      UL(@"YouTube was asked too often in a short time."),
      UL(@"Wait a few minutes, then try again."), detail);
  if ([general code] == VEUploadErrorQuotaUsedUp)
    return LiveError(VEUploadErrorQuotaUsedUp,
      UL(@"Today's requests through this client ID are used up."),
      UL(@"Google allows a client ID a fixed number of requests a day. It "
         @"is available again after midnight Pacific Time. Until then you "
         @"can stream with the Stream Key from YouTube Studio, which needs "
         @"no requests."), detail);
  if (is(@"invalidTitle") || is(@"titleRequired"))
    return LiveError(VEUploadErrorMetadataRefused,
      UL(@"YouTube did not accept the title of the stream."),
      UL(@"A title has up to 100 characters and neither < nor >."), detail);
  if ([general code] == VEUploadErrorPermissionMissing)
    return LiveError(VEUploadErrorPermissionMissing,
      UL(@"The permission to stream live is missing."),
      UL(@"At sign-in not everything was allowed that a live stream "
         @"needs. Sign in again and leave all boxes ticked on Google's "
         @"page."), detail);
  if ([general code] == VEUploadErrorPermissionWithdrawn
      || [general code] == VEUploadErrorClockWrong
      || [general code] == VEUploadErrorChannelMissing
      || [general code] == VEUploadErrorServiceBusy)
    return general;
  /* Whatever else: say that it was refused, and with which words. */
  return LiveError(VEUploadErrorUnexpectedAnswer,
    UL(@"YouTube did not accept the live stream."),
    [NSString stringWithFormat:
      UL(@"YouTube answered: %@. Nothing was streamed. You can record "
         @"without streaming, or stream with the Stream Key from YouTube "
         @"Studio."), [detail length] > 0 ? detail : @"-"], detail);
}

#pragma mark - Requests

/* The answer as a dictionary, or nil with the error. */
- (NSDictionary *)send:(NSString *)method
                  path:(NSString *)path
                  body:(NSDictionary *)body
              allowing:(NSInteger)alsoFine
                 error:(NSError **)error
{
  VEUploadRequest *request = [VEUploadRequest
    requestWithMethod: method
                  URL: [_account.endpoints.apiBase
                         stringByAppendingString: path]];
  request.timeout = 30.0;
  if (body != nil)
    [request setJSONBody: body];
  else if (![method isEqualToString: @"GET"])
    request.emptyBody = YES;
  VEUploadResponse *response = [_account sendAuthorized: request with: _http
                                                  error: error];
  if (response == nil)
    return nil;
  if (response.status == alsoFine || response.status == 204)
    return @{};
  if (response.status != 200)
    {
      if (error)
        *error = [VELiveBroadcast
          errorForStatus: response.status body: response.body
                    date: [response.headers objectForKey: @"date"]];
      return nil;
    }
  NSDictionary *json = [response JSON];
  if (json == nil && error)
    *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
                               @"no JSON in the answer");
  return json;
}

static NSString *StringAt(NSDictionary *json, NSArray *path)
{
  id value = json;
  for (NSString *key in path)
    {
      if (![value isKindOfClass: [NSDictionary class]])
        return nil;
      value = [value objectForKey: key];
    }
  return [value isKindOfClass: [NSString class]] ? value : nil;
}

- (BOOL)addressIsYouTubes:(NSString *)address
{
  if (_account.endpoints.isStandIn)
    return [VELiveTarget problemWithServer: address] == nil;
  if (![address hasPrefix: @"rtmps://"])
    return NO;
  NSString *rest = [address substringFromIndex: 8];
  NSRange slash = [rest rangeOfString: @"/"];
  NSString *host = slash.location == NSNotFound
    ? rest : [rest substringToIndex: slash.location];
  if ([host rangeOfString: @"@"].location != NSNotFound)
    return NO;
  NSRange colon = [host rangeOfString: @":"];
  if (colon.location != NSNotFound)
    host = [host substringToIndex: colon.location];
  return [[host lowercaseString] hasSuffix: @".youtube.com"];
}

- (void)removeStream:(NSString *)streamID
{
  if (streamID != nil)
    [self send: @"DELETE"
          path: [@"/liveStreams?id=" stringByAppendingString:
                  [VEUploadHTTP percentEncode: streamID]]
          body: nil allowing: 404 error: NULL];
}

- (void)removeBroadcast:(NSString *)broadcastID
{
  if (broadcastID != nil)
    [self send: @"DELETE"
          path: [@"/liveBroadcasts?id=" stringByAppendingString:
                  [VEUploadHTTP percentEncode: broadcastID]]
          body: nil allowing: 404 error: NULL];
}

- (VELiveEvent *)createWithTitle:(NSString *)title
                         privacy:(NSString *)privacy
                    madeForKids:(BOOL)madeForKids
                         quality:(VELiveQuality *)quality
                           error:(NSError **)error
{
  NSError *ignored = nil;
  if (error == NULL)
    error = &ignored;
  if (![@[ @"private", @"unlisted", @"public" ] containsObject: privacy])
    [NSException raise: NSInvalidArgumentException
                format: @"no such visibility: %@", privacy];
  NSDictionary *stream = [self send: @"POST"
    path: @"/liveStreams?part=snippet,cdn,contentDetails"
    body: @{ @"snippet": @{ @"title": title },
             @"cdn": @{ @"ingestionType": @"rtmp",
                        @"resolution": [quality resolutionName],
                        @"frameRate": [quality frameRateName] },
             @"contentDetails": @{ @"isReusable": @NO } }
    allowing: 0 error: error];
  if (stream == nil)
    return nil;
  VELiveEvent *event = [[[VELiveEvent alloc] init] autorelease];
  event.title = title;
  event.streamID = StringAt(stream, @[ @"id" ]);
  NSString *address = StringAt(stream, @[ @"cdn", @"ingestionInfo",
                                          @"rtmpsIngestionAddress" ]);
  NSString *key = StringAt(stream, @[ @"cdn", @"ingestionInfo",
                                      @"streamName" ]);
  if (event.streamID == nil || address == nil || key == nil
      || ![self addressIsYouTubes: address]
      || [VELiveTarget problemWithKey: key] != nil)
    {
      [self removeStream: event.streamID];
      *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
        @"liveStreams.insert gave no usable rtmps address and key");
      return nil;
    }
  event.target = [VELiveTarget targetWithServer: address key: key];
  [self writeDown: event];

  NSDateFormatter *format = [[[NSDateFormatter alloc] init] autorelease];
  [format setLocale: [[[NSLocale alloc]
    initWithLocaleIdentifier: @"en_US_POSIX"] autorelease]];
  [format setTimeZone: [NSTimeZone timeZoneForSecondsFromGMT: 0]];
  [format setDateFormat: @"yyyy-MM-dd'T'HH:mm:ss'Z'"];
  NSDictionary *broadcast = [self send: @"POST"
    path: @"/liveBroadcasts?part=snippet,status,contentDetails"
    body: @{ @"snippet": @{ @"title": title, @"scheduledStartTime":
                              [format stringFromDate: [NSDate date]] },
             /* Always said: what YouTube takes when it is left out is
              * not ours to guess. */
             @"status": @{ @"privacyStatus": privacy,
                           @"selfDeclaredMadeForKids": @(madeForKids) },
             @"contentDetails": @{
               @"enableAutoStart": @YES, @"enableAutoStop": @YES,
               @"monitorStream": @{ @"enableMonitorStream": @NO } } }
    allowing: 0 error: error];
  event.broadcastID = StringAt(broadcast, @[ @"id" ]);
  if (broadcast != nil && event.broadcastID == nil)
    *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
                               @"liveBroadcasts.insert gave no id");
  if (event.broadcastID != nil)
    {
      [self writeDown: event];
      /* What the answer says must be what was asked for. A broadcast
       * that is more public than chosen does not stay. */
      NSString *got = StringAt(broadcast, @[ @"status", @"privacyStatus" ]);
      if (![got isEqualToString: privacy])
        {
          [self removeBroadcast: event.broadcastID];
          event.broadcastID = nil;
          *error = LiveError(VEUploadErrorUnexpectedAnswer,
            UL(@"YouTube did not take the visibility that was chosen."),
            UL(@"The stream was removed again before anything was sent. "
               @"Check the channel's settings in YouTube Studio."),
            [NSString stringWithFormat: @"asked for %@, got %@", privacy,
                                        got ?: @"nothing"]);
        }
    }
  NSDictionary *bound = event.broadcastID == nil ? nil
    : [self send: @"POST"
            path: [NSString stringWithFormat:
                    @"/liveBroadcasts/bind?part=id,contentDetails&id=%@"
                    @"&streamId=%@",
                    [VEUploadHTTP percentEncode: event.broadcastID],
                    [VEUploadHTTP percentEncode: event.streamID]]
            body: nil allowing: 0 error: error];
  if (bound == nil)
    {
      /* Nothing of a stream that cannot begin stays on YouTube. */
      [self removeBroadcast: event.broadcastID];
      [self removeStream: event.streamID];
      [VELiveBroadcast forgetEventInStore: _account.store];
      return nil;
    }
  event.watchURL = [NSString stringWithFormat: @"%@%@",
    _account.endpoints.watchBase, event.broadcastID];
  return event;
}

- (NSString *)statusAt:(NSString *)path
                   key:(NSString *)key
                 error:(NSError **)error
{
  NSError *ignored = nil;
  if (error == NULL)
    error = &ignored;
  NSDictionary *answer = [self send: @"GET" path: path body: nil
                           allowing: 0 error: error];
  if (answer == nil)
    return nil;
  NSArray *items = [answer objectForKey: @"items"];
  if (![items isKindOfClass: [NSArray class]] || [items count] == 0)
    return @"gone";
  NSString *status = StringAt([items objectAtIndex: 0], @[ @"status", key ]);
  if (status == nil)
    *error = VEUploadMakeError(VEUploadErrorUnexpectedAnswer,
      [NSString stringWithFormat: @"no status.%@ in the answer", key]);
  return status;
}

- (NSString *)streamStatusOfEvent:(VELiveEvent *)event
                            error:(NSError **)error
{
  return [self statusAt: [@"/liveStreams?part=status&id="
                           stringByAppendingString:
                             [VEUploadHTTP percentEncode: event.streamID]]
                    key: @"streamStatus" error: error];
}

- (NSString *)lifeCycleOfEvent:(VELiveEvent *)event error:(NSError **)error
{
  return [self statusAt: [@"/liveBroadcasts?part=status&id="
                           stringByAppendingString:
                             [VEUploadHTTP percentEncode: event.broadcastID]]
                    key: @"lifeCycleStatus" error: error];
}

- (BOOL)endEvent:(VELiveEvent *)event
         wasLive:(BOOL *)wasLive
           error:(NSError **)error
{
  NSError *ignored = nil;
  BOOL unused = NO;
  if (error == NULL)
    error = &ignored;
  if (wasLive == NULL)
    wasLive = &unused;
  *wasLive = NO;
  BOOL ended = YES;
  if (event.broadcastID != nil)
    {
      NSString *status = [self lifeCycleOfEvent: event error: error];
      if (status == nil)
        return NO;
      *wasLive = [@[ @"live", @"liveStarting", @"complete" ]
                   containsObject: status];
      if ([status isEqualToString: @"live"]
          || [status isEqualToString: @"liveStarting"]
          || [status isEqualToString: @"testing"]
          || [status isEqualToString: @"testStarting"])
        ended = [self send: @"POST"
          path: [NSString stringWithFormat:
            @"/liveBroadcasts/transition?part=id,status"
            @"&broadcastStatus=complete&id=%@",
            [VEUploadHTTP percentEncode: event.broadcastID]]
          body: nil allowing: 0 error: error] != nil;
      else if ([status isEqualToString: @"ready"]
               || [status isEqualToString: @"created"])
        /* It never began: nobody needs an empty planned stream. */
        [self removeBroadcast: event.broadcastID];
    }
  if (ended)
    {
      [self removeStream: event.streamID];
      [VELiveBroadcast forgetEventInStore: _account.store];
    }
  return ended;
}

#pragma mark - What is written down

/* Never the key: only what is needed to end it. */
- (void)writeDown:(VELiveEvent *)event
{
  NSMutableDictionary *plist = [NSMutableDictionary dictionary];
  if (event.streamID != nil)
    [plist setObject: event.streamID forKey: @"stream"];
  if (event.broadcastID != nil)
    [plist setObject: event.broadcastID forKey: @"broadcast"];
  if (event.title != nil)
    [plist setObject: event.title forKey: @"title"];
  [_account.store writePlist: plist named: kLeftFile error: NULL];
}

+ (VELiveEvent *)eventLeftInStore:(VEUploadStore *)store
{
  NSDictionary *plist = [store plistNamed: kLeftFile];
  if ([plist objectForKey: @"stream"] == nil
      && [plist objectForKey: @"broadcast"] == nil)
    return nil;
  VELiveEvent *event = [[[VELiveEvent alloc] init] autorelease];
  event.streamID = [plist objectForKey: @"stream"];
  event.broadcastID = [plist objectForKey: @"broadcast"];
  event.title = [plist objectForKey: @"title"];
  return event;
}

+ (void)forgetEventInStore:(VEUploadStore *)store
{
  [store removeFileNamed: kLeftFile];
}

@end

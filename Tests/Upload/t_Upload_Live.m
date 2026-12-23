/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* YouTube's Live Streaming API as VideoEdit uses it, against standin.py on
 * 127.0.0.1; the real service is never contacted. A broadcast is made
 * private unless told otherwise and with the visibility always said; what
 * YouTube refuses comes back as a sentence and leaves nothing behind on
 * YouTube; what was made is written down without the key, so that it can
 * be ended after a crash. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VELiveBroadcast.h"
#import "VELiveSettings.h"
#import "VEUploadTestServer.h"

static VEUploadTestServer *server;
static VEUploadStore *store;
static VEUploadAccount *account;
static NSString * const kKey = @"key-from-the-api-55aa";

static VELiveBroadcast *Live(void)
{
  return [[[VELiveBroadcast alloc]
    initWithAccount: account
               http: [[[VEUploadHTTP alloc]
                        initWithEndpoints: server.endpoints] autorelease]]
    autorelease];
}

static VELiveEvent *Create(NSString *privacy, NSError **error)
{
  return [Live() createWithTitle: @"A <first> stream" privacy: privacy
                     madeForKids: NO
                         quality: [VELiveQuality qualityWithID: @"720p30-4"]
                           error: error];
}

static NSUInteger Left(NSString *what)
{
  return [[[server state] objectForKey: what] count];
}

static void Fault(NSString *call, NSInteger code, NSString *reason)
{
  NSMutableDictionary *fault = [NSMutableDictionary dictionaryWithObject:
    @(code) forKey: @"code"];
  if (reason != nil)
    [fault setObject: reason forKey: @"reason"];
  [server control: @{ @"faults": @{ call: @[ fault ] } }];
}

static NSString *Words(NSError *error)
{
  return [NSString stringWithFormat: @"%@ %@", [error localizedDescription],
                   [error localizedRecoverySuggestion]];
}

static void Making(void)
{
  NSError *error = nil;
  [server control: @{ @"live_calls": @[] }];
  VELiveEvent *event = Create(@"private", &error);
  PASS(event != nil, "a broadcast is made (%s)",
       error ? [Words(error) UTF8String] : "-");
  NSDictionary *state = [server state];
  NSDictionary *broadcast =
    [[[state objectForKey: @"live_broadcasts"] allValues] firstObject];
  NSDictionary *stream =
    [[[state objectForKey: @"live_streams"] allValues] firstObject];
  PASS_EQUAL([[broadcast objectForKey: @"status"]
               objectForKey: @"privacyStatus"], @"private",
             "private, and said so");
  PASS([[[broadcast objectForKey: @"status"]
          objectForKey: @"selfDeclaredMadeForKids"] isEqual: @NO],
       "with the answer about children");
  NSDictionary *details = [broadcast objectForKey: @"contentDetails"];
  PASS([[details objectForKey: @"enableAutoStart"] boolValue]
       && [[details objectForKey: @"enableAutoStop"] boolValue]
       && [[[details objectForKey: @"monitorStream"]
             objectForKey: @"enableMonitorStream"] isEqual: @NO],
       "it starts and stops with the stream, without a monitor stream");
  NSDictionary *cdn = [stream objectForKey: @"cdn"];
  PASS([[cdn objectForKey: @"ingestionType"] isEqual: @"rtmp"]
       && [[cdn objectForKey: @"resolution"] isEqual: @"720p"]
       && [[cdn objectForKey: @"frameRate"] isEqual: @"30fps"]
       && [[[stream objectForKey: @"contentDetails"]
             objectForKey: @"isReusable"] isEqual: @NO],
       "the stream is RTMP, 720p, 30fps and for this broadcast alone");
  PASS_EQUAL([broadcast objectForKey: @"stream"], event.streamID,
             "the two are bound");
  PASS([event.target.key isEqualToString: kKey]
       && [event.target.server hasPrefix: @"rtmp://127.0.0.1:"]
       && [event.watchURL hasSuffix: event.broadcastID],
       "the address, the key and the page come from the answer");
  NSArray *calls = [state objectForKey: @"live_calls"];
  /* The first may come twice: an access token that is refused is
   * renewed once. */
  PASS([calls count] >= 3
       && [[calls subarrayWithRange: NSMakeRange([calls count] - 3, 3)]
            isEqual: (@[ @"POST liveStreams", @"POST liveBroadcasts",
                         @"POST liveBroadcasts/bind" ])],
       "with three requests (%s)",
       [[calls componentsJoinedByString: @", "] UTF8String]);

  VELiveEvent *left = [VELiveBroadcast eventLeftInStore: store];
  PASS([left.broadcastID isEqual: event.broadcastID]
       && [left.streamID isEqual: event.streamID],
       "what was made is written down");
  NSString *path = [store pathOfFileNamed: @"live-event.plist"];
  NSString *text = [[[NSString alloc] initWithData:
    [NSData dataWithContentsOfFile: path] encoding: NSISOLatin1StringEncoding]
    autorelease];
  PASS(VEUploadTestMode(path) == 0600
       && [text rangeOfString: kKey].location == NSNotFound,
       "for the user alone and without the key");

  PASS_EQUAL([Live() streamStatusOfEvent: event error: NULL], @"ready",
             "the stream waits");
  [server control: @{ @"stream_status": @"active", @"life_cycle": @"live" }];
  PASS_EQUAL([Live() streamStatusOfEvent: event error: NULL], @"active",
             "it is seen when the stream arrives");
  PASS_EQUAL([Live() lifeCycleOfEvent: event error: NULL], @"live",
             "and when the broadcast is live");
  BOOL wasLive = NO;
  PASS([Live() endEvent: event wasLive: &wasLive error: &error] && wasLive,
       "it is ended (%s)", error ? [Words(error) UTF8String] : "-");
  state = [server state];
  PASS_EQUAL([[[[state objectForKey: @"live_broadcasts"] allValues]
                firstObject] objectForKey: @"life"], @"complete",
             "the broadcast is complete on YouTube");
  PASS(Left(@"live_streams") == 0
       && [VELiveBroadcast eventLeftInStore: store] == nil,
       "the stream is removed and nothing is left to end");

  [server control: @{ @"stream_status": @"ready",
                      @"live_broadcasts": @{} }];
  event = Create(@"unlisted", &error);
  PASS([Live() endEvent: event wasLive: &wasLive error: &error] && !wasLive
       && Left(@"live_broadcasts") == 0 && Left(@"live_streams") == 0,
       "a broadcast that never began is removed altogether");
}

static void Refused(NSString *call, NSInteger code, NSString *reason,
                    NSString *words, const char *what)
{
  NSError *error = nil;
  Fault(call, code, reason);
  VELiveEvent *event = Create(@"private", &error);
  NSString *said = Words(error);
  PASS(event == nil && [said rangeOfString: words].location != NSNotFound,
       "%s: %s", what, [said UTF8String]);
  PASS(Left(@"live_broadcasts") == 0 && Left(@"live_streams") == 0
       && [VELiveBroadcast eventLeftInStore: store] == nil,
       "%s: nothing is left on YouTube or to end", what);
}

static void Refusals(void)
{
  Refused(@"live POST liveStreams", 403, @"liveStreamingNotEnabled",
          @"not enabled for live streaming", "a channel without live");
  Refused(@"live POST liveBroadcasts", 403, @"livePermissionBlocked",
          @"does not let this channel stream", "a blocked channel");
  Refused(@"live POST liveStreams", 403, @"quotaExceeded",
          @"Stream Key", "a used up quota");
  Refused(@"live POST liveBroadcasts", 403, @"userBroadcastsExceedLimit",
          @"too many live streams", "too many broadcasts");
  Refused(@"live POST liveBroadcasts", 400, @"invalidTitle",
          @"title", "a refused title");
  Refused(@"live POST liveBroadcasts/bind", 403,
          @"liveBroadcastBindingNotAllowed",
          @"liveBroadcastBindingNotAllowed", "a refused binding");
  Refused(@"live POST liveStreams", 403, @"aReasonNobodyKnowsYet",
          @"aReasonNobodyKnowsYet", "an answer nobody expected");
  Refused(@"live POST liveStreams", 503, nil,
          @"does not answer", "a service that is down");
  Refused(@"live POST liveBroadcasts", 200, nil,
          @"does not understand", "an answer without content");

  NSError *error = nil;
  [server control: @{ @"privacy_override": @"public" }];
  VELiveEvent *event = Create(@"private", &error);
  PASS(event == nil && [Words(error) rangeOfString: @"visibility"].location
       != NSNotFound, "a broadcast that YouTube made more public than "
       "chosen: %s", [Words(error) UTF8String]);
  PASS(Left(@"live_broadcasts") == 0 && Left(@"live_streams") == 0,
       "is removed before anything is sent");
  [server control: @{ @"privacy_override": [NSNull null] }];

  [server control: @{ @"ingest": @{ @"address": @"rtmp://203.0.113.9/live2",
                                    @"key": kKey } }];
  event = Create(@"private", &error);
  PASS(event == nil && Left(@"live_streams") == 0,
       "an address without encryption from the service is not used");
  [server control: @{ @"ingest": @{ @"address": @"rtmp://127.0.0.1:9/live2",
                                    @"key": kKey } }];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Live streaming API")
  server = [VEUploadTestServer startedServer];
  store = VEUploadTestStore();
  VEUploadTestSetClient(@"test-client.apps.googleusercontent.com");
  account = [[VEUploadAccount alloc] initWithEndpoints: server.endpoints
                                                 store: store];
  [server control: @{ @"ingest": @{ @"address": @"rtmp://127.0.0.1:9/live2",
                                    @"key": kKey } }];
  PASS(VEUploadTestSignIn(account, @[]) == nil, "signed in to upload only");
  NSError *error = nil;
  PASS(Create(@"private", &error) == nil
       && [error code] == VEUploadErrorPermissionMissing,
       "without the permission for it no stream is made: %s",
       [Words(error) UTF8String]);
  PASS(VEUploadTestSignIn(account, @[ VEUploadScopeCaptions ]) == nil,
       "signed in with the permission to manage the channel");
  Making();
  Refusals();
  [server stop];
  [[NSFileManager defaultManager] removeItemAtPath: store.directory
                                             error: NULL];
  END_SET("Live streaming API")
  [pool release];
  return 0;
}

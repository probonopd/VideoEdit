/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBuildOptions.h"
#import "VELiveCoordinator.h"
#import "VELiveFeed.h"
#import "VEErrorPanel.h"
#import "VELiveBroadcast.h"
#import "VELivePanel.h"
#import "VELiveSender.h"
#import "VELiveSettings.h"
#import "VEUploadAccount.h"
#import "VEUploadCoordinator.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#import "VEUploadHTTP.h"
#import "VEUploadStore.h"

/* The stream has to run this long before the recording may begin: a key
 * that the server does not know is refused within the first second. */
static const double kHolds = 3.0;

@implementation VELiveReport
@synthesize headline = _headline;
@synthesize text = _text;
@synthesize link = _link;

- (void)dealloc
{
  [_headline release];
  [_text release];
  [_link release];
  [super dealloc];
}
@end

@implementation VELiveCoordinator
{
  VELivePlan *_plan;
  VELiveEvent *_event;
  VELiveFeed *_feed;
  VELiveSender *_sender;
  NSTimer *_timer;
  NSDate *_since;
  NSSize _size;
  int _rate;
  BOOL _hasSound;
  BOOL _active;
  BOOL _connecting;
  BOOL _abandoned;
  BOOL _sawActive;
  BOOL _asking;
  double _lastAsked;
  /* Streams that are still being ended; the next one waits for them,
   * because they use the same pipes and the same key file. */
  int _endings;
  NSTimeInterval _patience;
  void (^_progress)(NSString *);
  void (^_completion)(VELiveFeed *, NSError *);
  VELiveReport *_shown;
  BOOL _showing;
}

@synthesize isActive = _active;
@synthesize sender = _sender;
@synthesize patience = _patience;

+ (instancetype)sharedCoordinator
{
  static VELiveCoordinator *shared = nil;
  if (shared == nil)
    shared = [[VELiveCoordinator alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    _patience = 40.0;
  return self;
}

- (VEUploadCoordinator *)upload
{
  return [VEUploadCoordinator sharedCoordinator];
}

- (VELiveBroadcast *)api
{
  VEUploadCoordinator *upload = [self upload];
  return [[[VELiveBroadcast alloc]
    initWithAccount: upload.account
               http: [[[VEUploadHTTP alloc]
                        initWithEndpoints: upload.endpoints] autorelease]]
    autorelease];
}

#pragma mark - Before the recording

- (void)say:(NSString *)sentence
{
  if (_progress != nil)
    _progress(sentence);
}

- (void)prepareWithPlan:(VELivePlan *)plan
                   size:(NSSize)size
                   rate:(int)framesPerSecond
               hasSound:(BOOL)hasSound
               progress:(void (^)(NSString *))progress
             completion:(void (^)(VELiveFeed *, NSError *))completion
{
  if (_active)
    [NSException raise: NSInternalInconsistencyException
                format: @"a stream is running already"];
  _active = YES;
  _connecting = YES;
  _abandoned = NO;
  _sawActive = NO;
  _plan = [plan retain];
  _size = size;
  _rate = framesPerSecond;
  _hasSound = hasSound;
  _progress = [progress copy];
  _completion = [completion copy];
  [self begin];
}

- (void)begin
{
  if (!_active || _plan == nil)
    return;
  if (_endings > 0)
    {
      [self say: UL(@"Connecting to the server...")];
      [self performSelector: @selector(begin) withObject: nil
                 afterDelay: 0.2
                    inModes: @[ NSDefaultRunLoopMode,
                                NSModalPanelRunLoopMode ]];
      return;
    }
  if (_plan.usesAccount)
    {
      [self say: UL(@"Creating the live stream on YouTube...")];
      [NSThread detachNewThreadSelector: @selector(createEvent:)
                               toTarget: self withObject: _plan];
    }
  else
    [self connectTo: _plan.target];
}

- (NSString *)feedFolder
{
  return [[self upload].store.directory
           stringByAppendingPathComponent: @"live-feed"];
}

/* On the thread that ended a stream. */
- (void)endingIsOver
{
  [[NSFileManager defaultManager] removeItemAtPath: [self feedFolder]
                                             error: NULL];
  VEUploadOnMain(^{
    _endings--;
  });
}

- (void)createEvent:(VELivePlan *)plan
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSError *error = nil;
  VELiveEvent *event = [[self api] createWithTitle: plan.title
                                           privacy: plan.privacy
                                       madeForKids: plan.madeForKids
                                           quality: plan.quality
                                             error: &error];
  VEUploadOnMain(^{
    if (_abandoned || plan != _plan)
      {
        /* Nobody wants it any more. */
        if (event != nil)
          [NSThread detachNewThreadSelector: @selector(endEventQuietly:)
                                   toTarget: self withObject: event];
        return;
      }
    if (event == nil)
      {
        [self failWith: error];
        return;
      }
    _event = [event retain];
    [self connectTo: event.target];
  });
  [pool release];
}

- (void)endEventQuietly:(VELiveEvent *)event
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [[self api] endEvent: event wasLive: NULL error: NULL];
  [pool release];
}

- (void)connectTo:(VELiveTarget *)target
{
  NSError *error = nil;
  VEUploadStore *store = [self upload].store;
  [self say: UL(@"Connecting to the server...")];
  _feed = [[VELiveFeed alloc]
    initWithFolder: [self feedFolder] hasSound: _hasSound];
  if (![store prepare: &error] || ![_feed open: &error])
    {
      [self failWith: VEUploadMakeError(VEUploadErrorStorage,
                                        [error localizedDescription])];
      return;
    }
  /* Black until the film begins: what is on the screen during the
   * countdown is nobody's business. */
  [_feed showStillOfFile: nil size: _size rate: _rate];
  _sender = [[VELiveSender alloc] initWithFeed: _feed quality: _plan.quality
                                        target: target store: store];
  if (![_sender start: &error])
    {
      [self failWith: error];
      return;
    }
  [_since release];
  _since = [[NSDate date] retain];
  _timer = [NSTimer timerWithTimeInterval: 0.2 target: self
                                 selector: @selector(look:) userInfo: nil
                                  repeats: YES];
  for (NSString *mode in @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                            NSEventTrackingRunLoopMode ])
    [[NSRunLoop currentRunLoop] addTimer: _timer forMode: mode];
}

- (NSError *)errorForSender
{
  NSString *what = _sender.hasGivenUp
    ? UL(@"The connection to the server is not secure.")
    : UL(@"The server did not take the stream.");
  NSString *why = _sender.problem
    ?: UL(@"It did not answer in time. Check the Internet connection.");
  NSString *todo = [why stringByAppendingFormat: @" %@",
    UL(@"Nothing was recorded. You can try again, or record without "
       @"streaming.")];
  return [NSError errorWithDomain: VEUploadErrorDomain
                             code: VEUploadErrorNoNetwork
                         userInfo: @{ NSLocalizedDescriptionKey: what,
    NSLocalizedRecoverySuggestionErrorKey: todo }];
}

/* Asks YouTube in the background whether it sees the stream. */
- (void)askWhetherActive
{
  double now = [NSDate timeIntervalSinceReferenceDate];
  if (_event == nil || _sawActive || _asking || now - _lastAsked < 2.0)
    return;
  _asking = YES;
  _lastAsked = now;
  [NSThread detachNewThreadSelector: @selector(askStatus:) toTarget: self
                         withObject: _event];
}

- (void)askStatus:(VELiveEvent *)event
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *status = [[self api] streamStatusOfEvent: event error: NULL];
  VEUploadOnMain(^{
    _asking = NO;
    if (event == _event && [status isEqualToString: @"active"])
      _sawActive = YES;
  });
  [pool release];
}

- (void)look:(NSTimer *)timer
{
  (void)timer;
  [_sender look];
  if (!_connecting)
    return;
  BOOL holds = _sender.sendingFor >= kHolds;
  if (holds && _event != nil && !_sawActive)
    {
      [self say: UL(@"Waiting for YouTube to see the stream...")];
      [self askWhetherActive];
    }
  if (holds && (_event == nil || _sawActive))
    {
      _connecting = NO;
      void (^completion)(VELiveFeed *, NSError *) =
        [[_completion retain] autorelease];
      [_completion release];
      _completion = nil;
      completion(_feed, nil);
      return;
    }
  if (_sender.hasGivenUp || -[_since timeIntervalSinceNow] > _patience)
    {
      NSError *error = holds
        ? [NSError errorWithDomain: VEUploadErrorDomain
                              code: VEUploadErrorServiceBusy
                          userInfo: @{ NSLocalizedDescriptionKey:
            UL(@"YouTube does not see the stream."),
            NSLocalizedRecoverySuggestionErrorKey:
            UL(@"The stream is being sent, but YouTube did not report it "
               @"as arriving in time. Nothing was recorded and the live "
               @"stream was removed again. Try again in a moment.") }]
        : [self errorForSender];
      [self failWith: error];
    }
}

- (void)tearDown
{
  [_timer invalidate];
  _timer = nil;
  VELiveSender *sender = _sender;
  VELiveFeed *feed = _feed;
  VELiveEvent *event = _event;
  _sender = nil;
  _feed = nil;
  _event = nil;
  [_plan release];
  _plan = nil;
  [_progress release];
  _progress = nil;
  _connecting = NO;
  _active = NO;
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(begin)
                                             object: nil];
  if (sender == nil && feed == nil && event == nil)
    return;
  _endings++;
  NSMutableDictionary *parts = [NSMutableDictionary dictionary];
  if (sender != nil)
    parts[@"sender"] = sender;
  if (feed != nil)
    parts[@"feed"] = feed;
  if (event != nil)
    parts[@"event"] = event;
  [sender release];
  [feed release];
  [event release];
  /* Ending FFmpeg and asking YouTube take seconds. */
  [NSThread detachNewThreadSelector: @selector(endParts:) toTarget: self
                         withObject: parts];
}

- (void)endParts:(NSDictionary *)parts
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  VELiveSender *sender = parts[@"sender"];
  VELiveFeed *feed = parts[@"feed"];
  /* The feed first: its end is the end of the sender's inputs, which
   * then sends what it has and closes the stream as the server expects.
   * Asked to end while it waits for pictures it would not answer. */
  [feed endStill];
  [feed close];
  [sender stop];
  if (parts[@"event"] != nil)
    [[self api] endEvent: parts[@"event"] wasLive: NULL error: NULL];
  [self endingIsOver];
  [pool release];
}

- (void)failWith:(NSError *)error
{
  void (^completion)(VELiveFeed *, NSError *) =
    [[_completion retain] autorelease];
  [_completion release];
  _completion = nil;
  [self tearDown];
  if (completion != nil)
    completion(nil, error);
}

- (void)abandon
{
  if (!_active)
    return;
  _abandoned = YES;
  [_completion release];
  _completion = nil;
  [self tearDown];
}

#pragma mark - While it runs

- (BOOL)isLive
{
  return _active && !_connecting && _sender.state == VELiveSenderSending;
}

- (NSString *)statusText
{
  if (!_active || _sender == nil)
    return nil;
  if (_connecting)
    return UL(@"Connecting...");
  if (_sender.state == VELiveSenderSending)
    return UL(@"Live");
  return UL(@"Stream interrupted, the recording goes on");
}

#pragma mark - The end

static NSString *Minutes(double seconds)
{
  long whole = (long)(seconds + 0.5);
  return [NSString stringWithFormat: @"%ld:%02ld", whole / 60, whole % 60];
}

- (void)finishWithCompletion:(void (^)(VELiveReport *))completion
{
  if (!_active)
    {
      completion(nil);
      return;
    }
  [_timer invalidate];
  _timer = nil;
  [_sender look];
  NSMutableDictionary *parts = [NSMutableDictionary dictionary];
  parts[@"sender"] = _sender;
  parts[@"feed"] = _feed;
  parts[@"plan"] = _plan;
  parts[@"completion"] = [[completion copy] autorelease];
  if (_event != nil)
    parts[@"event"] = _event;
  [_sender release];
  [_feed release];
  [_event release];
  [_plan release];
  [_progress release];
  _sender = nil;
  _feed = nil;
  _event = nil;
  _plan = nil;
  _progress = nil;
  _endings++;
  [NSThread detachNewThreadSelector: @selector(finishParts:) toTarget: self
                         withObject: parts];
}

- (void)finishParts:(NSDictionary *)parts
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  VELiveSender *sender = parts[@"sender"];
  VELiveFeed *feed = parts[@"feed"];
  VELiveEvent *event = parts[@"event"];
  VELivePlan *plan = parts[@"plan"];
  /* The feed first, see -endParts:. */
  [feed endStill];
  unsigned long long dropped = [feed bytesDropped];
  [feed close];
  NSDate *asked = [NSDate date];
  [sender stop];
  NSLog(@"VideoEdit: the live stream was closed in %.1f s",
        -[asked timeIntervalSinceNow]);
  [self endingIsOver];
  BOOL wasLive = NO;
  NSError *error = nil;
  BOOL ended = event == nil
    || [[self api] endEvent: event wasLive: &wasLive error: &error];

  BOOL keptUp = sender.interruptions == 0 && dropped == 0
    && sender.droppedFrames < 30 && !sender.hasGivenUp;
  VELiveReport *report = [[[VELiveReport alloc] init] autorelease];
  NSMutableArray *lines = [NSMutableArray array];
  report.headline = keptUp ? UL(@"The live stream has ended.")
    : UL(@"The live stream has ended. Parts of it were lost.");
  [lines addObject: [NSString stringWithFormat:
    UL(@"Sent for %1$@ minutes at %2$@."), Minutes(sender.secondsSending),
    [plan.quality label]]];
  if (sender.interruptions > 0)
    [lines addObject: [NSString stringWithFormat:
      UL(@"The stream was interrupted %1$d times, for %2$@ minutes in "
         @"all. Viewers saw nothing during that time. Last reason: %3$@"),
      sender.interruptions, Minutes(sender.secondsInterrupted),
      sender.problem ?: @"-"]];
  if (sender.droppedFrames >= 30)
    [lines addObject: [NSString stringWithFormat:
      UL(@"This computer was too slow for the stream at times: %d "
         @"pictures were left out of it."), sender.droppedFrames]];
  if (!keptUp)
    [lines addObject:
      UL(@"Next time VideoEdit suggests a lower quality for the stream.")];
  [lines addObject:
    UL(@"The recording is complete whatever happened to the stream.")];
  if (event != nil && ended && wasLive)
    {
      report.link = event.watchURL;
      [lines addObject:
        UL(@"YouTube keeps a video of the stream on the channel, with the "
           @"visibility that was chosen. It can take a while until it "
           @"can be played.")];
    }
  else if (event != nil && ended)
    [lines addObject:
      UL(@"YouTube never showed the stream as live, so the broadcast was "
         @"removed again and there is no video of it on the channel.")];
  else if (event != nil)
    {
      report.link = event.watchURL;
      [lines addObject: [NSString stringWithFormat:
        UL(@"VideoEdit could not tell YouTube that the stream is over "
           @"(%@). YouTube ends it by itself about a minute after the "
           @"stream stopped; check in YouTube Studio under Content > "
           @"Live."), [error localizedDescription] ?: @"-"]];
    }
  else
    [lines addObject:
      UL(@"Whether YouTube keeps a video of it is set in YouTube Studio, "
         @"where the stream was created. End the stream there if it does "
         @"not end by itself.")];
  report.text = [lines componentsJoinedByString: @"\n\n"];
  [VELiveQuality noteQuality: plan.quality keptUp: keptUp];
  void (^completion)(VELiveReport *) = parts[@"completion"];
  VEUploadOnMain(^{
    _active = NO;
    _connecting = NO;
    completion(report);
  });
  [pool release];
}

- (void)showReport:(VELiveReport *)report
{
  if (report == nil)
    return;
  [_shown release];
  _shown = [report retain];
  /* Not from inside whatever ended the recording. */
  [self performSelector: @selector(showReportNow) withObject: nil
             afterDelay: 0.3];
}

- (void)showReportNow
{
  if (_showing || _shown == nil)
    return;
  _showing = YES;
  VELiveReport *report = [[_shown retain] autorelease];
  [_shown release];
  _shown = nil;
  NSAlert *alert = [[[NSAlert alloc] init] autorelease];
  alert.messageText = report.headline;
  alert.informativeText = report.text;
  [alert addButtonWithTitle: UL(@"OK")];
  if (report.link != nil)
    [alert addButtonWithTitle: UL(@"Open in Browser")];
  [NSApp activateIgnoringOtherApps: YES];
  if ([alert runModal] == NSAlertSecondButtonReturn && report.link != nil)
    [[NSWorkspace sharedWorkspace]
      openURL: [NSURL URLWithString: report.link]];
  _showing = NO;
}

#pragma mark - After a crash

- (void)clearLeftovers
{
  if (_active || _endings > 0)
    return;
  /* The key of a stream that ended badly is of no use to anybody. */
  [[self upload].store removeFileNamed: @"live-stream.ffpreset"];
  [[NSFileManager defaultManager] removeItemAtPath: [self feedFolder]
                                             error: NULL];
}

- (void)endBroadcastLeftBehind
{
  VEUploadCoordinator *upload = [self upload];
  VELiveEvent *event = [VELiveBroadcast eventLeftInStore: upload.store];
  [self clearLeftovers];
  if (event == nil || _active)
    return;
  [NSThread detachNewThreadSelector: @selector(endLeft:) toTarget: self
                         withObject: event];
}

- (void)endLeft:(VELiveEvent *)event
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSError *error = nil;
  BOOL wasLive = NO;
  BOOL ended = [[self upload].account isSignedIn]
    && [[self api] endEvent: event wasLive: &wasLive error: &error];
  VELiveReport *report = [[[VELiveReport alloc] init] autorelease];
  NSString *title = event.title ?: @"";
  if (ended)
    {
      [VELiveBroadcast forgetEventInStore: [self upload].store];
      report.headline = UL(@"A live stream was still open.");
      report.text = [NSString stringWithFormat:
        UL(@"VideoEdit ended last time while the stream \"%@\" was live. "
           @"YouTube ends such a stream by itself about a minute after "
           @"nothing arrives any more; VideoEdit has now made sure that "
           @"it is over."), title];
    }
  else
    {
      report.headline = UL(@"A live stream may still be open.");
      report.text = [NSString stringWithFormat:
        UL(@"VideoEdit ended last time while the stream \"%1$@\" was "
           @"live, and could not ask YouTube about it now (%2$@). YouTube "
           @"ends such a stream by itself about a minute after nothing "
           @"arrives any more. Check in YouTube Studio under Content > "
           @"Live that it is over."), title,
        [error localizedDescription] ?: UL(@"No YouTube channel is signed "
                                           @"in.")];
      /* Said once; what else could be done is said. */
      [VELiveBroadcast forgetEventInStore: [self upload].store];
    }
  VEUploadOnMain(^{
    [self showReport: report];
  });
  [pool release];
}

@end

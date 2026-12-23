/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureController.h"
#import "VECaptureOverlay.h"
#import "VEInputRecorder.h"
#import "VEScreenChooser.h"
#import "VEXConnection.h"

#include <math.h>

static NSString * const kStopKey = @"VECaptureStopShortcut";
static NSString * const kPauseKey = @"VECapturePauseShortcut";
static NSString * const kStopDefault = @"control+command+Escape";
static NSString * const kPauseDefault = @"control+command+p";

/* The message is gone this long before the film begins, so that it is not
 * in the first picture. */
static const double kMessageLeaves = 0.2;
/* What was behind it needs a moment to be drawn again, and a machine that is
 * late with this is late with the next picture too. */
static const double kRedraw = 0.1;
static const double kLatePicture = 0.5;
static const double kTick = 0.05;
/* Below this much room the recording ends while there is still enough to
 * complete the files. */
static const unsigned long long kLeastRoom = 200ULL * 1024 * 1024;
/* A microphone that says nothing at all for so long is gone; silence is
 * still sound to it. */
static const double kSoundIsGone = 3.0;
/* After this nothing will come any more, even from a busy machine. */
static const double kNothingCame = 7.0;
/* A device that slept can take some seconds to begin. */
static const double kSoundNeverCame = 8.0;

@implementation VECaptureController
{
  VECaptureSetup *_setup;
  VECaptureSession *_session;
  NSString *_path;
  id<VECaptureControllerDelegate> _delegate;
  int _countdown;
  VECaptureState _state;
  NSTimer *_timer;
  NSDate *_filmStart;
  BOOL _launched;
  VEXConnection *_connection;
  VEGlobalShortcuts *_shortcuts;
  VEInputRecorder *_input;
  VEScreenOutline *_outline;
  VECaptureMessage *_message;
  VECaptureControl *_control;
  BOOL _controlIsShown;
  NSRect _frame;
  VEHiddenWindows *_hidden;
  NSString *_problem;
  unsigned int _ticks;
  double _unusableStart;
  BOOL _hasWritten;
}

@synthesize state = _state;
@synthesize session = _session;

#pragma mark - Shortcuts

+ (VEShortcut *)shortcutForKey:(NSString *)key otherwise:(NSString *)text
{
  NSString *chosen =
    [[NSUserDefaults standardUserDefaults] stringForKey: key];
  return [VEShortcut shortcutFromString: chosen]
    ?: [VEShortcut shortcutFromString: text];
}

+ (VEShortcut *)stopShortcut
{
  return [self shortcutForKey: kStopKey otherwise: kStopDefault];
}

+ (VEShortcut *)pauseShortcut
{
  return [self shortcutForKey: kPauseKey otherwise: kPauseDefault];
}

+ (void)setStopShortcut:(VEShortcut *)shortcut
{
  [[NSUserDefaults standardUserDefaults]
    setObject: [shortcut stringValue] forKey: kStopKey];
}

+ (void)setPauseShortcut:(VEShortcut *)shortcut
{
  [[NSUserDefaults standardUserDefaults]
    setObject: [shortcut stringValue] forKey: kPauseKey];
}

#pragma mark - Life

- (instancetype)initWithSetup:(VECaptureSetup *)setup
                         path:(NSString *)path
                    countdown:(int)seconds
                     delegate:(id<VECaptureControllerDelegate>)delegate
{
  self = [super init];
  if (self != nil)
    {
      _setup = [setup retain];
      _path = [path copy];
      _countdown = MAX(0, seconds);
      _delegate = delegate;
      _frame = setup.source.frame;
    }
  return self;
}

- (void)dealloc
{
  [_timer invalidate];
  [_shortcuts release];
  [_input release];
  [_outline release];
  [_message release];
  [_control release];
  [_connection release];
  [_session release];
  [_setup release];
  [_path release];
  [_filmStart release];
  [_hidden release];
  [_problem release];
  [super dealloc];
}

- (void)noteProblem:(NSString *)problem
{
  /* The first one is the cause of those that follow. */
  if (_problem == nil)
    _problem = [problem copy];
}

#pragma mark - Beginning

- (BOOL)registerShortcuts:(NSError **)error
{
  _shortcuts = [[VEGlobalShortcuts alloc] initWithTarget: self];
  if (![_shortcuts registerShortcut: [VECaptureController stopShortcut]
                             action: @selector(stop:)])
    {
      /* Without a control on the screen there would be no way to stop. */
      if (error)
        *error = [NSError errorWithDomain: VECaptureErrorDomain code: 2
          userInfo: @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:
            _(@"The shortcut %@, which stops a recording, is taken by "
              @"another application. Choose another one in the "
              @"Preferences."),
            [[VECaptureController stopShortcut] notation]] }];
      return NO;
    }
  /* Pausing is possible without it too. */
  [_shortcuts registerShortcut: [VECaptureController pauseShortcut]
                        action: @selector(togglePause:)];
  return YES;
}

- (BOOL)start:(NSError **)error
{
  BOOL onScreen = _setup.source.isOnScreen;
  if (onScreen && ![self registerShortcuts: error])
    return NO;
  _connection = [[VEXConnection connection] retain];
  _session = [[VECaptureSession alloc] initWithSetup: _setup path: _path];
  double wait = MAX((double)_countdown, [VECaptureSession leadIn]);
  if (onScreen)
    {
      _hidden = [VEHiddenWindows new];
      _message = [VECaptureMessage new];
      /* The edge of the whole screen has no outside. */
      if (_setup.source.kind != VECaptureKindScreen)
        {
          _outline = [VEScreenOutline new];
          [_outline showAround: _frame];
        }
    }
  _filmStart = [[NSDate dateWithTimeIntervalSinceNow: wait] retain];
  _state = VECaptureStateCountdown;
  [self showCountdown];
  if (![self launchInTime: error])
    {
      [self end];
      return NO;
    }
  /* In these modes, so that it goes on while a menu is open. */
  _timer = [NSTimer timerWithTimeInterval: kTick target: self
                                 selector: @selector(tick:) userInfo: nil
                                  repeats: YES];
  for (NSString *mode in @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                            NSEventTrackingRunLoopMode ])
    [[NSRunLoop currentRunLoop] addTimer: _timer forMode: mode];
  [self tick: nil];
  return YES;
}

/* FFmpeg needs its lead-in before the film begins, which is during the last
 * second of the countdown. */
- (BOOL)launchInTime:(NSError **)error
{
  if (_launched
      || [_filmStart timeIntervalSinceNow] > [VECaptureSession leadIn])
    return YES;
  _launched = YES;
  if (![_session start: error])
    return NO;
  [_filmStart release];
  _filmStart = [[NSDate dateWithTimeIntervalSince1970: _session.partStart]
                 retain];
  if (_setup.source.isOnScreen)
    {
      _input = [[VEInputRecorder alloc]
                 initWithFile: _session.liveEventsPath frame: _frame];
      _input.ignoredShortcuts = @[ [VECaptureController stopShortcut],
                                   [VECaptureController pauseShortcut] ];
    }
  return YES;
}

- (void)showCountdown
{
  double left = [_filmStart timeIntervalSinceNow];
  if (_message == nil)
    return;
  if (left <= kMessageLeaves || _countdown == 0)
    {
      if (![_message isVisible])
        return;
      [_message hide];
      /* On a busy machine the film has begun before that. */
      double late = kRedraw - [_filmStart timeIntervalSinceNow];
      _unusableStart = late > 0.0 ? late + kLatePicture : 0.0;
      return;
    }
  [_message showBig: [NSString stringWithFormat: @"%d", (int)ceil(left)]
               text: [NSString stringWithFormat: _(@"%1$@ stops, %2$@ pauses"),
                       [[VECaptureController stopShortcut] notation],
                       [[VECaptureController pauseShortcut] notation]]
             within: _frame atTop: NO];
}

#pragma mark - While it runs

- (void)followWindow
{
  VECaptureSource *source = _setup.source;
  if (source.window == 0)
    return;
  if (![_connection windowExists: source.window])
    {
      /* What is behind it is nobody's business. */
      [self stop: nil];
      return;
    }
  NSRect now = [_connection frameOfWindow: source.window];
  if (NSIsEmptyRect(now))
    return;
  /* All of the picture has to be on the screen. */
  NSRect screen = [_connection screenFrame];
  NSRect frame = _frame;
  frame.origin.x = MAX(0.0, MIN(NSMinX(now),
                                NSWidth(screen) - NSWidth(frame)));
  frame.origin.y = MAX(0.0, MIN(NSMinY(now),
                                NSHeight(screen) - NSHeight(frame)));
  [_session moveToOrigin: frame.origin];
  if (NSEqualRects(frame, _frame))
    return;
  _frame = frame;
  _input.origin = frame.origin;
  [_outline showAround: frame];
  _controlIsShown = [_control showBeside: frame];
}

- (BOOL)hasRoom
{
  NSDictionary *disk = [[NSFileManager defaultManager]
    attributesOfFileSystemForPath: [_path stringByDeletingLastPathComponent]
                            error: NULL];
  return disk == nil
    || [disk[NSFileSystemFreeSize] unsignedLongLongValue] > kLeastRoom;
}

- (void)watchForTrouble
{
  if (_session.hasFailed)
    {
      [self noteProblem: [NSString stringWithFormat:
        _(@"The recording ended by itself after %@. What was recorded until "
          @"then is kept. FFmpeg said: %@"),
        [self timeText], _session.failureReason]];
      [self stop: nil];
      return;
    }
  if (_ticks % 40 == 0 && ![self hasRoom])
    {
      [self noteProblem: [NSString stringWithFormat:
        _(@"The disk is almost full, so the recording was ended after %@. "
          @"It is complete up to there."), [self timeText]]];
      [self stop: nil];
      return;
    }
  if (!_hasWritten)
    {
      _hasWritten = [_session hasWritten];
      if (!_hasWritten
          && -[_filmStart timeIntervalSinceNow] > kNothingCame)
        {
          NSBeep();
          [self noteProblem: _setup.microphone != nil
            ? [NSString stringWithFormat:
                _(@"The microphone \"%@\" sends nothing, not even silence, so "
                  @"the recording could not begin. Check that it is connected "
                  @"and switched on, or choose another one."),
                _setup.microphone.name]
            : _(@"Neither picture nor sound arrived, so the recording could "
                @"not begin.")];
          [self stop: nil];
          return;
        }
    }
  if (_setup.microphone != nil
      && _session.secondsSinceSound > ([_session hasHeardSound]
                                         ? kSoundIsGone : kSoundNeverCame)
      && _problem == nil)
    {
      NSBeep();
      [self noteProblem: [NSString stringWithFormat:
        _(@"The microphone \"%@\" sent no more sound after %@. The recording "
          @"went on without it."), _setup.microphone.name,
        [self timeText]]];
    }
}

- (void)tick:(NSTimer *)timer
{
  (void)timer;
  [[self retain] autorelease];
  _ticks++;
  if (_state == VECaptureStateCountdown)
    {
      NSError *error = nil;
      [self followWindow];
      if (_state != VECaptureStateCountdown)
        return;
      /* First, because starting FFmpeg holds everything up for a moment. */
      [self showCountdown];
      if (![self launchInTime: &error])
        {
          [self noteProblem: [error localizedDescription]];
          [self endWithoutRecording];
          return;
        }
      [self showCountdown];
      if ([_filmStart timeIntervalSinceNow] <= 0.0)
        [self beginFilm];
    }
  else if (_state == VECaptureStateRecording)
    {
      [self followWindow];
      if (_state == VECaptureStateRecording)
        [self watchForTrouble];
    }
  else if (_state == VECaptureStatePaused)
    [self showPause];
  if (_ticks % 2 == 0)
    {
      [_control showTime: [self timeText] level: _session.level
                  paused: _state == VECaptureStatePaused];
      [_delegate captureDidChange: self];
    }
}

/* Where no control says it one would go on talking to nobody. */
- (void)showPause
{
  if (_message == nil || _controlIsShown || [_message isVisible]
      || ![_session hasEndedPart])
    return;
  [_message showBig: nil
               text: [NSString stringWithFormat:
                       _(@"Paused at %1$@. %2$@ continues, %3$@ stops"),
                       [self timeText],
                       [[VECaptureController pauseShortcut] notation],
                       [[VECaptureController stopShortcut] notation]]
             within: _frame atTop: YES];
}

- (void)beginFilm
{
  _state = VECaptureStateRecording;
  if (!_setup.source.isOnScreen || _control != nil)
    return;
  _control = [[VECaptureControl alloc]
               initWithTarget: self pauseAction: @selector(togglePause:)
                   stopAction: @selector(stop:)];
  _controlIsShown = [_control showBeside: _frame];
}

- (NSString *)timeText
{
  long seconds = (long)MAX(0.0, _session.elapsed);
  return [NSString stringWithFormat: @"%02ld:%02ld:%02ld",
                   seconds / 3600, seconds / 60 % 60, seconds % 60];
}

- (void)togglePause:(id)sender
{
  (void)sender;
  if (_state == VECaptureStateRecording)
    {
      [_session pause];
      _state = VECaptureStatePaused;
      [_delegate captureDidChange: self];
    }
  else if (_state == VECaptureStatePaused)
    {
      NSError *error = nil;
      [_message hide];
      if (![_session resume: &error])
        {
          [self noteProblem: [error localizedDescription]];
          [self stop: nil];
          return;
        }
      [_filmStart release];
      _filmStart =
        [[NSDate dateWithTimeIntervalSince1970: _session.partStart] retain];
      _state = VECaptureStateCountdown;
      /* A number would be in the picture of the part that begins. */
      _countdown = 0;
      _hasWritten = NO;
    }
}

#pragma mark - The end

/* Everything but the windows of VideoEdit, which would be in the last
 * pictures if they came back before FFmpeg has ended. */
- (void)clearScreen
{
  [_timer invalidate];
  _timer = nil;
  [_shortcuts unregisterAll];
  [_input stop];
  [_message hide];
  [_outline hide];
  [_control hide];
}

- (void)showWindows
{
  [_hidden show];
  [_hidden release];
  _hidden = nil;
}

- (void)end
{
  [self clearScreen];
  [self showWindows];
  _state = VECaptureStateIdle;
}

- (void)endWithoutRecording
{
  [self end];
  [_delegate capture: self didEndWithRecording: nil problem: _problem];
}

- (void)stop:(id)sender
{
  (void)sender;
  if (_state == VECaptureStateIdle || _state == VECaptureStateFinishing)
    return;
  [[self retain] autorelease];
  BOOL hasFilm = _launched && (_state != VECaptureStateCountdown
                               || _session.partOffset > 0.0);
  if (!hasFilm)
    {
      if (_launched)
        {
          [_session cancel];
          [_session release];
          _session = nil;
        }
      [self endWithoutRecording];
      return;
    }
  _state = VECaptureStateFinishing;
  [_session pause];
  [self clearScreen];
  [_delegate captureDidChange: self];
  /* Joining the parts of a long recording takes a while. */
  [self retain];
  [NSThread detachNewThreadSelector: @selector(finishInBackground)
                           toTarget: self withObject: nil];
}

- (void)finishInBackground
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSError *error = nil;
  [_session waitForEnd];
  [self performSelectorOnMainThread: @selector(showWindows) withObject: nil
                      waitUntilDone: NO];
  VERecording *recording = [_session finish: &error];
  NSMutableDictionary *outcome = [NSMutableDictionary dictionary];
  if (recording != nil)
    {
      recording.unusableStart = _unusableStart;
      outcome[@"recording"] = recording;
    }
  if (error != nil && recording == nil)
    outcome[@"error"] = [error localizedDescription];
  [self performSelectorOnMainThread: @selector(finished:)
                         withObject: outcome waitUntilDone: NO];
  [pool release];
}

- (void)finished:(NSDictionary *)outcome
{
  if (outcome[@"error"] != nil)
    [self noteProblem: outcome[@"error"]];
  if ([outcome[@"recording"] problem] != nil)
    [self noteProblem: [outcome[@"recording"] problem]];
  _state = VECaptureStateIdle;
  [_delegate capture: self didEndWithRecording: outcome[@"recording"]
             problem: _problem];
  [self autorelease];
}

@end

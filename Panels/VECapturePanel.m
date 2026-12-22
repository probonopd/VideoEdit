/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECapturePanel.h"
#import "VECaptureSession.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VideoDocument.h"
#import "MediaLibraryController.h"
#import "AppearanceMetrics.h"

@implementation VECapturePanel
{
  NSWindow *_window;
  NSPopUpButton *_sourcePopup;
  NSPopUpButton *_soundPopup;
  NSTextField *_statusLabel;
  NSButton *_recordButton;
  VideoDocument *_document;
  VECaptureSession *_session;
  NSDate *_startedAt;
  NSTimer *_clock;
  NSString *_folder;
}

@synthesize folder = _folder;

+ (instancetype)sharedPanel
{
  static VECapturePanel *shared = nil;
  if (shared == nil)
    shared = [[VECapturePanel alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      NSArray *movies = NSSearchPathForDirectoriesInDomains(
        NSMoviesDirectory, NSUserDomainMask, YES);
      if ([movies count] == 0)
        [NSException raise: NSInternalInconsistencyException
                    format: @"There is no Movies folder for recordings"];
      _folder = [[[movies firstObject] stringByAppendingPathComponent:
                                         _(@"VideoEdit Recordings")] copy];
      [self build];
    }
  return self;
}

- (void)dealloc
{
  [_clock invalidate];
  [_session release];
  [_startedAt release];
  [_document release];
  [_folder release];
  [_window release];
  [super dealloc];
}

- (void)build
{
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, 420, 160)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: YES];
  [_window setTitle: _(@"Record")];
  [_window setReleasedWhenClosed: NO];
  [_window setDelegate: (id)self];

  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: [_window contentView]
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: 90];
  _sourcePopup = [VEDialogLayout popUpButtonWithItems: @[] width: 260];
  [layout addRowWithLabel: _(@"Record:") controls: @[ _sourcePopup ]];
  _soundPopup = [VEDialogLayout popUpButtonWithItems: @[] width: 260];
  [layout addRowWithLabel: _(@"Sound:") controls: @[ _soundPopup ]];
  _statusLabel = [VEDialogLayout valueLabelWithString: @"" width: 260];
  [layout addRowWithLabel: @"" controls: @[ _statusLabel ]];

  _recordButton = [VEDialogLayout pushButtonWithTitle: _(@"Start Recording")
                                               target: self
                                               action: @selector(toggleRecording:)];
  [_sourcePopup setToolTip: _(@"What is recorded: the screen or a camera")];
  [_soundPopup setToolTip: _(@"Where the sound comes from, if any")];
  [_recordButton setToolTip:
    _(@"Start or end the recording. It is then added to the media library.")];
  [layout finishInWindow: _window buttons: @[ _recordButton ]];
  [layout release];
}

- (void)fillPopups
{
  [_sourcePopup removeAllItems];
  for (VECaptureSource *source in [VECaptureSession availableSources])
    {
      [_sourcePopup addItemWithTitle: source.name];
      [[_sourcePopup lastItem] setRepresentedObject: source];
      [[_sourcePopup lastItem] setTag: source.kind];
    }

  NSDictionary *names = @{ @"pulse": @"PulseAudio", @"alsa": @"ALSA",
                           @"sndio": @"sndio", @"oss": @"OSS" };
  [_soundPopup removeAllItems];
  [_soundPopup addItemWithTitle: _(@"No Sound")];
  for (NSString *input in [VECaptureSession availableAudioInputs])
    {
      [_soundPopup addItemWithTitle: names[input]];
      [[_soundPopup lastItem] setRepresentedObject: input];
    }
}

- (void)showForDocument:(VideoDocument *)document
{
  if (![self isRecording])
    {
      [_document release];
      _document = [document retain];
      [self fillPopups];
      [_statusLabel setStringValue: @""];
    }
  [_window center];
  [_window makeKeyAndOrderFront: nil];
}

/* The project is held only while the panel is open or recording for it,
 * so a project closed in the meantime does not live on in here. */
- (void)windowWillClose:(NSNotification *)notification
{
  (void)notification;
  if (![self isRecording])
    {
      [_document release];
      _document = nil;
    }
}

- (BOOL)isRecording
{
  return [_session isRecording];
}

/* Audio Only gets its own name and a plain audio container: "Recording"
 * for something with a picture in it reads oddly once it has none. */
- (NSString *)newRecordingPathForSource:(VECaptureSource *)source
{
  NSDateFormatter *format = [[NSDateFormatter new] autorelease];
  [format setDateFormat: @"yyyy-MM-dd HH-mm-ss"];
  NSString *base = source.kind == VECaptureKindAudio
    ? _(@"Audio Recording") : _(@"Recording");
  NSString *extension = source.kind == VECaptureKindAudio ? @"m4a" : @"mkv";
  NSString *name = [NSString stringWithFormat: @"%@ %@.%@",
                             base, [format stringFromDate: [NSDate date]],
                             extension];
  return [_folder stringByAppendingPathComponent: name];
}

- (void)toggleRecording:(id)sender
{
  (void)sender;
  if ([self isRecording])
    [self stopRecording];
  else
    [self startRecording];
}

- (void)startRecording
{
  VECaptureSource *source = [[_sourcePopup selectedItem] representedObject];
  NSString *audioInput = [[_soundPopup selectedItem] representedObject];
  /* Audio Only has nothing else to capture; a picture-less source with
   * no sound chosen is not "record silence", it is nothing at all. */
  if (source == nil
      || (source.kind == VECaptureKindAudio && audioInput == nil))
    {
      NSBeep();
      return;
    }
  NSError *error = nil;
  if (![[NSFileManager defaultManager] createDirectoryAtPath: _folder
                                 withIntermediateDirectories: YES
                                                  attributes: nil
                                                       error: &error])
    {
      [VEErrorPanel presentError: error];
      return;
    }
  [_session release];
  _session = [[VECaptureSession alloc]
                initWithSource: source
                    audioInput: audioInput
                        output: [self newRecordingPathForSource: source]];
  if (![_session start: &error])
    {
      [_session release];
      _session = nil;
      [VEErrorPanel presentMessage: _(@"Recording could not start.")
                       explanation: [error localizedDescription]
                            detail: nil];
      return;
    }
  [_startedAt release];
  _startedAt = [NSDate new];
  [_recordButton setTitle: _(@"Stop Recording")];
  [_sourcePopup setEnabled: NO];
  [_soundPopup setEnabled: NO];
  /* In both modes, so the clock runs while a menu is open too. */
  _clock = [NSTimer timerWithTimeInterval: 0.5
                                   target: self
                                 selector: @selector(tick:)
                                 userInfo: nil
                                  repeats: YES];
  [[NSRunLoop currentRunLoop] addTimer: _clock forMode: NSDefaultRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer: _clock forMode: NSModalPanelRunLoopMode];
  [self tick: nil];
}

- (void)tick:(NSTimer *)timer
{
  (void)timer;
  NSInteger seconds = (NSInteger)-[_startedAt timeIntervalSinceNow];
  [_statusLabel setStringValue:
    [NSString stringWithFormat: _(@"Recording %02ld:%02ld"),
              (long)(seconds / 60), (long)(seconds % 60)]];
}

- (void)stopRecording
{
  [_clock invalidate];
  _clock = nil;
  [_recordButton setTitle: _(@"Start Recording")];
  [_sourcePopup setEnabled: YES];
  [_soundPopup setEnabled: YES];

  NSError *error = nil;
  BOOL finished = [_session stop: &error];
  NSString *output = [[[_session output] copy] autorelease];
  [_session release];
  _session = nil;
  if (!finished)
    {
      [_statusLabel setStringValue: @""];
      [VEErrorPanel presentMessage: _(@"The recording could not be kept.")
                       explanation: [error localizedDescription]
                            detail: nil];
      return;
    }
  [_statusLabel setStringValue: [output lastPathComponent]];
  [_document.mediaLibraryController importFiles:
    @[ [NSURL fileURLWithPath: output] ]];
  if (![_window isVisible])
    {
      [_document release];
      _document = nil;
    }
}

- (NSPopUpButton *)sourcePopup
{
  return _sourcePopup;
}

- (NSPopUpButton *)soundPopup
{
  return _soundPopup;
}

- (NSWindow *)window
{
  return _window;
}

@end

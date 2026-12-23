/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECapturePanel.h"
#import "VECaptureController.h"
#import "VECaptureControl.h"
#import "VECaptureOverlay.h"
#import "VEDialogLayout.h"
#import "VEUtilityPanel.h"
#import "VEErrorPanel.h"
#import "VELevelMeterView.h"
#import "VEScreenChooser.h"
#import "VESoundMeter.h"
#import "VideoDocument.h"
#import "MainWindowController.h"
#import "VEProject.h"
#import "VEProject+Clips.h"
#import "VETimeline.h"
#import "ViewerController.h"
#import "MediaLibraryController+Recording.h"
#import "TimelineController.h"
#import "TimelineController+Recording.h"
#import "VEClip.h"
#import "VETimelineView.h"
#import "AppDelegate.h"
#import "AppearanceMetrics.h"

#include <math.h>

static NSString * const kSourceKey = @"VECaptureSource";
static NSString * const kAreaKey = @"VECaptureLastArea";
static NSString * const kMicrophoneKey = @"VECaptureMicrophone";
static NSString * const kEnhanceVoiceKey = @"VECaptureEnhancesVoice";
static NSString * const kComputerSoundKey = @"VECaptureComputerSound";
static NSString * const kPointerKey = @"VECaptureShowsPointer";
static NSString * const kClicksKey = @"VECaptureShowsClicks";
static NSString * const kKeysKey = @"VECaptureShowsKeys";
static NSString * const kRateKey = @"VECaptureFramesPerSecond";
static NSString * const kCountdownKey = @"VECaptureCountdown";

static NSString * const kHearFilmKey = @"VECaptureHearFilm";

static const CGFloat kControlWidth = 280.0;

@interface VECapturePanel () <VECaptureControllerDelegate>
@end

@implementation VECapturePanel
{
  NSWindow *_window;
  NSPopUpButton *_sourcePopup;
  NSPopUpButton *_microphonePopup;
  VELevelMeterView *_levelMeter;
  NSButton *_enhanceVoice;
  NSButton *_computerSound;
  NSButton *_hearFilm;
  NSButton *_pointer;
  NSButton *_clicks;
  NSButton *_keys;
  NSPopUpButton *_ratePopup;
  NSPopUpButton *_countdownPopup;
  NSTextField *_statusLabel;
  NSButton *_recordButton;
  VideoDocument *_document;
  VECaptureController *_capture;
  VESoundMeter *_meter;
  NSTimer *_meterTimer;
  NSString *_folder;
  /* A voice-over needs few of the controls; the others are not shown. */
  BOOL _voiceOver;
  NSArray *_controls;
  /* A window or an area is being chosen on the screen. */
  BOOL _choosing;
  double _startTime;
}

@synthesize folder = _folder;

+ (void)initialize
{
  if (self == [VECapturePanel class])
    [[NSUserDefaults standardUserDefaults] registerDefaults: @{
      kPointerKey: @YES, kClicksKey: @YES, kKeysKey: @YES,
      kRateKey: @30, kCountdownKey: @3 }];
}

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
      _meter = [VESoundMeter new];
      [self build];
    }
  return self;
}

- (void)dealloc
{
  [_meterTimer invalidate];
  [_meter release];
  [_levelMeter release];
  [_capture release];
  [_document release];
  [_folder release];
  [_window release];
  [_controls release];
  [super dealloc];
}

#pragma mark - Building

- (NSButton *)checkboxWithTitle:(NSString *)title toolTip:(NSString *)toolTip
{
  NSButton *box = [VEDialogLayout checkboxWithTitle: title target: self
                                             action: @selector(choose:)];
  [box setToolTip: toolTip];
  return box;
}

- (NSPopUpButton *)popupWithTitles:(NSArray<NSString *> *)titles
                              tags:(NSArray<NSNumber *> *)tags
                             width:(CGFloat)width
                           toolTip:(NSString *)toolTip
{
  NSPopUpButton *popup =
    [VEDialogLayout popUpButtonWithItems: titles width: width];
  for (NSUInteger i = 0; i < [tags count]; i++)
    [[popup itemAtIndex: i] setTag: [tags[i] integerValue]];
  [popup setTarget: self];
  [popup setAction: @selector(choose:)];
  [popup setToolTip: toolTip];
  return popup;
}

- (void)build
{
  _window = [[VEUtilityPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, 420, 160)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: YES];
  [_window setHidesOnDeactivate: NO];
  [_window setTitle: _(@"Record")];
  [_window setReleasedWhenClosed: NO];
  [_window setDelegate: (id)self];

  NSArray *labels = @[ _(@"Record:"), _(@"Microphone:"), _(@"Level:"),
                       _(@"Show:"), _(@"Frame Rate:"), _(@"Countdown:") ];
  BOOL all = !_voiceOver;
  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: [_window contentView]
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: [VEDialogLayout
                                            widthOfLabels: labels]];
  _sourcePopup = [self popupWithTitles: @[] tags: @[] width: kControlWidth
    toolTip: _(@"What is recorded. A window or an area is chosen on the "
               @"screen when the recording starts; a window that is moved "
               @"is followed.")];
  if (all)
    [layout addRowWithLabel: labels[0] controls: @[ _sourcePopup ]];

  [layout beginGroup];
  _microphonePopup = [self popupWithTitles: @[] tags: @[]
                                     width: kControlWidth
    toolTip: _(@"The microphone you speak into. Your voice goes on a sound "
               @"track of its own, so it can be edited apart from the "
               @"picture.")];
  [layout addRowWithLabel: labels[1] controls: @[ _microphonePopup ]];
  _levelMeter = [[VELevelMeterView alloc]
                  initWithFrame: NSMakeRect(0, 0, kControlWidth, 16)];
  [_levelMeter setToolTip:
    _(@"How loud the microphone is. Speak as you will in the recording: the "
      @"bar should reach the yellow part and stay out of the red, where the "
      @"sound is distorted (clipping).")];
  [layout addRowWithLabel: labels[2] controls: @[ _levelMeter ]];
  _enhanceVoice = [self checkboxWithTitle: _(@"Enhance Voice")
    toolTip: _(@"Makes your voice clear after the recording: takes out hiss "
               @"and hum, evens out the level and brings it to the usual "
               @"loudness. The file on the disk stays as it was recorded, and "
               @"the Inspector can switch it off again.")];
  [layout addToggleRowWithLabel: @"" controls: @[ _enhanceVoice ]];
  _computerSound = [self checkboxWithTitle: _(@"Computer Sound")
    toolTip: _(@"Also records what the computer plays, on a sound track of "
               @"its own")];
  _hearFilm = [self checkboxWithTitle: _(@"Hear the Film")
    toolTip: _(@"The film plays while you speak. Let it be heard only with "
               @"headphones, or the microphone records it a second time.")];
  [layout addToggleRowWithLabel: @""
                       controls: @[ all ? _computerSound : _hearFilm ]];

  [layout beginGroup];
  _pointer = [self checkboxWithTitle: _(@"Pointer")
    toolTip: _(@"The mouse pointer is part of the picture")];
  _clicks = [self checkboxWithTitle: _(@"Clicks")
    toolTip: _(@"A ring appears around the pointer where the mouse is "
               @"clicked. It is an effect on the clip that can be changed or "
               @"removed later.")];
  _keys = [self checkboxWithTitle: _(@"Keys")
    toolTip: _(@"Shortcuts such as Command-S appear as captions. They are "
               @"titles that can be changed or removed later. Text that you "
               @"type is never recorded, so passwords stay secret.")];
  if (all)
    [layout addToggleRowWithLabel: labels[3]
                         controls: @[ _pointer, _clicks, _keys ]];

  [layout beginGroup];
  _ratePopup = [self popupWithTitles: @[ _(@"30 fps"), _(@"60 fps") ]
                                tags: @[ @30, @60 ] width: 110
    toolTip: _(@"How many pictures are recorded in a second (Frame Rate). 30 "
               @"are enough for most software; 60 make scrolling and "
               @"animations smoother and need a faster computer.")];
  if (all)
    [layout addRowWithLabel: labels[4] controls: @[ _ratePopup ]];
  _countdownPopup = [self popupWithTitles:
      @[ _(@"Off"), _(@"3 seconds"), _(@"5 seconds"), _(@"10 seconds") ]
                                     tags: @[ @0, @3, @5, @10 ] width: 110
    toolTip: _(@"The time to get ready before the recording begins")];
  [layout addRowWithLabel: labels[5] controls: @[ _countdownPopup ]];

  [_controls release];
  _controls = [@[ _sourcePopup, _computerSound, _hearFilm, _pointer, _clicks,
                  _keys, _ratePopup ] retain];

  _statusLabel = [VEDialogLayout valueLabelWithString: @""
                                                width: kControlWidth];
  /* How to stop needs up to three lines. */
  if (!_voiceOver)
    {
      [[_statusLabel cell] setWraps: YES];
      [_statusLabel setFrameSize: NSMakeSize(kControlWidth, 52.0)];
    }
  [layout addRowWithLabel: @"" controls: @[ _statusLabel ]];

  _recordButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Stop Recording")
                                 target: self
                                 action: @selector(toggleRecording:)];
  NSRect button = [_recordButton frame];
  NSRect other = [[VEDialogLayout pushButtonWithTitle: _(@"Start Recording")
                                               target: nil action: NULL]
                   frame];
  button.size.width = MAX(NSWidth(button), NSWidth(other)) + 24.0;
  [_recordButton setFrame: button];
  [_recordButton setTitle: _(@"Start Recording")];
  [_recordButton setKeyEquivalent: @"\r"];
  [_recordButton setToolTip:
    _(@"Start or end the recording. It is then added to the film at the "
      @"playhead, or behind the recording that was made just before, and to "
      @"the media library.")];
  [layout finishInWindow: _window buttons: @[ _recordButton ]];
  [layout release];
}

#pragma mark - Choices

- (NSString *)identityOfSource:(VECaptureSource *)source
{
  switch (source.kind)
    {
      case VECaptureKindWindow:
        return @"window";
      case VECaptureKindArea:
        return NSIsEmptyRect(source.frame) ? @"area" : @"last-area";
      case VECaptureKindAudio:
        return @"audio";
      case VECaptureKindCamera:
        return source.device;
      case VECaptureKindScreen:
        break;
    }
  return [@"screen " stringByAppendingString: source.name];
}

/* Not simply addItemWithTitle:, which removes another item of that name;
 * and an item that is made by hand lacks the action that selects it. */
- (NSMenuItem *)addItemWithTitle:(NSString *)title object:(id)object
                              to:(NSPopUpButton *)popup
{
  [popup addItemWithTitle: @"\x01"];
  NSMenuItem *item = (NSMenuItem *)[popup lastItem];
  [item setTitle: title];
  [item setRepresentedObject: object];
  return item;
}

- (void)addSource:(VECaptureSource *)source
{
  NSMenuItem *item = [self addItemWithTitle: source.name object: source
                                         to: _sourcePopup];
  [item setTag: source.kind];
  if ([[self identityOfSource: source] isEqualToString:
        [[NSUserDefaults standardUserDefaults] stringForKey: kSourceKey]])
    [_sourcePopup selectItem: item];
}

- (void)fillPopups
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [_sourcePopup removeAllItems];
  for (VECaptureSource *source in [VECaptureSource availableSources])
    {
      [self addSource: source];
      NSString *area = [defaults stringForKey: kAreaKey];
      if (source.kind != VECaptureKindArea || [area length] == 0)
        continue;
      NSRect frame = NSRectFromString(area);
      if (NSIsEmptyRect(frame))
        continue;
      [self addSource: [VECaptureSource
        sourceWithKind: VECaptureKindArea frame: frame
                  name: [NSString stringWithFormat:
                          _(@"Same Area as Before (%.0f x %.0f)"),
                          NSWidth(frame), NSHeight(frame)]]];
    }
  if ([_sourcePopup indexOfSelectedItem] < 0)
    [_sourcePopup selectItemAtIndex: 0];

  NSString *chosen = [defaults stringForKey: kMicrophoneKey];
  [_microphonePopup removeAllItems];
  [_microphonePopup addItemWithTitle: _(@"No Microphone")];
  for (VESoundInput *input in [VESoundInput microphones])
    {
      NSMenuItem *item = [self addItemWithTitle: input.name object: input
                                             to: _microphonePopup];
      if ([input.device isEqualToString: chosen])
        [_microphonePopup selectItem: item];
    }
  if ([_microphonePopup indexOfSelectedItem] < 0)
    [_microphonePopup selectItemAtIndex: 0];

  [_enhanceVoice setState: [defaults boolForKey: kEnhanceVoiceKey]];
  BOOL hasSound = [VESoundInput computerSound] != nil;
  [_computerSound setEnabled: hasSound];
  [_computerSound setState: hasSound
    && [defaults boolForKey: kComputerSoundKey]];
  [_pointer setState: [defaults boolForKey: kPointerKey]];
  [_clicks setState: [defaults boolForKey: kClicksKey]];
  [_hearFilm setState: [defaults boolForKey: kHearFilmKey]];
  [_keys setState: [defaults boolForKey: kKeysKey]];
  [_ratePopup selectItemWithTag: [defaults integerForKey: kRateKey]];
  [_countdownPopup selectItemWithTag: [defaults integerForKey: kCountdownKey]];
  if ([_ratePopup indexOfSelectedItem] < 0)
    [_ratePopup selectItemAtIndex: 0];
  if ([_countdownPopup indexOfSelectedItem] < 0)
    [_countdownPopup selectItemAtIndex: 1];
}

- (void)rememberChoices
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  VESoundInput *microphone =
    [[_microphonePopup selectedItem] representedObject];
  if (microphone != nil || !_voiceOver)
    [defaults setObject: microphone.device ?: @"" forKey: kMicrophoneKey];
  [defaults setInteger: [[_countdownPopup selectedItem] tag]
                forKey: kCountdownKey];
  [defaults setBool: [_enhanceVoice state] forKey: kEnhanceVoiceKey];
  if (_voiceOver)
    [defaults setBool: [_hearFilm state] forKey: kHearFilmKey];
  /* What a voice-over does not use says nothing about the next film. */
  if (_voiceOver)
    return;
  VECaptureSource *source = [[_sourcePopup selectedItem] representedObject];
  if (source != nil)
    [defaults setObject: [self identityOfSource: source] forKey: kSourceKey];
  if ([_computerSound isEnabled])
    [defaults setBool: [_computerSound state] forKey: kComputerSoundKey];
  [defaults setBool: [_pointer state] forKey: kPointerKey];
  [defaults setBool: [_clicks state] forKey: kClicksKey];
  [defaults setBool: [_keys state] forKey: kKeysKey];
  [defaults setInteger: [[_ratePopup selectedItem] tag] forKey: kRateKey];
}

- (void)choose:(id)sender
{
  (void)sender;
  [self rememberChoices];
  [self updateChoices];
}

- (NSString *)hint
{
  VECaptureSource *source = [[_sourcePopup selectedItem] representedObject];
  if (_voiceOver)
    return [[_microphonePopup selectedItem] representedObject] == nil
      ? _(@"No microphone was found.") : _(@"Goes to the playhead");
  if (!source.isOnScreen)
    return @"";
  NSString *stop = [[VECaptureController stopShortcut] notation];
  NSString *pause = [[VECaptureController pauseShortcut] notation];
  /* A window or an area that is still to be chosen can be anywhere. */
  if (NSIsEmptyRect(source.frame))
    return [NSString stringWithFormat:
      _(@"Click the red Stop button, or press %1$@. %2$@ pauses."), stop,
      pause];
  VECaptureControl *control = [[[VECaptureControl alloc]
    initWithTarget: nil pauseAction: NULL stopAction: NULL] autorelease];
  NSString *words = nil;
  switch ([control chooseForFrame: source.frame])
    {
      case VEControlPlaceBeside:
        words = _(@"Click Stop beside the picture, or press %1$@. "
                  @"%2$@ pauses.");
        break;
      case VEControlPlaceMenuBar:
        words = _(@"Click Stop in the menu bar, or press %1$@. "
                  @"%2$@ pauses.");
        break;
      case VEControlPlaceCorner:
        words = _(@"Click Stop at the top right, or press %1$@. "
                  @"%2$@ pauses. The Stop button will be in the film.");
        break;
    }
  return [NSString stringWithFormat: words, stop, pause];
}

/* What can be chosen, and the level of the chosen microphone. */
- (void)updateChoices
{
  BOOL free = ![self isRecording];
  VECaptureSource *source = [[_sourcePopup selectedItem] representedObject];
  BOOL hasPicture = !_voiceOver && source.kind != VECaptureKindAudio;
  [_sourcePopup setEnabled: free && !_voiceOver];
  [_microphonePopup setEnabled: free];
  [_enhanceVoice setEnabled: free
    && [[_microphonePopup selectedItem] representedObject] != nil];
  [_computerSound setEnabled: free && !_voiceOver
    && [VESoundInput computerSound] != nil];
  for (NSButton *box in @[ _pointer, _clicks, _keys ])
    [box setEnabled: free && hasPicture && source.isOnScreen];
  [_ratePopup setEnabled: free && hasPicture];
  [_countdownPopup setEnabled: free];
  [_hearFilm setEnabled: free];
  [_recordButton setTitle: free ? _(@"Start Recording")
                                : _(@"Stop Recording")];
  [_recordButton setEnabled: _capture.state != VECaptureStateFinishing];
  if (free)
    [self listenToMicrophone: [_window isVisible]];
}

- (void)listenToMicrophone:(BOOL)listen
{
  _meter.input = listen
    ? [[_microphonePopup selectedItem] representedObject] : nil;
  _levelMeter.message = _meter.input != nil || !listen ? nil
    : [_microphonePopup numberOfItems] > 1 ? _(@"Choose a microphone")
    : _(@"No microphone was found.");
  if (_meter.input == nil)
    {
      [_meterTimer invalidate];
      _meterTimer = nil;
      [_levelMeter clear];
      return;
    }
  if (_meterTimer != nil)
    return;
  _meterTimer = [NSTimer timerWithTimeInterval: 0.05 target: self
                                      selector: @selector(showLevel:)
                                      userInfo: nil repeats: YES];
  for (NSString *mode in @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ])
    [[NSRunLoop currentRunLoop] addTimer: _meterTimer forMode: mode];
}

- (void)showLevel:(NSTimer *)timer
{
  (void)timer;
  [_levelMeter showLevel: _meter.level];
  if (_meter.hasFailed)
    {
      [_statusLabel setStringValue: _(@"The microphone cannot be opened.")];
      [self listenToMicrophone: NO];
    }
}

#pragma mark - Showing

- (void)showForDocument:(VideoDocument *)document
{
  [self showForDocument: document voiceOver: NO];
}

- (void)recordVoiceOver:(id)sender
{
  (void)sender;
  [self showVoiceOverForDocument:
          [(AppDelegate *)[NSApp delegate] currentVideoDocument]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  (void)item;
  return [(AppDelegate *)[NSApp delegate] currentVideoDocument] != nil;
}

- (void)showVoiceOverForDocument:(VideoDocument *)document
{
  [self showForDocument: document voiceOver: YES];
}

- (void)showForDocument:(VideoDocument *)document voiceOver:(BOOL)voiceOver
{
  if (_choosing)
    return;
  if (![self isRecording])
    {
      [document retain];
      [_document release];
      _document = document;
      if (_voiceOver != voiceOver)
        [self rebuildForVoiceOver: voiceOver];
      [self fillPopups];
      [_window setTitle: voiceOver ? _(@"Record Voice-Over") : _(@"Record")];
      if (voiceOver)
        [self chooseMicrophone];
    }
  if (_voiceOver)
    [self moveBelowPicture];
  else if (![_window isVisible])
    [_window center];
  [_window makeKeyAndOrderFront: nil];
  if (![self isRecording])
    {
      [self updateChoices];
      [_statusLabel setStringValue: [self hint]];
    }
}

- (void)rebuildForVoiceOver:(BOOL)voiceOver
{
  [self listenToMicrophone: NO];
  _voiceOver = voiceOver;
  /* The theme animates the default button of a window that goes away. */
  [_window setDefaultButtonCell: nil];
  [_window setDelegate: nil];
  [_window orderOut: nil];
  [_window autorelease];
  [_levelMeter autorelease];
  [self build];
}

/* Who speaks to the film has to see it: the panel goes over the timeline. */
- (void)moveBelowPicture
{
  NSWindow *film = [_document.mainWindowController window];
  NSRect frame = [film frame];
  [_window setFrameOrigin:
    NSMakePoint(NSMidX(frame) - NSWidth([_window frame]) / 2.0,
                MAX(NSMinY(frame), NSMinY([[film screen] visibleFrame])))];
}

- (void)chooseMicrophone
{
  NSInteger audio = [_sourcePopup indexOfItemWithTag: VECaptureKindAudio];
  [_sourcePopup selectItemAtIndex: audio];
  [_computerSound setState: NO];
  /* After "No Microphone", the system's default comes first. */
  if ([_microphonePopup indexOfSelectedItem] == 0
      && [_microphonePopup numberOfItems] > 1)
    [_microphonePopup selectItemAtIndex: 1];
}

/* Neither Escape nor the close button may hide a recording that runs. */
- (BOOL)windowShouldClose:(id)sender
{
  (void)sender;
  if ([self isRecording])
    NSBeep();
  return ![self isRecording];
}

/* The project is held only while the panel is open or recording for it,
 * so a project closed in the meantime does not live on in here. */
- (void)windowWillClose:(NSNotification *)notification
{
  (void)notification;
  [self listenToMicrophone: NO];
  if (![self isRecording])
    {
      [_document release];
      _document = nil;
    }
}

#pragma mark - Recording

- (BOOL)isRecording
{
  return _capture != nil;
}

- (VECaptureController *)capture
{
  return _capture;
}

/* The place of the recording. The session puts what each file is before the
 * time in its name. */
- (NSString *)newRecordingPath
{
  NSDateFormatter *format = [[NSDateFormatter new] autorelease];
  [format setDateFormat: @"yyyy-MM-dd HH-mm-ss"];
  return [_folder stringByAppendingPathComponent:
    [format stringFromDate: [NSDate date]]];
}

- (void)toggleRecording:(id)sender
{
  (void)sender;
  if (_choosing)
    return;
  if ([self isRecording])
    [_capture stop: nil];
  else
    [self startRecording];
}

/* A window or an area that is chosen on the screen, with VideoEdit out of
 * the way. */
- (VECaptureSource *)sourceChosenOnScreen:(VECaptureSource *)source
{
  if ((source.kind != VECaptureKindWindow && source.kind != VECaptureKindArea)
      || !NSIsEmptyRect(source.frame))
    return source;
  _choosing = YES;
  VEHiddenWindows *hidden = [[VEHiddenWindows new] autorelease];
  BOOL isWindow = source.kind == VECaptureKindWindow;
  VECaptureMessage *message = [[VECaptureMessage new] autorelease];
  NSArray<VECaptureSource *> *sources = [VECaptureSource availableSources];
  [message showText: isWindow
    ? _(@"Click the window to record. Escape cancels.")
    : _(@"Draw a rectangle around what to record. Escape cancels.")
             within: [[sources firstObject] frame]];
  VECaptureSource *chosen = isWindow ? [VEScreenChooser chooseWindow]
                                     : [VEScreenChooser chooseArea];
  [message hide];
  [hidden show];
  _choosing = NO;
  if (chosen.kind == VECaptureKindArea)
    [[NSUserDefaults standardUserDefaults]
      setObject: NSStringFromRect(chosen.frame) forKey: kAreaKey];
  return chosen;
}

/* The playhead. A recording that was just made is selected with the playhead
 * at its beginning, and the next one follows it. */
- (double)placeInFilm
{
  TimelineController *controller = _document.timelineController;
  double now = [controller playheadTime];
  NSArray<VEClip *> *selected = [[controller timelineView] selectedClips];
  VEClip *clip = [selected firstObject];
  return !_voiceOver && [selected count] == 1
    && fabs(clip.timelineStart - now) < 1e-3
    && [_document.project eventsFileOfClip: clip] != nil ? clip.timelineEnd : now;
}

- (void)startRecording
{
  VECaptureSource *source = [[_sourcePopup selectedItem] representedObject];
  VESoundInput *microphone =
    [[_microphonePopup selectedItem] representedObject];
  BOOL computerSound = [_computerSound isEnabled] && [_computerSound state];
  /* Without a picture and without a sound there is nothing to record. */
  if (source == nil || (source.kind == VECaptureKindAudio && microphone == nil
                        && !computerSound))
    {
      NSBeep();
      [_statusLabel setStringValue:
        _(@"Choose a microphone or the computer sound first.")];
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
  [self rememberChoices];
  source = [self sourceChosenOnScreen: source];
  if (source == nil)
    return;

  VECaptureSetup *setup = [[VECaptureSetup new] autorelease];
  setup.source = source;
  setup.microphone = microphone;
  setup.computerSound = computerSound ? [VESoundInput computerSound] : nil;
  setup.showsPointer = [_pointer state];
  setup.framesPerSecond = (int)[[_ratePopup selectedItem] tag];
  /* A microphone may allow only one listener. */
  [self listenToMicrophone: NO];
  _startTime = [self placeInFilm];
  _capture = [[VECaptureController alloc]
    initWithSetup: setup path: [self newRecordingPath]
        countdown: (int)[[_countdownPopup selectedItem] tag] delegate: self];
  if (![_capture start: &error])
    {
      [_capture release];
      _capture = nil;
      [self updateChoices];
      [VEErrorPanel presentMessage: _(@"Recording could not start.")
                       explanation: [error localizedDescription]
                            detail: nil];
      return;
    }
  [self updateChoices];
}

/* During a voice-over the film plays from the place where the voice will be,
 * and stands still in a pause. */
- (void)playFilm:(BOOL)play
{
  ViewerController *viewer = _document.viewerController;
  if (!_voiceOver || [viewer isPlaying] == play)
    return;
  if (play)
    {
      double place = _startTime + _capture.session.elapsed;
      if (place >= [_document.project.timeline totalDuration])
        return;
      [viewer setMuted: ![_hearFilm state]];
      [viewer showTimelineAtTime: place];
    }
  [viewer togglePlayPause: self];
}

- (void)captureDidChange:(VECaptureController *)capture
{
  if (capture != _capture)
    return;
  [self playFilm: capture.state == VECaptureStateRecording];
  switch (capture.state)
    {
      case VECaptureStateRecording:
        [_levelMeter showLevel: capture.session.level];
        [_statusLabel setStringValue:
          [NSString stringWithFormat: _(@"Recording %@"),
                    [capture timeText]]];
        break;
      case VECaptureStatePaused:
        [_statusLabel setStringValue: _(@"Paused")];
        break;
      case VECaptureStateFinishing:
        [_statusLabel setStringValue: _(@"Completing the recording...")];
        [self updateChoices];
        break;
      case VECaptureStateCountdown:
        [_statusLabel setStringValue: _(@"Get ready...")];
        break;
      case VECaptureStateIdle:
        break;
    }
}

- (void)capture:(VECaptureController *)capture
  didEndWithRecording:(VERecording *)recording
              problem:(NSString *)problem
{
  if (capture != _capture)
    return;
  [self playFilm: NO];
  [_document.viewerController setMuted: NO];
  [_capture autorelease];
  _capture = nil;
  [self updateChoices];
  [_statusLabel setStringValue: recording == nil ? [self hint]
    : [[[recording mediaPaths] firstObject] lastPathComponent]];
  if (recording != nil)
    [self addRecording: recording];
  if (problem != nil)
    [VEErrorPanel presentMessage: recording != nil
        ? _(@"The recording is there, but something went wrong.")
        : _(@"There is no recording.")
                     explanation: problem detail: nil];
  /* The film is what the user wants to see next. */
  if (recording != nil && !_voiceOver)
    [_window performClose: nil];
  if (![_window isVisible])
    {
      [_document release];
      _document = nil;
    }
}

- (void)addRecording:(VERecording *)recording
{
  recording.showsKeys = [_keys state];
  recording.showsClicks = [_clicks state];
  recording.enhancesVoice = [_enhanceVoice state];
  if (_voiceOver)
    [_document.mediaLibraryController
      importVoiceOver: [NSURL fileURLWithPath:
                         [[recording mediaPaths] firstObject]]
               atTime: _startTime
        enhancesVoice: recording.enhancesVoice];
  else
    [_document.mediaLibraryController importRecording: recording
                                               atTime: _startTime];
}

#pragma mark - After a crash

- (void)offerUnfinishedRecordings
{
  VideoDocument *document =
    [(AppDelegate *)[NSApp delegate] currentVideoDocument];
  NSArray<NSString *> *left =
    [VECaptureSession unfinishedRecordingsInFolder: _folder];
  if ([left count] == 0 || document == nil || [self isRecording])
    return;
  NSMutableArray<VERecording *> *recordings = [NSMutableArray array];
  for (NSString *folder in left)
    {
      /* A folder without anything that can be shown stays as it is. */
      VERecording *recording =
        [VECaptureSession finishRecordingLeftAt: folder error: NULL];
      if (recording != nil)
        [recordings addObject: recording];
    }
  if ([recordings count] == 0)
    return;
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSAlert *alert = [[[NSAlert alloc] init] autorelease];
  [alert setAlertStyle: NSInformationalAlertStyle];
  alert.messageText = _(@"A recording was interrupted.");
  alert.informativeText = [NSString stringWithFormat:
    _(@"VideoEdit ended while \"%@\" was being recorded. What was recorded "
      @"until then is kept in %@. Do you want to add it to this film?"),
    [[[[recordings lastObject] mediaPaths] firstObject] lastPathComponent],
    _folder];
  [alert addButtonWithTitle: _(@"Add to Film")];
  [alert addButtonWithTitle: _(@"Don't Add")];
  if ([alert runModal] != NSAlertFirstButtonReturn)
    return;
  for (VERecording *recording in recordings)
    {
      recording.showsKeys = [defaults boolForKey: kKeysKey];
      recording.showsClicks = [defaults boolForKey: kClicksKey];
      recording.enhancesVoice = [defaults boolForKey: kEnhanceVoiceKey];
      [document.mediaLibraryController
        importRecording: recording
                 atTime: [document.timelineController playheadTime]];
    }
}

#pragma mark - Controls

- (NSPopUpButton *)sourcePopup
{
  return _sourcePopup;
}

- (NSPopUpButton *)microphonePopup
{
  return _microphonePopup;
}

- (NSButton *)enhanceVoiceCheckbox
{
  return _enhanceVoice;
}

- (NSButton *)computerSoundCheckbox
{
  return _computerSound;
}

- (NSButton *)pointerCheckbox
{
  return _pointer;
}

- (NSButton *)clicksCheckbox
{
  return _clicks;
}

- (NSButton *)keysCheckbox
{
  return _keys;
}

- (NSPopUpButton *)frameRatePopup
{
  return _ratePopup;
}

- (NSPopUpButton *)countdownPopup
{
  return _countdownPopup;
}

- (VELevelMeterView *)levelMeter
{
  return _levelMeter;
}

- (NSButton *)recordButton
{
  return _recordButton;
}

- (NSString *)statusText
{
  return [_statusLabel stringValue];
}

- (NSWindow *)window
{
  return _window;
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEPreferencesPanel.h"
#import "VELook.h"
#import "VEAgentController.h"
#import "VEErrorPanel.h"
#import "VENumberText.h"
#import "VEPreferences.h"
#import "VECaptureController.h"
#import "VEConnectPanel.h"
#import "VEDialogLayout.h"
#import "VEUtilityPanel.h"
#import "VEShortcutButton.h"
#import "AppearanceMetrics.h"
#import "VEBuildOptions.h"
#import "VECachePreferences.h"
#if VE_SPEECH
#import "VESpeechPreferences.h"
#endif
#if VE_UPLOAD
#import "VEUploadPreferences.h"
#import "VEUploadErrors.h"
#endif

static const CGFloat kPanelWidth = 520.0;
static const CGFloat kPaneInset = 16.0;

/* The text sizes offered for the timeline, in points, in the order of the
 * popup's items. */
static const double kTextSizes[] = { 9.0, 11.0, 13.0, 16.0 };
static const NSUInteger kTextSizeCount = 4;

@implementation VEPreferencesPanel

+ (instancetype)sharedPanel
{
  static VEPreferencesPanel *shared = nil;
  if (shared == nil)
    shared = [[VEPreferencesPanel alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    [self build];
  return self;
}

- (void)dealloc
{
  [_tabs release];
  [_window release];
  [super dealloc];
}

/* The rows of a new pane. They are put into place in -finishPanes, when the
 * tallest pane is known. */
- (VEDialogLayout *)addPane:(NSString *)identifier title:(NSString *)title
{
  NSView *view =
    [[[NSView alloc] initWithFrame: [_tabs contentRect]] autorelease];
  VEDialogLayout *layout =
    [[[VEDialogLayout alloc] initWithView: view left: kPaneInset
      labelWidth: [VEDialogLayout widthOfLabels:
        @[ _(@"Resolution:"), _(@"Frame Rate:"), _(@"Proxies:"),
           _(@"Autosave After:"), _(@"Text Size:"), _(@"Stop Recording:"),
           _(@"Pause Recording:") ]]] autorelease];
  layout.labelsFillBackground = NO;
  NSTabViewItem *item =
    [[[NSTabViewItem alloc] initWithIdentifier: identifier] autorelease];
  [item setLabel: title];
  [item setView: view];
  [_panes addObject: @[ item, layout ]];
  return layout;
}

- (void)finishPanes
{
  CGFloat height = 0.0;
  for (NSArray *pane in _panes)
    {
      VEDialogLayout *rows = pane[1];
      height = MAX(height, [rows height] + kPaneInset * 2);
    }
  CGFloat around = NSHeight([_tabs frame]) - NSHeight([_tabs contentRect]);
  [_tabs setFrameSize: NSMakeSize(NSWidth([_tabs frame]), height + around)];
  NSRect inside = [_tabs contentRect];
  for (NSArray *pane in _panes)
    {
      NSTabViewItem *item = pane[0];
      [[item view] setFrame: inside];
      [pane[1] moveToTop: NSHeight(inside) - kPaneInset];
      [_tabs addTabViewItem: item];
    }
}

- (VEShortcutButton *)shortcutButtonWithToolTip:(NSString *)toolTip
{
  VEShortcutButton *button = [[[VEShortcutButton alloc] initWithFrame:
    NSMakeRect(0, 0, 180, METRICS_BUTTON_HEIGHT)] autorelease];
  [button setButtonType: NSMomentaryPushInButton];
  [button setBezelStyle: [VELook pushButtonBezelStyle]];
  [button setTarget: self];
  [button setAction: @selector(changeShortcut:)];
  [button setToolTip: toolTip];
  return button;
}

- (CGFloat)widthOfNotes
{
  return NSWidth([_tabs contentRect]) - kPaneInset * 2;
}

- (void)build
{
  _window = [[VEUtilityPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, kPanelWidth, 200)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: YES];
  [_window setTitle: _(@"Preferences")];
  [_window setReleasedWhenClosed: NO];
  /* A panel, so that Escape closes it; it stays when another application
   * comes to the front. */
  [_window setHidesOnDeactivate: NO];

  _tabs = [[NSTabView alloc] initWithFrame:
    NSMakeRect(0, 0, kPanelWidth - METRICS_CONTENT_SIDE_MARGIN * 2, 300)];
  _panes = [NSMutableArray array];
  VEDialogLayout *layout = [self addPane: @"general" title: _(@"General")];

  [layout addGroupTitle: _(@"New Projects")];
  _widthField = [VEDialogLayout textFieldWithWidth: 70];
  _heightField = [VEDialogLayout textFieldWithWidth: 70];
  [_widthField setTarget: self];
  [_widthField setAction: @selector(apply:)];
  [_heightField setTarget: self];
  [_heightField setAction: @selector(apply:)];
  [layout addRowWithLabel: _(@"Resolution:")
                 controls: @[ _widthField,
                              [VEDialogLayout transparentLabelWithString: @"x"],
                              _heightField ]];

  _fpsField = [VEDialogLayout textFieldWithWidth: 70];
  [_fpsField setTarget: self];
  [_fpsField setAction: @selector(apply:)];
  /* Leaving a field takes over what was typed, like Return does. */
  for (NSTextField *field in @[ _widthField, _heightField, _fpsField ])
    [[field cell] setSendsActionOnEndEditing: YES];
  [layout addRowWithLabel: _(@"Frame Rate:")
                 controls: @[ _fpsField,
                              [VEDialogLayout transparentLabelWithString: @"fps"] ]];

  _proxyPopup = [VEDialogLayout popUpButtonWithItems:
    @[ _(@"Automatic"), _(@"Never"), _(@"Ask") ] width: 140];
  [_proxyPopup setTarget: self];
  [_proxyPopup setAction: @selector(apply:)];
  [layout addRowWithLabel: _(@"Proxies:") controls: @[ _proxyPopup ]];

  [layout beginGroup];
  _recoverySlider = [VEDialogLayout sliderWithWidth: 160
                                           minValue: 1.0
                                           maxValue: 30.0];
  [_recoverySlider setTarget: self];
  [_recoverySlider setAction: @selector(apply:)];
  _recoveryLabel = [VEDialogLayout valueLabelWithString: @"" width: 60];
  [_recoveryLabel setDrawsBackground: NO];
  [layout addRowWithLabel: _(@"Autosave After:")
                 controls: @[ _recoverySlider, _recoveryLabel ]];

  [layout beginGroup];
  [layout addGroupTitle: _(@"Timeline")];
  _textSizePopup = [VEDialogLayout popUpButtonWithItems:
    @[ _(@"Small"), _(@"Medium"), _(@"Large"), _(@"Largest") ] width: 140];
  [_textSizePopup setTarget: self];
  [_textSizePopup setAction: @selector(apply:)];
  [layout addRowWithLabel: _(@"Text Size:") controls: @[ _textSizePopup ]];
  _contrastCheckbox =
    [VEDialogLayout checkboxWithTitle: _(@"High Contrast Timeline")
                               target: self
                               action: @selector(apply:)];
  [layout addRowWithLabel: @"" controls: @[ _contrastCheckbox ]];

  layout = [self addPane: @"recording" title: _(@"Recording")];
  _stopShortcut = [self shortcutButtonWithToolTip:
    _(@"The shortcut that ends a screen recording in any application. Click "
      @"and press the new keys; Escape leaves it as it is.")];
  _pauseShortcut = [self shortcutButtonWithToolTip:
    _(@"The shortcut that pauses and resumes a screen recording in any "
      @"application. Click and press the new keys; Escape leaves it as it "
      @"is.")];
  [layout addRowWithLabel: _(@"Stop Recording:")
                 controls: @[ _stopShortcut ]];
  [layout addRowWithLabel: _(@"Pause Recording:")
                 controls: @[ _pauseShortcut ]];
#if VE_SPEECH
  [[VESpeechPreferences sharedPreferences] addRowsToLayout: layout];
#endif

  layout = [self addPane: @"cache" title: _(@"Cache")];
  [[VECachePreferences sharedPreferences]
    addRowsToLayout: layout width: [self widthOfNotes]];

  layout = [self addPane: @"agents" title: _(@"AI Agents")];
  [layout addFullWidthView: [VEDialogLayout noteWithString:
    _(@"An AI assistant can look after repetitive work, such as finding the best shots or cutting pauses. Nothing can connect until you allow it here, and every change it makes can be undone.")
    width: [self widthOfNotes]]];
  _agentCheckbox =
    [VEDialogLayout checkboxWithTitle: _(@"Allow AI Agent Control")
                               target: self
                               action: @selector(allowAgent:)];
  [_agentCheckbox setToolTip:
    _(@"Lets an AI application that you connect read the films that "
         @"are open and change them. Its changes to a film can be "
         @"undone. It can also save the project to its file, write new "
         @"files such as an export, and import media from this "
         @"computer. When the AI is a service on the Internet, its "
         @"provider receives what it reads: names and places of files, "
         @"titles, subtitles, times, and a description in words of "
         @"what happens in the pictures and the sound.")];
  [layout addToggleRowWithLabel: @"" controls: @[ _agentCheckbox ]];
  _agentPicturesCheckbox =
    [VEDialogLayout checkboxWithTitle: _(@"Allow Pictures of the Film")
                               target: self
                               action: @selector(allowAgentPictures:)];
  [_agentPicturesCheckbox setToolTip:
    _(@"Lets the AI application see single pictures of the film too. The "
      @"provider of the AI receives them, with everything that can be seen on "
      @"them. Without this it learns only what VideoEdit recognizes by "
      @"itself, in words and numbers.")];
  [layout addToggleRowWithLabel: @"" controls: @[ _agentPicturesCheckbox ]];
  _agentConnectButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Connect an Assistant...")
                                 target: self
                                 action: @selector(connectAssistant:)];
  [_agentConnectButton setToolTip:
    _(@"Shows step by step what your AI application needs to find "
         @"VideoEdit, and tests the connection")];
  [layout addRowWithLabel: @"" controls: @[ _agentConnectButton ]];
#if VE_SPEECH
  [_agentCheckbox setToolTip: [NSString stringWithFormat: @"%@ %@",
    [_agentCheckbox toolTip], [VESpeechPreferences whatAssistantsRead]]];
#endif
#if VE_UPLOAD
  layout = [self addPane: @"youtube" title: UL(@"YouTube")];
  [[VEUploadPreferences sharedPreferences]
    addRowsToLayout: layout width: [self widthOfNotes]];
#endif

  NSString *frame = _(@"Width and height of the picture in new projects, "
                      @"in pixels. 1920 x 1080 is Full HD.");
  [_widthField setToolTip: frame];
  [_heightField setToolTip: frame];
  [_fpsField setToolTip: 
    _(@"Frames per second (fps) in new projects. Choose what the camera "
      @"records, usually 25 or 30.")];
  [_proxyPopup setToolTip:
    _(@"A proxy is a smaller copy of a video that plays badly on this computer; you edit with the proxy, and the export always uses the original. Automatic makes proxies in the background, Ask tells you first what they cost, Never makes and uses none.")];
  [_recoverySlider setToolTip:
    _(@"How soon after a change a recovery copy is written, from which the "
      @"project can be restored after a crash. Your own file changes only when "
      @"you save.")];
  [_textSizePopup setToolTip: _(@"The size of the writing in the timeline")];
  [_contrastCheckbox setToolTip:
    _(@"Stronger colors that are easier to tell apart")];

  [self finishPanes];
  _panes = nil;
  layout = [[[VEDialogLayout alloc] initWithView: [_window contentView]
                                            left: METRICS_CONTENT_SIDE_MARGIN
                                      labelWidth: 0] autorelease];
  [layout addFullWidthView: _tabs];
  [layout finishInWindow: _window buttons: @[]];

  [self load];
}

- (void)load
{
  VEPreferences *preferences = [VEPreferences sharedPreferences];
  [_widthField setStringValue:
    [NSString stringWithFormat: @"%d", preferences.defaultWidth]];
  [_heightField setStringValue:
    [NSString stringWithFormat: @"%d", preferences.defaultHeight]];
  [_fpsField setStringValue:
    [VENumberText stringWithFormat: @"%g", preferences.defaultFPS]];
  [_proxyPopup selectItemAtIndex: preferences.proxyMode];
  [_recoverySlider setDoubleValue: preferences.recoveryDelay];
  [_recoveryLabel setStringValue:
    [NSString stringWithFormat: @"%.0f s", preferences.recoveryDelay]];
  _stopShortcut.shortcut = [VECaptureController stopShortcut];
  _pauseShortcut.shortcut = [VECaptureController pauseShortcut];
  NSUInteger size = 0;
  while (size + 1 < kTextSizeCount
         && kTextSizes[size + 1] <= preferences.timelineTextSize)
    size++;
  [_textSizePopup selectItemAtIndex: size];
  [_contrastCheckbox setState: preferences.highContrast ? NSOnState
                                                        : NSOffState];
  [_agentCheckbox setState: preferences.agentControlAllowed ? NSOnState
                                                            : NSOffState];
  [_agentPicturesCheckbox setState: preferences.agentPicturesAllowed
                                      ? NSOnState : NSOffState];
  [_agentPicturesCheckbox setEnabled: preferences.agentControlAllowed];
  [[VECachePreferences sharedPreferences] load];
#if VE_SPEECH
  [[VESpeechPreferences sharedPreferences] load];
#endif
#if VE_UPLOAD
  [[VEUploadPreferences sharedPreferences] load];
#endif
}

- (void)allowAgent:(id)sender
{
  (void)sender;
  NSError *error = nil;
  if (![[VEAgentController sharedController]
         setAllowed: [_agentCheckbox state] == NSOnState error: &error])
    [VEErrorPanel presentMessage: _(@"AI Agent Control cannot be turned on.")
                     explanation: [error localizedDescription]
                          detail: nil];
  [self load];
}

- (void)allowAgentPictures:(id)sender
{
  (void)sender;
  [VEPreferences sharedPreferences].agentPicturesAllowed =
    [_agentPicturesCheckbox state] == NSOnState;
}

- (void)connectAssistant:(id)sender
{
  (void)sender;
  [[VEConnectPanel sharedPanel] show];
}

- (void)apply:(id)sender
{
  (void)sender;
  VEPreferences *preferences = [VEPreferences sharedPreferences];
  preferences.defaultWidth = [[_widthField stringValue] intValue];
  preferences.defaultHeight = [[_heightField stringValue] intValue];
  preferences.defaultFPS = 
    [VENumberText doubleFromString: [_fpsField stringValue]];
  preferences.proxyMode = (VEProxyMode) [_proxyPopup indexOfSelectedItem];
  preferences.recoveryDelay = [_recoverySlider doubleValue];
  double size = kTextSizes[[_textSizePopup indexOfSelectedItem]];
  if (size != preferences.timelineTextSize)
    preferences.timelineTextSize = size;
  BOOL contrast = [_contrastCheckbox state] == NSOnState;
  if (contrast != preferences.highContrast)
    preferences.highContrast = contrast;
  /* Values that make no sense are refused, so the fields say again what
   * is really set. */
  [self load];
}

- (void)changeShortcut:(id)sender
{
  /* One shortcut cannot do both. */
  if ([[_stopShortcut.shortcut stringValue]
        isEqualToString: [_pauseShortcut.shortcut stringValue]])
    NSBeep();
  else if (sender == _stopShortcut)
    [VECaptureController setStopShortcut: _stopShortcut.shortcut];
  else
    [VECaptureController setPauseShortcut: _pauseShortcut.shortcut];
  [self load];
}

- (void)close:(id)sender
{
  (void)sender;
  [_window orderOut: nil];
}

- (void)show
{
  [self load];
  [_window center];
  [_window makeKeyAndOrderFront: nil];
}

- (void)showPane:(NSString *)identifier
{
  [_tabs selectTabViewItemWithIdentifier: identifier];
  [self show];
}

- (NSWindow *)window
{
  return _window;
}

@end

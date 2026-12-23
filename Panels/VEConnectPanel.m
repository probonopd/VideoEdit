/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEConnectPanel.h"
#import "AppearanceMetrics.h"
#import "VEAgentConnectionTest.h"
#import "VEAgentController.h"
#import "VEAgentSupport.h"
#import "VEDialogLayout.h"
#import "VEUtilityPanel.h"

static const CGFloat kWidth = 520.0;
/* Room for the longest text in German. */
static const CGFloat kAdviceHeight = 90.0;
static const CGFloat kSnippetHeight = 110.0;
static const CGFloat kResultHeight = 54.0;

/* The kinds of the popup, in its order. */
enum { VEConnectTerminal, VEConnectSettingsFile, VEConnectPath };

@implementation VEConnectPanel
{
  NSWindow *_window;
  /* Views of the window. */
  NSPopUpButton *_kind;
  NSTextField *_wordField;
  NSTextField *_adviceLabel;
  NSTextView *_snippet;
  NSButton *_copy;
  NSButton *_test;
  NSTextField *_result;
}

+ (instancetype)sharedPanel
{
  static VEConnectPanel *shared = nil;
  if (shared == nil)
    shared = [[VEConnectPanel alloc] init];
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
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_window release];
  [super dealloc];
}

- (NSTextField *)textWithHeight:(CGFloat)height
{
  NSTextField *text = [VEDialogLayout labelWithString: @""];
  [[text cell] setWraps: YES];
  [[text cell] setLineBreakMode: NSLineBreakByWordWrapping];
  [text setFrameSize:
    NSMakeSize (kWidth - 2 * METRICS_CONTENT_SIDE_MARGIN, height)];
  return text;
}

- (NSScrollView *)buildSnippet
{
  NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:
    NSMakeRect (0, 0, kWidth - 2 * METRICS_CONTENT_SIDE_MARGIN,
                kSnippetHeight)] autorelease];
  [scroll setBorderType: NSBezelBorder];
  [scroll setHasVerticalScroller: YES];
  _snippet = [[[NSTextView alloc] initWithFrame:
    [[scroll contentView] bounds]] autorelease];
  [_snippet setEditable: NO];
  [_snippet setSelectable: YES];
  [_snippet setRichText: NO];
  [_snippet setFont: [NSFont userFixedPitchFontOfSize: 11.0]];
  [_snippet setAutoresizingMask: NSViewWidthSizable];
  [_snippet setVerticallyResizable: YES];
  [[_snippet textContainer] setWidthTracksTextView: YES];
  [_snippet setToolTip:
    _(@"What the AI application needs to find VideoEdit")];
  [scroll setDocumentView: _snippet];
  return scroll;
}

- (void)build
{
  _window = [[VEUtilityPanel alloc]
    initWithContentRect: NSMakeRect (0, 0, kWidth, 200)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: YES];
  [_window setTitle: _(@"Connect an Assistant")];
  [_window setReleasedWhenClosed: NO];
  [_window setHidesOnDeactivate: NO];

  NSArray *labels = @[ _(@"Connect With:"), _(@"Started With:") ];
  VEDialogLayout *layout = [[VEDialogLayout alloc]
    initWithView: [_window contentView]
            left: METRICS_CONTENT_SIDE_MARGIN
      labelWidth: [VEDialogLayout widthOfLabels: labels]];

  _kind = [VEDialogLayout popUpButtonWithItems:
    @[ _(@"Command for a Terminal"),
       _(@"Entry for a Settings File"),
       _(@"Path of the Program") ] width: 260];
  [_kind setTarget: self];
  [_kind setAction: @selector (update:)];
  [_kind setToolTip:
    _(@"How your AI application takes in an MCP server. MCP is the "
         @"way in which AI applications reach other programs. When you "
         @"do not know, look for MCP in its help.")];
  [layout addRowWithLabel: labels[0] controls: @[ _kind ]];
  _wordField = [VEDialogLayout textFieldWithWidth: 160];
  [_wordField setToolTip:
    _(@"The word that you type in a terminal to start your "
         @"assistant")];
  [[NSNotificationCenter defaultCenter]
    addObserver: self
       selector: @selector (update:)
           name: NSControlTextDidChangeNotification
         object: _wordField];
  [layout addRowWithLabel: labels[1] controls: @[ _wordField ]];

  _adviceLabel = [self textWithHeight: kAdviceHeight];
  [layout addFullWidthView: _adviceLabel];
  [layout addFullWidthView: [self buildSnippet]];
  _copy = [VEDialogLayout pushButtonWithTitle: _(@"Copy")
                                       target: self
                                       action: @selector (copyText:)];
  [_copy setToolTip:
    _(@"Copies the text above, so that you can paste it")];
  _test = [VEDialogLayout pushButtonWithTitle: _(@"Test Connection")
                                       target: self
                                       action: @selector (test:)];
  [_test setToolTip:
    _(@"Starts the same program that your assistant will start and "
         @"asks it for the film. Nothing is changed and nothing leaves "
         @"this computer.")];
  NSView *buttons = [[[NSView alloc] initWithFrame:
    NSMakeRect (0, 0, NSMaxX ([_copy frame]) + METRICS_SPACE_12
                        + NSWidth ([_test frame]),
                METRICS_BUTTON_HEIGHT)] autorelease];
  [_copy setFrameOrigin: NSZeroPoint];
  [_test setFrameOrigin:
    NSMakePoint (NSWidth ([_copy frame]) + METRICS_SPACE_12, 0)];
  [buttons addSubview: _copy];
  [buttons addSubview: _test];
  [layout addFullWidthView: buttons];
  _result = [self textWithHeight: kResultHeight];
  [layout addFullWidthView: _result];

  NSButton *close = [VEDialogLayout pushButtonWithTitle: _(@"Close")
                                                 target: self
                                                 action: @selector (close:)];
  [close setKeyEquivalent: @"\r"];
  [layout finishInWindow: _window buttons: @[ close ]];
  [layout release];
}

#pragma mark - What is shown

- (NSString *)advice
{
  switch ([_kind indexOfSelectedItem])
    {
      case VEConnectTerminal:
        return _(@"For an assistant that runs in a terminal. Type the "
                 @"word with which you start it above, copy the "
                 @"command, paste it into a terminal and press Return. "
                 @"Then start the assistant again. If it does not know "
                 @"\"mcp add\", use the entry for a settings file.");
      case VEConnectSettingsFile:
        return _(@"For an AI application that keeps its MCP servers in "
                 @"a JSON file; its help says where. Paste this into "
                 @"the file if it is empty. If \"mcpServers\" is there "
                 @"already, add only the lines from \"videoedit\" on "
                 @"inside it, with a comma between two entries. Then "
                 @"start the application again.");
      default:
        return _(@"For an AI application that has a window for adding "
                 @"an MCP server. Choose a server on this computer "
                 @"there, often called STDIO, and paste this path "
                 @"where it asks for the command. Leave the arguments "
                 @"empty.");
    }
}

- (NSString *)word
{
  return [[_wordField stringValue] stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (NSString *)text
{
  VEAgentController *agent = [VEAgentController sharedController];
  switch ([_kind indexOfSelectedItem])
    {
      case VEConnectTerminal:
        return [NSString stringWithFormat: @"%@ mcp add videoedit -- %@",
          [[self word] length] > 0 ? [self word] : @"...",
          [agent connectionCommand]];
      case VEConnectSettingsFile:
        return [NSString stringWithFormat:
          @"{\n  \"mcpServers\": {\n    \"videoedit\": {\n"
          @"      \"command\": %@,\n      \"args\": []\n    }\n  }\n}",
          VEAgentJSONString ([agent connectionProgram])];
      default:
        return [agent connectionProgram];
    }
}

- (void)update:(id)sender
{
  (void)sender;
  BOOL terminal = [_kind indexOfSelectedItem] == VEConnectTerminal;
  [_wordField setEnabled: terminal];
  [_adviceLabel setStringValue: [self advice]];
  [_snippet setString: [self text]];
  [_copy setEnabled: !terminal || [[self word] length] > 0];
}

- (void)copyText:(id)sender
{
  (void)sender;
  NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
  [pasteboard declareTypes: @[ NSStringPboardType ] owner: nil];
  [pasteboard setString: [self text] forType: NSStringPboardType];
}

- (void)test:(id)sender
{
  (void)sender;
  [_test setEnabled: NO];
  [_result setStringValue: _(@"Testing the connection...")];
  [VEAgentConnectionTest
    testProgram: [[VEAgentController sharedController] connectionProgram]
        handler: ^(BOOL works, NSString *sentence) {
          (void)works;
          [_result setStringValue: sentence];
          [_result setToolTip: sentence];
          [_test setEnabled: YES];
        }];
}

- (void)close:(id)sender
{
  (void)sender;
  [_window orderOut: nil];
}

- (void)show
{
  [_result setStringValue: @""];
  [_result setToolTip: nil];
  [self update: nil];
  [_window center];
  [_window makeKeyAndOrderFront: nil];
}

- (NSWindow *)window
{
  return _window;
}

@end

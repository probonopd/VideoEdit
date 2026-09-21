/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEErrorPanel.h"
#import "VEDialogLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 460.0;
static const CGFloat kDetailHeight = 150.0;
/* Characters per line of the explanation; the labels do not wrap by
 * themselves, so the text is broken up here. */
static const NSUInteger kLineLength = 62;

@implementation VEErrorPanel

@synthesize window = _window;
@synthesize detailsVisible = _detailsVisible;

+ (void)presentError:(NSError *)error
{
  VEErrorPanel *panel = [[self alloc] initWithError: error];
  [panel presentWhenIdle];
}

+ (void)presentMessage:(NSString *)message
           explanation:(NSString *)explanation
                detail:(NSString *)detail
{
  VEErrorPanel *panel = [[self alloc] initWithMessage: message
                                          explanation: explanation
                                               detail: detail];
  [panel presentWhenIdle];
}

- (instancetype)initWithMessage:(NSString *)message
                    explanation:(NSString *)explanation
                         detail:(NSString *)detail
{
  self = [super init];
  if (self != nil)
    {
      _messageText = [(message ?: _(@"Something went wrong.")) copy];
      _explanationText = [(explanation ?: @"") copy];
      _detailText = [detail copy];
      _detailsVisible = NO;

      _window = [[NSWindow alloc]
        initWithContentRect: NSMakeRect(0, 0, kPanelWidth, 120)
                  styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                    backing: NSBackingStoreBuffered
                      defer: YES];
      [_window setTitle: @"VideoEdit"];
      [_window setReleasedWhenClosed: NO];
      [self buildContent];
    }
  return self;
}

/* The three parts of an NSError read as the three parts of the panel:
 * what happened, what it means, and what the machine said. */
- (instancetype)initWithError:(NSError *)error
{
  NSMutableArray<NSString *> *details = [NSMutableArray array];
  NSString *reason = [error localizedFailureReason];
  if ([reason length] > 0)
    [details addObject: reason];
  if (error != nil)
    [details addObject: [NSString stringWithFormat: @"%@ (%ld)",
                         [error domain], (long)[error code]]];
  NSError *underlying = [[error userInfo] objectForKey: NSUnderlyingErrorKey];
  while (underlying != nil)
    {
      [details addObject: [NSString stringWithFormat: @"%@ (%@ %ld)",
                           [underlying localizedDescription],
                           [underlying domain], (long)[underlying code]]];
      underlying = [[underlying userInfo] objectForKey: NSUnderlyingErrorKey];
    }

  return [self initWithMessage: [error localizedDescription]
                   explanation: [error localizedRecoverySuggestion]
                        detail: [details count] > 0
                                  ? [details componentsJoinedByString: @"\n"]
                                  : nil];
}

- (void)dealloc
{
  [_window release];
  [_messageText release];
  [_explanationText release];
  [_detailText release];
  [super dealloc];
}

/* Whole words, so the explanation reads as sentences rather than as one
 * line running out of the panel. */
- (NSArray<NSString *> *)explanationLines
{
  NSMutableArray<NSString *> *lines = [NSMutableArray array];
  NSMutableString *line = [NSMutableString string];
  for (NSString *word in [_explanationText componentsSeparatedByString: @" "])
    {
      if ([word length] == 0)
        continue;
      if ([line length] > 0
          && [line length] + [word length] + 1 > kLineLength)
        {
          [lines addObject: [[line copy] autorelease]];
          [line setString: @""];
        }
      if ([line length] > 0)
        [line appendString: @" "];
      [line appendString: word];
    }
  if ([line length] > 0)
    [lines addObject: [[line copy] autorelease]];
  return lines;
}

/* The content is built from scratch for each state: the layout sizes the
 * window to what is in it, so folding the detail away is a rebuild
 * rather than a resize behind the layout's back. */
- (void)buildContent
{
  /* The theme pulses the default button on a timer and keeps a pointer
   * to it; letting go of the cell first stops it from ticking on a
   * button this rebuild is about to free. */
  [_window setDefaultButtonCell: nil];

  NSView *content =
    [[NSView alloc] initWithFrame: NSMakeRect(0, 0, kPanelWidth, 120)];
  [_window setContentView: content];
  [content release];

  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: content
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: 0];

  NSTextField *message = [VEDialogLayout labelWithString: _messageText];
  [message setFont: METRICS_FONT_SYSTEM_BOLD_13];
  [message sizeToFit];
  [layout addCaption: message];

  for (NSString *line in [self explanationLines])
    [layout addCaption: [VEDialogLayout labelWithString: line]];

  if (_detailsVisible && [_detailText length] > 0)
    {
      CGFloat innerWidth = kPanelWidth - METRICS_CONTENT_SIDE_MARGIN * 2;
      NSScrollView *scroll = [[NSScrollView alloc]
        initWithFrame: NSMakeRect(0, 0, innerWidth, kDetailHeight)];
      [scroll setHasVerticalScroller: YES];
      [scroll setBorderType: NSBezelBorder];
      NSTextView *text = [[NSTextView alloc]
        initWithFrame: NSMakeRect(0, 0, innerWidth, kDetailHeight)];
      [text setEditable: NO];
      [text setString: _detailText];
      [scroll setDocumentView: text];
      [text release];
      [layout addFullWidthView: scroll];
      [scroll release];
    }

  NSButton *okButton = [VEDialogLayout pushButtonWithTitle: _(@"OK")
                                                    target: self
                                                    action: @selector(dismiss:)];
  [okButton setKeyEquivalent: @"\r"];
  NSMutableArray *buttons = [NSMutableArray arrayWithObject: okButton];
  if ([_detailText length] > 0)
    [buttons addObject:
      [VEDialogLayout pushButtonWithTitle: _detailsVisible
                                             ? _(@"Hide Details") : _(@"Details")
                                   target: self
                                   action: @selector(toggleDetails:)]];

  [layout finishInWindow: _window buttons: buttons];
  [layout release];
}

- (void)toggleDetails:(id)sender
{
  (void)sender;
  if ([_detailText length] == 0)
    return;
  _detailsVisible = !_detailsVisible;
  /* The rebuild frees the button whose action is running, so on screen
   * it waits until this click is over. A panel that is not up yet (a
   * test) is rebuilt straight away. */
  if ([_window isVisible])
    [self performSelector: @selector(rebuildAndCenter)
               withObject: nil
               afterDelay: 0.0
                  inModes: @[ NSDefaultRunLoopMode,
                              NSModalPanelRunLoopMode ]];
  else
    [self buildContent];
}

- (void)rebuildAndCenter
{
  [self buildContent];
  [_window center];
  [_window display];
}

- (void)dismiss:(id)sender
{
  (void)sender;
  [NSApp stopModal];
  [_window orderOut: nil];
}

/* Deferred: an error is often reported from inside something else that
 * is still running - a file dialog that is closing, an import finishing
 * on the main thread - and a modal session started from there would nest
 * inside that one. */
- (void)presentWhenIdle
{
  [self performSelector: @selector(runModalAndRelease)
             withObject: nil
             afterDelay: 0.0];
}

- (void)runModalAndRelease
{
  [self runModal];
  [self release];
}

- (void)runModal
{
  [_window center];
  [NSApp runModalForWindow: _window];
  [_window orderOut: nil];
}

- (BOOL)canShowDetails
{
  return [_detailText length] > 0;
}

- (NSString *)messageText
{
  return _messageText;
}

- (NSString *)explanationText
{
  return _explanationText;
}

- (NSString *)detailText
{
  return _detailText;
}

@end

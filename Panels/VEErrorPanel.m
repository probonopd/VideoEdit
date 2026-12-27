/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEErrorPanel.h"
#import "VEDialogLayout.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 500.0;
/* The text stands beside the application's icon. */
static const CGFloat kTextX = METRICS_CONTENT_SIDE_MARGIN + METRICS_ICON_SIDE
                              + METRICS_SPACE_16;
static const CGFloat kDetailHeight = 150.0;

/* Escape says OK too, wherever the keyboard focus is. */
@interface VEErrorWindow : NSWindow
@end

@implementation VEErrorWindow

- (void)sendEvent:(NSEvent *)event
{
  if ([event type] == NSKeyDown
      && [[event charactersIgnoringModifiers] isEqualToString: @"\033"])
    [self performClose: nil];
  else
    [super sendEvent: event];
}

@end

@interface VEErrorPanel () <NSWindowDelegate>
@end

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

      _window = [[VEErrorWindow alloc]
        initWithContentRect: NSMakeRect(0, 0, kPanelWidth, 120)
                  styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                    backing: NSBackingStoreBuffered
                      defer: YES];
      [_window setTitle: @"VideoEdit"];
      [_window setReleasedWhenClosed: NO];
      [_window setDelegate: self];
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
  NSError *underlying = [[error userInfo] objectForKey: NSUnderlyingErrorKey];
  while (underlying != nil)
    {
      [details addObject: [NSString stringWithFormat: @"%@ (%@ %ld)",
                           [underlying localizedDescription],
                           [underlying domain], (long)[underlying code]]];
      underlying = [[underlying userInfo] objectForKey: NSUnderlyingErrorKey];
    }
  /* A number helps in a report beside what was said, not alone. */
  if ([details count] > 0)
    [details addObject: [NSString stringWithFormat: @"%@ (%ld)",
                         [error domain], (long)[error code]]];

  return [self initWithMessage: [error localizedDescription]
                   explanation: [error localizedRecoverySuggestion]
                        detail: [details count] > 0
                                  ? [details componentsJoinedByString: @"\n"]
                                  : nil];
}

- (void)dealloc
{
  [_window setDelegate: nil];
  [_window release];
  [_messageText release];
  [_explanationText release];
  [_detailText release];
  [super dealloc];
}

/* Whole words, so the text reads as sentences rather than as one line
 * running out of the panel. Line breaks in the text stay; a word longer
 * than a line, such as a file name, is broken. */
static NSString *WrappedText(NSString *text, NSFont *font)
{
  CGFloat width = kPanelWidth - kTextX - METRICS_CONTENT_SIDE_MARGIN - 8.0;
  NSDictionary *attributes = @{ NSFontAttributeName: font };
  BOOL (^fits)(NSString *) = ^(NSString *line) {
    return (BOOL)([line sizeWithAttributes: attributes].width <= width);
  };
  NSMutableArray<NSString *> *lines = [NSMutableArray array];
  for (NSString *paragraph in [text componentsSeparatedByString: @"\n"])
    {
      NSString *line = @"";
      for (NSString *piece in [paragraph componentsSeparatedByString: @" "])
        {
          NSString *word = piece;
          if ([word length] == 0)
            continue;
          NSString *longer = [line length] == 0
            ? word : [NSString stringWithFormat: @"%@ %@", line, word];
          if (fits(longer))
            {
              line = longer;
              continue;
            }
          if ([line length] > 0)
            [lines addObject: line];
          while (!fits(word))
            {
              NSUInteger cut = [word length] - 1;
              while (cut > 1 && !fits([word substringToIndex: cut]))
                cut--;
              cut = [word rangeOfComposedCharacterSequenceAtIndex: cut]
                      .location;
              if (cut == 0)
                break;
              [lines addObject: [word substringToIndex: cut]];
              word = [word substringFromIndex: cut];
            }
          line = word;
        }
      if ([line length] > 0)
        [lines addObject: line];
    }
  return [lines componentsJoinedByString: @"\n"];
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
                                    left: kTextX
                              labelWidth: 0];
  layout.minimumHeight = METRICS_ICON_SIDE;

  NSTextField *message = [VEDialogLayout labelWithString:
    WrappedText(_messageText, METRICS_FONT_SYSTEM_BOLD_13)];
  [message setFont: METRICS_FONT_SYSTEM_BOLD_13];
  [message sizeToFit];
  [layout addCaption: message];

  if ([_explanationText length] > 0)
    {
      NSTextField *explanation = [VEDialogLayout labelWithString: @""];
      [explanation setStringValue:
        WrappedText(_explanationText, [explanation font])];
      [explanation sizeToFit];
      [layout addCaption: explanation];
    }

  if (_detailsVisible && [_detailText length] > 0)
    {
      CGFloat innerWidth = kPanelWidth - kTextX - METRICS_CONTENT_SIDE_MARGIN;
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
    {
      NSButton *details =
        [VEDialogLayout pushButtonWithTitle: _detailsVisible
                                               ? _(@"Hide Details") : _(@"Details")
                                     target: self
                                     action: @selector(toggleDetails:)];
      [details setToolTip:
        _(@"What the system or a helper program said, for a report or a "
          @"search")];
      [buttons addObject: details];
    }

  [layout finishInWindow: _window buttons: buttons];
  NSImageView *icon = [[NSImageView alloc] initWithFrame:
    NSMakeRect(METRICS_CONTENT_SIDE_MARGIN,
               NSHeight([content frame]) - METRICS_CONTENT_TOP_MARGIN
                 - METRICS_ICON_SIDE,
               METRICS_ICON_SIDE, METRICS_ICON_SIDE)];
  [icon setImage: [NSApp applicationIconImage]];
  [icon setImageScaling: NSImageScaleProportionallyUpOrDown];
  [content addSubview: icon];
  [icon release];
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

/* The window only goes away; what it was running modally ends with it. */
- (BOOL)windowShouldClose:(id)sender
{
  [self dismiss: sender];
  return NO;
}

/* Deferred: an error is often reported from inside something else that
 * is still running - a file dialog that is closing, an import finishing
 * on the main thread - and a modal session started from there would nest
 * inside that one. */
- (void)presentWhenIdle
{
  [self performSelector: @selector(runModalAndRelease)
             withObject: nil
             afterDelay: 0.0
                inModes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
}

/* One after the other: several errors at once, such as from a disk that
 * went away, must not pile up as panels inside panels. */
- (void)runModalAndRelease
{
  static NSMutableArray<VEErrorPanel *> *waiting = nil;
  /* The timer that led here also belongs to the mode of the panel and is
   * over only when this method is, so it fires again in there. */
  if (_presented)
    return;
  _presented = YES;
  if (waiting != nil)
    {
      [waiting addObject: self];
      [self release];
      return;
    }
  waiting = [[NSMutableArray alloc] initWithObjects: self, nil];
  [self release];
  while ([waiting count] > 0)
    {
      [waiting[0] runModal];
      [waiting removeObjectAtIndex: 0];
    }
  [waiting release];
  waiting = nil;
}

- (void)runModal
{
  [VEDialogLayout runModal: _window];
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

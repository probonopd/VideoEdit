/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEUploadProgressPanel.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VENumberText.h"
#import "VEUploadErrors.h"

@implementation VEUploadProgressPanel
{
  id _target;
}

- (instancetype)initWithTarget:(id)target
{
  self = [super init];
  if (self != nil)
    {
      _target = target;
      [self build];
    }
  return self;
}

- (void)dealloc
{
  [_window setDelegate: nil];
  [_window release];
  [super dealloc];
}

- (NSTextField *)textWithWidth:(CGFloat)width lines:(NSInteger)lines
{
  NSTextField *text = [VEDialogLayout valueLabelWithString: @"" width: width];
  [text setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[text cell] setWraps: YES];
  [[text cell] setLineBreakMode: NSLineBreakByWordWrapping];
  [text setFrameSize: NSMakeSize(width, ceil(lines * 14.0))];
  return text;
}

- (NSButton *)buttonWithTitle:(NSString *)title
                       action:(SEL)action
                      toolTip:(NSString *)toolTip
{
  NSButton *button = [VEDialogLayout pushButtonWithTitle: title
                                                  target: _target
                                                  action: action];
  [button setToolTip: toolTip];
  return button;
}

- (void)build
{
  /* Wide enough for the three buttons of an unfinished upload in German. */
  const CGFloat width = 620.0;
  const CGFloat inner = width - 2 * METRICS_CONTENT_SIDE_MARGIN;
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, width, 100)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: NO];
  [_window setTitle: UL(@"Upload to YouTube")];
  [_window setReleasedWhenClosed: NO];
  [_window setDelegate: self];

  NSView *content = [_window contentView];
  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: content
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: 0];
  _headline = [VEDialogLayout valueLabelWithString: @"" width: inner];
  [layout addCaption: _headline];
  _detail = [self textWithWidth: inner lines: 3];
  [layout addCaption: _detail];
  _bar = [VEDialogLayout progressBarWithWidth: inner];
  [_bar setMinValue: 0.0];
  [_bar setMaxValue: 100.0];
  [layout addFullWidthView: _bar];
  _remaining = [VEDialogLayout valueLabelWithString: @"" width: inner];
  [_remaining setAlignment: NSRightTextAlignment];
  [layout addRowWithLabel: nil controls: @[ _remaining ]];

  _linkField = [VEDialogLayout textFieldWithWidth: inner];
  [_linkField setEditable: NO];
  [_linkField setSelectable: YES];
  [_linkField setToolTip:
    UL(@"The address of the video on YouTube. Whoever has it can watch "
       @"the video, unless it is private.")];
  [layout addFullWidthView: _linkField];
  _note = [self textWithWidth: inner lines: 5];
  [layout addCaption: _note];

  _cancelButton = [self buttonWithTitle: UL(@"Cancel")
                                 action: @selector(cancelOrClose:)
                                toolTip: UL(@"Stop the upload, or close this "
                                            @"window when it is done")];
  _openButton = [self buttonWithTitle: UL(@"Open in Browser")
                               action: @selector(openInBrowser:)
                              toolTip: UL(@"Show the video on YouTube")];
  _linkButton = [self buttonWithTitle: UL(@"Copy Link")
                               action: @selector(copyLink:)
                              toolTip: UL(@"Copy the address of the video, "
                                          @"to paste it into a message")];
  _continueButton = [self buttonWithTitle: UL(@"Continue Upload")
                                   action: @selector(continueUpload:)
                                  toolTip: UL(@"Go on from where the upload "
                                              @"stopped. What has arrived "
                                              @"is not sent again.")];
  _discardButton = [self buttonWithTitle: UL(@"Discard Upload")
                                  action: @selector(discardUpload:)
                                 toolTip: UL(@"Give this upload up. Nothing "
                                             @"of it appears on YouTube.")];
  [layout finishInWindow: _window buttons: @[ _cancelButton, _openButton ]];
  [VEDialogLayout placeAlternateButton: _linkButton inView: content];
  /* These two take the places of the other two. */
  [content addSubview: _continueButton];
  [_continueButton setFrameOrigin: NSMakePoint(
    NSMaxX([_openButton frame]) - NSWidth([_continueButton frame]),
    NSMinY([_openButton frame]))];
  [content addSubview: _discardButton];
  [_discardButton setFrameOrigin: [_linkButton frame].origin];
  [layout release];
  [self setLook: VEUploadProgressLookRunning];
}

- (void)setLook:(VEUploadProgressLook)look
{
  BOOL running = look == VEUploadProgressLookRunning;
  BOOL done = look == VEUploadProgressLookDone;
  BOOL stopped = look == VEUploadProgressLookStopped;
  [_bar setHidden: !running];
  [_remaining setHidden: !running];
  [_linkField setHidden: !done];
  [_openButton setHidden: !done];
  [_linkButton setHidden: !done];
  [_continueButton setHidden: !stopped];
  [_discardButton setHidden: !stopped];
  [_cancelButton setTitle: running ? UL(@"Cancel") : UL(@"Close")];
  [_cancelButton setEnabled: YES];
  /* Return closes a finished upload and never stops a running one. */
  [_cancelButton setKeyEquivalent: done ? @"\r" : @""];
  [_continueButton setKeyEquivalent: stopped ? @"\r" : @""];
  [_window setDefaultButtonCell:
    done ? [_cancelButton cell] : stopped ? [_continueButton cell] : nil];
  if (!running)
    [_remaining setStringValue: @""];
  if (!done)
    [_linkField setStringValue: @""];
}

- (void)setFraction:(double)fraction
{
  if (fraction < 0.0)
    {
      [_bar setIndeterminate: YES];
      [_bar startAnimation: nil];
      return;
    }
  [_bar stopAnimation: nil];
  [_bar setIndeterminate: NO];
  [_bar setDoubleValue: fraction * 100.0];
  /* The moving piece of "how long is not known" stays otherwise, when the
   * value is the one the bar had before. */
  [_bar setNeedsDisplay: YES];
}

/* The close box means what the button means. */
- (BOOL)windowShouldClose:(id)window
{
  (void)window;
  [_target performSelector: @selector(cancelOrClose:) withObject: self];
  return NO;
}

+ (NSString *)textForRemainingTime:(NSTimeInterval)seconds
{
  if (seconds < 0.0)
    return @"";
  if (seconds < 7.5)
    return UL(@"A few seconds left");
  if (seconds < 57.5)
    return [NSString stringWithFormat: UL(@"About %ld seconds left"),
                     5 * lround(seconds / 5.0)];
  if (seconds < 90.0)
    return UL(@"About a minute left");
  long minutes = lround(seconds / 60.0);
  if (minutes < 60)
    return [NSString stringWithFormat: UL(@"About %ld minutes left"), minutes];
  return [NSString stringWithFormat: UL(@"About %ld h %ld min left"),
                   minutes / 60, minutes % 60];
}

+ (NSString *)textForBytes:(unsigned long long)bytes
{
  double megabytes = (double)bytes / 1e6;
  if (megabytes < 10.0)
    return [VENumberText stringWithFormat: UL(@"%.1f MB"), megabytes];
  if (megabytes < 1000.0)
    return [NSString stringWithFormat: UL(@"%.0f MB"), megabytes];
  return [VENumberText stringWithFormat: UL(@"%.1f GB"), megabytes / 1000.0];
}

@end

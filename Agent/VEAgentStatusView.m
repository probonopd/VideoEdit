/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentStatusView.h"
#import "AppearanceMetrics.h"
#import "VEAgentController.h"
#import "VEDialogLayout.h"

/* Long enough to be read after looking up from the picture. */
static const NSTimeInterval kNoticeSeconds = 8.0;

@implementation VEAgentStatusView
{
  /* Subviews, which the view owns. */
  NSButton *_status;
  NSTextField *_notice;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame: frame];
  if (self == nil)
    return nil;
  _status = [VEDialogLayout pushButtonWithTitle: @""
                                         target: nil
                                         action: @selector (showPreferences:)];
  [_status setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [self addSubview: _status];
  _notice = [VEDialogLayout transparentLabelWithString: @""];
  [_notice setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[_notice cell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [self addSubview: _notice];

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver: self
             selector: @selector (statusDidChange:)
                 name: VEAgentStatusDidChangeNotification
               object: nil];
  [center addObserver: self
             selector: @selector (agentDidChangeFilm:)
                 name: VEAgentDidChangeFilmNotification
               object: nil];
  [self statusDidChange: nil];
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [super dealloc];
}

- (void)statusDidChange:(NSNotification *)notification
{
  (void)notification;
  VEAgentController *controller = [VEAgentController sharedController];
  NSString *problem = controller.problem;
  [_status setTitle: problem == nil ? _(@"AI Agent Control: On")
                                    : _(@"AI Agent Control: Not Connected")];
  [_status setToolTip: problem != nil ? problem :
    _(@"An AI agent on this computer can read this film and change it. Every "
      @"change can be undone. Click to turn this off in the Preferences.")];
  [_status sizeToFit];
  [self setHidden: !controller.serving && problem == nil];
  [self hideNotice];
  [self placeSubviews];
}

- (void)placeSubviews
{
  NSRect bounds = [self bounds];
  CGFloat width = MIN (NSWidth ([_status frame]), NSWidth (bounds));
  [_status setFrame: NSMakeRect (0,
    floor ((NSHeight (bounds) - METRICS_BUTTON_HEIGHT) / 2), width,
    METRICS_BUTTON_HEIGHT)];
  CGFloat x = width + METRICS_SPACE_12;
  CGFloat height = NSHeight ([_notice frame]);
  [_notice setFrame: NSMakeRect (x, floor ((NSHeight (bounds) - height) / 2),
    MAX (0, NSWidth (bounds) - x), height)];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  (void)oldSize;
  [self placeSubviews];
}

- (void)agentDidChangeFilm:(NSNotification *)notification
{
  if ([[[self window] windowController] document] != [notification object])
    return;
  NSString *text = [NSString stringWithFormat: _(@"AI agent: %@"),
    [notification userInfo][@"label"]];
  [_notice setStringValue: text];
  [_notice setToolTip: text];
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector (hideNotice)
                                             object: nil];
  [self performSelector: @selector (hideNotice)
             withObject: nil
             afterDelay: kNoticeSeconds];
}

- (void)hideNotice
{
  [_notice setStringValue: @""];
  [_notice setToolTip: nil];
}

/* A request that is due keeps the view alive beyond its window. */
- (void)viewWillMoveToWindow:(NSWindow *)window
{
  [super viewWillMoveToWindow: window];
  if (window == nil)
    [NSObject cancelPreviousPerformRequestsWithTarget: self];
}

- (NSString *)statusText
{
  return [self isHidden] ? @"" : [_status title];
}

- (NSString *)noticeText
{
  return [_notice stringValue];
}

@end

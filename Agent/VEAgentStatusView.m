/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentStatusView.h"
#import "AppearanceMetrics.h"
#import "VEAgentController.h"
#import "VEAgentJobs.h"
#import "VEDialogLayout.h"

/* Long enough to be read after looking up from the picture. */
static const NSTimeInterval kNoticeSeconds = 8.0;
static const CGFloat kBarWidth = 100.0;
static const CGFloat kBarHeight = 12.0;

@implementation VEAgentStatusView
{
  /* Subviews, which the view owns. */
  NSButton *_status;
  NSTextField *_notice;
  NSTextField *_jobLabel;
  NSProgressIndicator *_jobBar;
  NSButton *_cancel;
  /* The job that Cancel stops. */
  NSString *_job;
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
  _jobLabel = [VEDialogLayout transparentLabelWithString: @""];
  [_jobLabel setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[_jobLabel cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [self addSubview: _jobLabel];
  _jobBar = [VEDialogLayout progressBarWithWidth: kBarWidth];
  [_jobBar setIndeterminate: NO];
  [_jobBar setMinValue: 0.0];
  [_jobBar setMaxValue: 1.0];
  [self addSubview: _jobBar];
  _cancel = [VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                         target: self
                                         action: @selector (cancelJob:)];
  [_cancel setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [_cancel sizeToFit];
  [_cancel setToolTip:
    _(@"Stop what the AI agent has started. The film stays as it is, and an "
      @"unfinished export is removed.")];
  [self addSubview: _cancel];

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver: self
             selector: @selector (statusDidChange:)
                 name: VEAgentStatusDidChangeNotification
               object: nil];
  [center addObserver: self
             selector: @selector (agentDidChangeFilm:)
                 name: VEAgentDidChangeFilmNotification
               object: nil];
  [center addObserver: self
             selector: @selector (jobsDidChange:)
                 name: VEAgentJobsDidChangeNotification
               object: nil];
  [self statusDidChange: nil];
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_job release];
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
  [self showJob];
}

- (void)placeSubviews
{
  NSRect bounds = [self bounds];
  CGFloat width = MIN (NSWidth ([_status frame]), NSWidth (bounds));
  [_status setFrame: NSMakeRect (0,
    floor ((NSHeight (bounds) - METRICS_BUTTON_HEIGHT) / 2), width,
    METRICS_BUTTON_HEIGHT)];
  CGFloat x = width + METRICS_SPACE_12;
  if (_job != nil)
    x = [self placeJobFrom: x];
  CGFloat height = NSHeight ([_notice frame]);
  [_notice setFrame: NSMakeRect (x, floor ((NSHeight (bounds) - height) / 2),
    MAX (0, NSWidth (bounds) - x), height)];
}

/* The bar and the button keep their place in a narrow window, the text gives
 * way. Returns where they end. */
- (CGFloat)placeJobFrom:(CGFloat)x
{
  NSRect bounds = [self bounds];
  CGFloat height = NSHeight ([_jobLabel frame]);
  CGFloat rest = kBarWidth + NSWidth ([_cancel frame]) + 2 * METRICS_SPACE_8;
  CGFloat width = MIN (ceil ([[_jobLabel cell] cellSize].width),
                       MAX (0, NSWidth (bounds) - x - rest));
  [_jobLabel setFrame: NSMakeRect (x, floor ((NSHeight (bounds) - height) / 2),
                                   width, height)];
  x += width + METRICS_SPACE_8;
  [_jobBar setFrame: NSMakeRect (x,
    floor ((NSHeight (bounds) - kBarHeight) / 2), kBarWidth, kBarHeight)];
  x += kBarWidth + METRICS_SPACE_8;
  [_cancel setFrame: NSMakeRect (x,
    floor ((NSHeight (bounds) - METRICS_BUTTON_HEIGHT) / 2),
    NSWidth ([_cancel frame]), METRICS_BUTTON_HEIGHT)];
  return NSMaxX ([_cancel frame]) + METRICS_SPACE_12;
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

#pragma mark - What is running

- (void)jobsDidChange:(NSNotification *)notification
{
  (void)notification;
  [self showJob];
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector (showJob)
                                             object: nil];
  if (_job == nil && [self window] != nil)
    [self performSelector: @selector (showJob) withObject: nil
               afterDelay: [VEAgentJobs secondsBeforeShown] + 0.05];
}

- (void)showJob
{
  /* In every window: the one of its film can be covered or closed. */
  NSDictionary *job = [[VEAgentJobs sharedJobs] shownJob];

  BOOL cancelling = [job[@"cancelling"] boolValue];
  NSString *text = job == nil ? @"" : job[@"title"];
  if (cancelling)
    text = _(@"Stopping...");
  else if ([job[@"more"] unsignedIntegerValue] > 0)
    text = [NSString stringWithFormat: _(@"%@, and %lu more"), text,
                     [job[@"more"] unsignedLongValue]];
  [_job autorelease];
  _job = [job[@"job"] copy];
  [_jobBar setDoubleValue: [job[@"progress"] doubleValue]];
  [_cancel setEnabled: !cancelling];
  for (NSView *view in @[ _jobLabel, _jobBar, _cancel ])
    [view setHidden: job == nil];
  if (![[_jobLabel stringValue] isEqualToString: text])
    {
      [_jobLabel setStringValue: text];
      [_jobLabel setToolTip: text];
    }
  [self placeSubviews];
  [self setNeedsDisplay: YES];
}

- (void)cancelJob:(id)sender
{
  (void)sender;
  if (_job != nil)
    [[VEAgentJobs sharedJobs] cancelJobByUser: _job];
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

- (NSString *)jobText
{
  return [_jobLabel stringValue];
}

- (NSString *)noticeText
{
  return [_notice stringValue];
}

@end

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
/* A click that was meant for the question before is not an answer. */
static const NSTimeInterval kAnswerAfter = 0.6;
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
  NSButton *_allow;
  NSButton *_refuse;
  /* The job that Cancel stops and that the answer is for. */
  NSString *_job;
  BOOL _asking;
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
  _allow = [VEDialogLayout pushButtonWithTitle: _(@"Allow")
                                        target: self
                                        action: @selector (answer:)];
  [_allow setToolTip:
    _(@"Files directly in this folder may be imported until the AI agent "
      @"disconnects. Folders inside it are asked about separately.")];
  _refuse = [VEDialogLayout pushButtonWithTitle: _(@"Do Not Allow")
                                         target: self
                                         action: @selector (answer:)];
  [_refuse setToolTip:
    _(@"Nothing is imported, and this AI agent cannot ask for the folder "
      @"again.")];
  for (NSButton *button in @[ _allow, _refuse ])
    {
      [button setFont: METRICS_FONT_SYSTEM_REGULAR_11];
      [button sizeToFit];
      [self addSubview: button];
    }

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
    _(@"An AI agent on this computer can read this film and change it, save "
      @"the project, write new files and import media. Its changes to the "
      @"film can be undone, the files it writes stay. Click to turn this off "
      @"in the Preferences.")];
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

/* The bar and the buttons keep their place in a narrow window, the text gives
 * way. Returns where they end. */
- (CGFloat)placeJobFrom:(CGFloat)x
{
  NSRect bounds = [self bounds];
  CGFloat height = NSHeight ([_jobLabel frame]);
  NSArray<NSView *> *parts = _asking ? @[ _allow, _refuse ]
                                     : @[ _jobBar, _cancel ];
  CGFloat rest = 0.0;
  for (NSView *part in parts)
    rest += NSWidth ([part frame]) + METRICS_SPACE_8;
  CGFloat width = MIN (ceil ([[_jobLabel cell] cellSize].width),
                       MAX (0, NSWidth (bounds) - x - rest));
  [_jobLabel setFrame: NSMakeRect (x, floor ((NSHeight (bounds) - height) / 2),
                                   width, height)];
  x += width;
  for (NSView *part in parts)
    {
      CGFloat high = part == _jobBar ? kBarHeight : METRICS_BUTTON_HEIGHT;
      x += METRICS_SPACE_8;
      [part setFrame: NSMakeRect (x, floor ((NSHeight (bounds) - high) / 2),
                                  NSWidth ([part frame]), high)];
      x += NSWidth ([part frame]);
    }
  return x + METRICS_SPACE_12;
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
  BOOL asking = job[@"explanation"] != nil;
  if (asking && (![_job isEqual: job[@"job"]]
                 || ![[_jobLabel stringValue] isEqualToString: text]))
    [self letAnswerSoon];
  _asking = asking;
  [_job autorelease];
  _job = [job[@"job"] copy];
  [_jobBar setDoubleValue: [job[@"progress"] doubleValue]];
  [_cancel setEnabled: !cancelling];
  [_jobLabel setHidden: job == nil];
  for (NSView *view in @[ _jobBar, _cancel ])
    [view setHidden: job == nil || asking];
  for (NSView *view in @[ _allow, _refuse ])
    [view setHidden: !asking];
  if (![[_jobLabel stringValue] isEqualToString: text])
    [_jobLabel setStringValue: text];
  [_jobLabel setToolTip: asking ? job[@"explanation"] : text];
  [self placeSubviews];
  [self setNeedsDisplay: YES];
}

- (void)letAnswerSoon
{
  [_allow setEnabled: NO];
  [_refuse setEnabled: NO];
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector (letAnswer)
                                             object: nil];
  [self performSelector: @selector (letAnswer) withObject: nil
             afterDelay: kAnswerAfter];
}

- (void)letAnswer
{
  [_allow setEnabled: YES];
  [_refuse setEnabled: YES];
}

- (void)answer:(id)sender
{
  if (_job != nil && _asking)
    [[VEAgentJobs sharedJobs] answerQuestionOfJob: _job
                                          allowed: sender == _allow];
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

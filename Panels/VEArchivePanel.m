/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEArchivePanel.h"
#import "AppearanceMetrics.h"
#import "VEArchiveWriter.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VENumberText.h"

static const NSTimeInterval kProgressInterval = 0.25;

@interface VEArchivePanel () <NSWindowDelegate>
@end

@implementation VEArchivePanel
{
  NSWindow *_window;
  NSTextField *_statusLabel;
  NSTextField *_amountLabel;
  NSProgressIndicator *_progressBar;
  NSButton *_cancelButton;
  NSButton *_revealButton;
  VEArchiveWriter *_writer;
  NSTimer *_progressTimer;
}

@synthesize window = _window;

+ (VEArchivePanel *)archiveProject:(VEProject *)project
                        projectURL:(NSURL *)projectURL
                        archiveURL:(NSURL *)archiveURL
{
  VEArchivePanel *panel = [[[self alloc] init] autorelease];
  VEArchiveWriter *writer =
    [VEArchiveWriter writerWithProject: project
                            projectURL: projectURL
                            archiveURL: archiveURL];
  panel->_writer = writer;
  [panel buildWindow];
  [panel start];
  return panel;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_window setDelegate: nil];
  [_window release];
  [_statusLabel release];
  [_amountLabel release];
  [_progressBar release];
  [_cancelButton release];
  [_revealButton release];
  [_writer release];
  [super dealloc];
}

- (void)buildWindow
{
  const CGFloat width = METRICS_ALERT_MIN_WIDTH;
  const CGFloat innerWidth = width - METRICS_CONTENT_SIDE_MARGIN * 2;
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, width, 100)
              styleMask: NSTitledWindowMask | NSClosableWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [_window setTitle: _(@"Archive Project")];
  [_window setDelegate: self];
  [_window setReleasedWhenClosed: NO];

  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: [_window contentView]
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: 0];
  _statusLabel = [[VEDialogLayout
    valueLabelWithString: _(@"Packing the project and its media...")
                   width: innerWidth] retain];
  [layout addCaption: _statusLabel];

  NSTextField *destination = [VEDialogLayout
    valueLabelWithString: [_writer.archiveURL path] width: innerWidth];
  [destination setFont: METRICS_FONT_SYSTEM_REGULAR_11];
  [[destination cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [layout addCaption: destination];

  _progressBar = [[VEDialogLayout progressBarWithWidth: innerWidth] retain];
  [_progressBar setMinValue: 0.0];
  [_progressBar setMaxValue: 1.0];
  [_progressBar setIndeterminate: NO];
  [layout addFullWidthView: _progressBar];

  _amountLabel = [[VEDialogLayout valueLabelWithString: @""
                                                 width: innerWidth] retain];
  [layout addRowWithLabel: nil controls: @[ _amountLabel ]];

  _cancelButton = [[VEDialogLayout pushButtonWithTitle: _(@"Cancel")
    target: self action: @selector(cancelOrClose:)] retain];
  [_cancelButton setKeyEquivalent: @"\e"];
  [_cancelButton setToolTip:
    _(@"Stop archiving; nothing is left of the unfinished archive")];
  _revealButton = [[VEDialogLayout pushButtonWithTitle: _(@"Show in Folder")
    target: self action: @selector(revealArchive:)] retain];
  [_revealButton setToolTip: _(@"Show where the archive is")];
  [_revealButton setEnabled: NO];
  [layout finishInWindow: _window buttons: @[ _cancelButton ]];
  [VEDialogLayout placeAlternateButton: _revealButton
                                inView: [_window contentView]];
  [layout release];
}

- (BOOL)isArchiving
{
  return _progressTimer != nil;
}

- (void)start
{
  /* Until the window is closed; the timer keeps it too. */
  [self retain];
  _writer.completionHandler = ^(NSURL *url, NSError *error) {
    [self archivingEndedWithError: error];
  };
  /* A name left behind by an application that ended would never go. */
  [[NSNotificationCenter defaultCenter]
    addObserver: self selector: @selector(applicationWillTerminate:)
           name: NSApplicationWillTerminateNotification object: nil];
  _progressTimer =
    [NSTimer scheduledTimerWithTimeInterval: kProgressInterval
                                     target: self
                                   selector: @selector(showProgress:)
                                   userInfo: nil
                                    repeats: YES];
  [[NSRunLoop currentRunLoop] addTimer: _progressTimer
                               forMode: NSModalPanelRunLoopMode];
  [_writer start];
  [_window center];
  [_window makeKeyAndOrderFront: nil];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
  (void)notification;
  if (![self isArchiving])
    return;
  [_writer cancel];
  [_writer waitUntilFinished];
}

- (void)showProgress:(NSTimer *)timer
{
  (void)timer;
  double total = _writer.totalBytes;
  double done = _writer.progress * total;
  [_progressBar setDoubleValue: _writer.progress];
  [_amountLabel setStringValue: total < 1e9
    ? [NSString stringWithFormat: _(@"%.0f of %.0f MB"), done / 1e6,
                                  total / 1e6]
    : [VENumberText stringWithFormat: _(@"%.1f of %.1f GB"), done / 1e9,
                                  total / 1e9]];
}

- (void)archivingEndedWithError:(NSError *)error
{
  [_progressTimer invalidate];
  _progressTimer = nil;
  if (error != nil)
    {
      [_window close];
      if ([error code] != VEArchiveErrorCancelled)
        [VEErrorPanel presentMessage: _(@"The project could not be archived.")
                         explanation: [error localizedDescription]
                              detail: [error localizedRecoverySuggestion]];
      return;
    }
  [_statusLabel setStringValue: _(@"The project was archived")];
  [_amountLabel setStringValue: @""];
  [_progressBar setDoubleValue: 1.0];
  [_cancelButton setTitle: _(@"Close")];
  [_cancelButton setToolTip: _(@"Close this window")];
  [_cancelButton setKeyEquivalent: @"\r"];
  [_cancelButton setEnabled: YES];
  [_revealButton setEnabled: YES];
}

- (void)cancelOrClose:(id)sender
{
  (void)sender;
  if (![self isArchiving])
    {
      [_window close];
      return;
    }
  [_cancelButton setEnabled: NO];
  [_statusLabel setStringValue: _(@"Stopping...")];
  [_writer cancel];
}

- (void)revealArchive:(id)sender
{
  (void)sender;
  /* Without the folder the file manager shows the top of the disk. */
  NSString *path = [_writer.archiveURL path];
  [[NSWorkspace sharedWorkspace] selectFile: path
    inFileViewerRootedAtPath: [path stringByDeletingLastPathComponent]];
}

/* Closing the window means what its button means at that time. */
- (BOOL)windowShouldClose:(id)window
{
  if (![self isArchiving])
    return YES;
  if ([_cancelButton isEnabled])
    [self cancelOrClose: window];
  return NO;
}

- (void)windowWillClose:(NSNotification *)notification
{
  (void)notification;
  /* The theme animates the default button for as long as it is one. */
  [_window setDefaultButtonCell: nil];
  [self autorelease];
}

@end

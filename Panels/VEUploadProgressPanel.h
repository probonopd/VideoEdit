/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

typedef NS_ENUM(NSInteger, VEUploadProgressLook)
{
  /* A bar and Cancel. */
  VEUploadProgressLookRunning = 0,
  /* The link, Copy Link, Open in Browser and Close. */
  VEUploadProgressLookDone,
  /* Continue, Discard and Close. */
  VEUploadProgressLookStopped
};

/* The window that shows an upload on its way and, at the end, its link.
 * It only shows; VEUploadCoordinator decides. */
@interface VEUploadProgressPanel : NSObject <NSWindowDelegate>

- (instancetype)initWithTarget:(id)target;

@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) NSTextField *headline;
@property (nonatomic, readonly) NSTextField *detail;
@property (nonatomic, readonly) NSTextField *remaining;
@property (nonatomic, readonly) NSTextField *linkField;
@property (nonatomic, readonly) NSTextField *note;
@property (nonatomic, readonly) NSProgressIndicator *bar;
/* Sends cancelOrClose: */
@property (nonatomic, readonly) NSButton *cancelButton;
/* openInBrowser:, copyLink:, continueUpload:, discardUpload: */
@property (nonatomic, readonly) NSButton *openButton;
@property (nonatomic, readonly) NSButton *linkButton;
@property (nonatomic, readonly) NSButton *continueButton;
@property (nonatomic, readonly) NSButton *discardButton;

- (void)setLook:(VEUploadProgressLook)look;
/* Negative: it cannot be told how far it is. */
- (void)setFraction:(double)fraction;

/* "About 5 minutes left", in the steps people think in. */
+ (NSString *)textForRemainingTime:(NSTimeInterval)seconds;
+ (NSString *)textForBytes:(unsigned long long)bytes;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VECaptureSession.h"
#import "VEGlobalShortcut.h"

@class VECaptureController;

typedef NS_ENUM(NSInteger, VECaptureState)
{
  VECaptureStateIdle = 0,
  VECaptureStateCountdown,
  VECaptureStateRecording,
  VECaptureStatePaused,
  /* The files are being completed. */
  VECaptureStateFinishing
};

@protocol VECaptureControllerDelegate <NSObject>
/* Several times a second while something goes on. */
- (void)captureDidChange:(VECaptureController *)capture;
/* The recording is nil when there is none: it was cancelled (no problem
 * either) or could not be kept. The problem says in a sentence what went
 * wrong, also when most of the recording is there. */
- (void)capture:(VECaptureController *)capture
  didEndWithRecording:(VERecording *)recording
              problem:(NSString *)problem;
@end

/* One recording from the countdown to the finished files: takes the
 * windows of VideoEdit out of the way, counts down, follows a window that
 * moves, draws the outline and the small control, listens to the shortcuts,
 * writes down clicks and shortcuts and watches for what can go wrong. */
@interface VECaptureController : NSObject

- (instancetype)initWithSetup:(VECaptureSetup *)setup
                         path:(NSString *)path
                    countdown:(int)seconds
                     delegate:(id<VECaptureControllerDelegate>)delegate;

/* NO, with the reason, when it cannot even begin. */
- (BOOL)start:(NSError **)error;
/* Pauses or goes on. */
- (void)togglePause:(id)sender;
/* Ends the recording, or leaves the countdown without one. */
- (void)stop:(id)sender;

@property (nonatomic, readonly) VECaptureState state;
@property (nonatomic, readonly) VECaptureSession *session;
/* The time of the film as hours, minutes and seconds. */
- (NSString *)timeText;

/* The shortcuts, which can be changed in the preferences. */
+ (VEShortcut *)stopShortcut;
+ (VEShortcut *)pauseShortcut;
+ (void)setStopShortcut:(VEShortcut *)shortcut;
+ (void)setPauseShortcut:(VEShortcut *)shortcut;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEScreenPixels;

/* Where the control of a recording stands. */
typedef NS_ENUM(NSInteger, VEControlPlace)
{
  /* Beside what is recorded, or on a monitor that is not recorded. */
  VEControlPlaceBeside = 0,
  /* In a free part of the desktop's menu bar. The film shows the bare bar
   * there. */
  VEControlPlaceMenuBar,
  /* In the upper right corner, and in the film. */
  VEControlPlaceCorner
};

/* The way to stop that is on the screen for as long as something of the
 * screen is recorded: a red button with the time, and Pause beside it. */
@interface VECaptureControl : NSObject

- (instancetype)initWithTarget:(id)target
                   pauseAction:(SEL)pauseAction
                    stopAction:(SEL)stopAction;

/* Chooses the place for something that is recorded, in pixels from the top
 * left of the screen, without showing anything. To be asked while the menu
 * bar is as it will be during the recording. */
- (VEControlPlace)chooseForFrame:(NSRect)frame;
@property (nonatomic, readonly) VEControlPlace place;

/* All of it, and the red button alone, in pixels of the screen. */
@property (nonatomic, readonly) NSRect frame;
- (NSRect)stopFrame;

/* What was on the screen there when a place in the menu bar was chosen that
 * is in the picture, and where that is in the picture, with even numbers.
 * Nil when the control is beside the picture or is to be seen in it. */
@property (nonatomic, readonly) VEScreenPixels *cover;
@property (nonatomic, readonly) NSPoint coverOrigin;

- (void)show;
/* The same for a window that was moved: goes out of its way. */
- (void)followFrame:(NSRect)frame;
/* Above windows that came later. */
- (void)raise;
- (void)hide;
- (void)showTime:(NSString *)time level:(double)level paused:(BOOL)paused;
- (NSWindow *)window;

/* The place for something of a size beside a frame, NSZeroRect for none. */
+ (NSRect)placeForSize:(NSSize)size
                beside:(NSRect)frame
              monitors:(NSArray<NSValue *> *)monitors;

@end

/* The countdown: the red button, large, in the middle of what will be
 * recorded, so that one has seen how to stop before it begins. */
@interface VECountdownPlate : NSObject

- (instancetype)initWithTarget:(id)target action:(SEL)action;
/* The middle of a frame in pixels of the screen. */
- (void)showNumber:(int)number shortcut:(NSString *)shortcut
            within:(NSRect)frame;
/* Shrinks into a place in pixels of the screen, and stays there until it is
 * hidden. The flight takes no longer than the time that is left, and there
 * is none where the desktop is set to reduced motion. */
- (void)flyTo:(NSRect)place within:(double)seconds;
+ (double)secondsOfFlight;
/* Returns when the server has taken it off the screen. */
- (void)hide;
- (BOOL)isVisible;

@end

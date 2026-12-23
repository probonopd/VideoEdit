/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEXConnection;

/* What VideoEdit shows on the screen around a recording. None of these
 * windows ever takes the keyboard away from the application that is
 * shown. */

/* Takes the windows of VideoEdit and its menu off the screen when it is
 * made, and puts them back with -show. */
@interface VEHiddenWindows : NSObject
- (void)show;
@end

/* A message in the middle of a part of the screen: the countdown, or what
 * to do with the mouse. */
@interface VECaptureMessage : NSObject

/* The big line may be nil. The frame is in pixels from the top left of the
 * screen; atTop puts the message to its upper edge. */
- (void)showBig:(NSString *)big
           text:(NSString *)text
         within:(NSRect)frame
          atTop:(BOOL)atTop;
- (void)hide;
- (BOOL)isVisible;

@end

/* The time, the level of the microphone, Pause and Stop, beside what is
 * recorded. */
@interface VECaptureControl : NSObject

- (instancetype)initWithTarget:(id)target
                   pauseAction:(SEL)pauseAction
                    stopAction:(SEL)stopAction;

/* Outside of the frame, below, above or beside it, where one of the
 * monitors has room. NO, and nothing shown, when there is none. */
- (BOOL)showBeside:(NSRect)frame;
- (void)showTime:(NSString *)time level:(double)level paused:(BOOL)paused;
- (void)hide;
- (NSWindow *)window;

/* The place for something of a size beside a frame, NSZeroRect for none. */
+ (NSRect)placeForSize:(NSSize)size
                beside:(NSRect)frame
              monitors:(NSArray<NSValue *> *)monitors;

@end

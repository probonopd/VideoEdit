/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The buttons that end and interrupt a recording. They work with the first
 * click, while another application is in front, and draw themselves, so that
 * Stop looks the same as a large plate in the middle of the screen, on its
 * way to the menu bar and in it. */
@interface VECaptureButton : NSButton

/* Red, with the sign for Stop and the time behind its title. */
+ (instancetype)stopButtonWithTarget:(id)target action:(SEL)action;
/* A thin outline, for what stands beside it in a menu bar. */
+ (instancetype)plainButtonWithTitle:(NSString *)title
                              target:(id)target action:(SEL)action;

/* How round its corners are. */
+ (CGFloat)radiusForHeight:(CGFloat)height;

/* The width that is enough for everything it will say. */
- (CGFloat)widthForHeight:(CGFloat)height;

/* Behind the title of the red button; nil for none. */
@property (nonatomic, copy) NSString *time;
/* Not red but yellow, and says that nothing is recorded. */
@property (nonatomic, assign) BOOL paused;
/* The large plate: the seconds that are left, and the shortcut. */
@property (nonatomic, copy) NSString *number;
@property (nonatomic, copy) NSString *shortcut;
/* The color of the text and the outline of a plain button. */
@property (nonatomic, retain) NSColor *ink;

@end

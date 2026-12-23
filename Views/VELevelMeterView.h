/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* How loud a microphone is: green, yellow from -12 dB on, red just below
 * the point where the sound is cut off. A thin line stays for a while at
 * the loudest moment. */
@interface VELevelMeterView : NSView

/* The peak in dB, 0 is the loudest there is; -INFINITY for silence. */
- (void)showLevel:(double)level;
/* Grey, for no microphone. */
- (void)clear;

/* Stands in place of the bar, for example that there is no microphone. */
@property (nonatomic, copy) NSString *message;

/* The part of the bar that is lit, 0 to 1. */
@property (nonatomic, readonly) double lit;
+ (double)partForLevel:(double)level;

@end

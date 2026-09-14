/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Thin scrubber bar: rounded translucent track, blue progress fill up to
 * the current value, small handle knob. Drags send the action continuously
 * (target/action stored directly, not on an NSCell). */
@interface VETransportBar : NSView

@property (nonatomic, assign) double minValue;
@property (nonatomic, assign) double maxValue;
@property (nonatomic, assign) double doubleValue;
@property (nonatomic, assign) id target;
@property (nonatomic, assign) SEL action;
@property (nonatomic, assign, getter=isEnabled) BOOL enabled;

@end
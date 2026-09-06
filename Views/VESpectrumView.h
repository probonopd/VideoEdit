/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@interface VESpectrumView : NSView

@property (nonatomic, readonly) NSInteger bandCount;
@property (nonatomic, assign) CGFloat barSpacing;
@property (nonatomic, assign) CGFloat barCornerRadius;
@property (nonatomic, retain) NSColor *barColor;
@property (nonatomic, retain) NSColor *backgroundColor;

- (instancetype)initWithBandCount:(NSInteger)bandCount;

- (void)updateFrequencyBands:(NSArray<NSNumber *> *)bands;

@end

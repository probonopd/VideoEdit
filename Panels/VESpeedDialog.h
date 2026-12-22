/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Asks how fast clips should play, either as a speed or as the time they
 * should take; typing one shows the other. For several clips the time is
 * what they take together. */
@interface VESpeedDialog : NSObject <NSTextFieldDelegate>
{
  NSPanel *_panel;
  NSTextField *_speedField;
  NSTextField *_durationField;
  NSTextField *_problemLabel;
  NSButton *_keepsPitchBox;
  NSButton *_okButton;
  double _speed;
  double _sourceSeconds;
  double _minimumSpeed;
  double _maximumSpeed;
  double _fps;
}

/* sourceSeconds is how long the clips are at normal speed. */
- (instancetype)initWithSpeed:(double)speed
                   keepsPitch:(BOOL)keepsPitch
                sourceSeconds:(double)sourceSeconds
                    clipCount:(NSUInteger)clipCount
                 minimumSpeed:(double)minimumSpeed
                 maximumSpeed:(double)maximumSpeed
                          fps:(double)fps;

/* NO when the user canceled. */
- (BOOL)runModal;

@property (nonatomic, readonly) double speed;
@property (nonatomic, readonly) BOOL keepsPitch;

@property (nonatomic, readonly) NSTextField *speedField;
@property (nonatomic, readonly) NSTextField *durationField;
@property (nonatomic, readonly) NSButton *okButton;

@end

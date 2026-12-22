/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Asks how long photos, titles or freeze frames should be seen. With
 * several clips the time is for each of them. */
@interface VEDurationDialog : NSObject <NSTextFieldDelegate>
{
  NSPanel *_panel;
  NSTextField *_field;
  NSTextField *_problemLabel;
  NSButton *_okButton;
  double _seconds;
  double _minimum;
  double _maximum;
  double _fps;
}

- (instancetype)initWithSeconds:(double)seconds
                      clipCount:(NSUInteger)clipCount
                        minimum:(double)minimum
                        maximum:(double)maximum
                            fps:(double)fps;

/* NO when the user canceled. */
- (BOOL)runModal;

@property (nonatomic, readonly) double seconds;

@property (nonatomic, readonly) NSTextField *field;
@property (nonatomic, readonly) NSButton *okButton;

@end

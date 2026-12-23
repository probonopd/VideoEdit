/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Asks for any frame size, in pixels. */
@interface VEFrameSizeDialog : NSObject <NSTextFieldDelegate>
{
  NSPanel *_panel;
  NSTextField *_widthField;
  NSTextField *_heightField;
  NSTextField *_problemLabel;
  NSButton *_okButton;
  NSSize _size;
}

/* What was typed last that can be a frame. Codecs store the color of four
 * pixels together, so both numbers are even: an odd one is refused. */
@property (nonatomic, readonly) NSSize size;
@property (nonatomic, readonly) NSTextField *widthField;
@property (nonatomic, readonly) NSTextField *heightField;
@property (nonatomic, readonly) NSButton *okButton;

- (instancetype)initWithSize:(NSSize)size;

/* YES when OK was pressed. */
- (BOOL)runModal;

@end

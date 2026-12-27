/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Every dialog builds its controls through this class so that control
 * sizes and spacing come from AppearanceMetrics.h in one place instead of
 * per-dialog hand-tuned frames.
 *
 * Instances stack rows top-down. Rows are first placed below y = 0 and
 * moved into place once the stack has been measured, because in AppKit's
 * y-up coordinates the top edge is only known after the container height
 * has been derived from the content. */
@interface VEDialogLayout : NSObject
{
  NSView *_view;
  NSMutableArray *_placedViews;
  CGFloat _left;
  CGFloat _labelWidth;
  CGFloat _cursor;
  CGFloat _pendingSpacing;
  CGFloat _minimumHeight;
  BOOL _hasRows;
  BOOL _lastRowWasToggle;
  BOOL _labelsFillBackground;
}

/* YES (the default): row labels paint the window colour behind their text,
 * see +newLabelWithString:. Turn it off for a view whose background is not
 * the window colour, such as a tab view's pane. */
@property (nonatomic, assign) BOOL labelsFillBackground;

/* Side-by-side content (e.g. a preview next to the form) that the window
 * must also fit. */
@property (nonatomic, assign) CGFloat minimumHeight;

+ (NSTextField *)labelWithString:(NSString *)string;
/* Fixed-width label for text that changes while the dialog is shown. */
+ (NSTextField *)valueLabelWithString:(NSString *)string width:(CGFloat)width;
/* For views that repaint their whole background themselves, such as
 * table rows. */
+ (NSTextField *)transparentLabelWithString:(NSString *)string;
/* How high a text gets when a text field of this width wraps it. */
+ (CGFloat)heightOfText:(NSString *)text font:(NSFont *)font
                  width:(CGFloat)width;
/* A sentence or two in small type, wrapped to the width. */
+ (NSTextField *)noteWithString:(NSString *)string width:(CGFloat)width;
+ (NSTextField *)groupTitleWithString:(NSString *)string;
+ (NSTextField *)textFieldWithWidth:(CGFloat)width;
+ (NSPopUpButton *)popUpButtonWithItems:(NSArray *)items width:(CGFloat)width;
+ (NSSlider *)sliderWithWidth:(CGFloat)width
                     minValue:(double)minValue
                     maxValue:(double)maxValue;
+ (NSProgressIndicator *)progressBarWithWidth:(CGFloat)width;
+ (NSButton *)pushButtonWithTitle:(NSString *)title
                           target:(id)target
                           action:(SEL)action;
+ (NSButton *)checkboxWithTitle:(NSString *)title
                         target:(id)target
                         action:(SEL)action;
+ (NSButton *)radioButtonWithTitle:(NSString *)title
                            target:(id)target
                            action:(SEL)action;

/* Width of the widest label, for a right-aligned label column. */
+ (CGFloat)widthOfLabels:(NSArray *)strings;

/* Places push buttons in the bottom row from the lower-right corner
 * leftwards, so the first button is the default one. */
+ (void)placeButtons:(NSArray *)buttons inView:(NSView *)view;

/* An alternate action that does not dismiss the dialog goes to the
 * lower-left corner, away from the default button. */
+ (void)placeAlternateButton:(NSButton *)button inView:(NSView *)view;

- (instancetype)initWithView:(NSView *)view
                        left:(CGFloat)left
                  labelWidth:(CGFloat)labelWidth;

/* x where the controls of labelled rows start. */
- (CGFloat)controlX;
/* Height of the rows stacked so far. */
- (CGFloat)height;

/* The next row starts a new group of controls. */
- (void)beginGroup;
/* A caption belongs to the control below it and stays 8px above it. */
- (void)addCaption:(NSTextField *)caption;
- (void)addGroupTitle:(NSString *)title;
/* Controls keep their own sizes and go left to right, 8px from a label
 * and 12px from other controls. */
- (void)addRowWithLabel:(NSString *)label controls:(NSArray *)controls;
/* Checkbox and radio rows keep the baseline-to-baseline line spacing. */
- (void)addToggleRowWithLabel:(NSString *)label controls:(NSArray *)controls;
- (void)addFullWidthView:(NSView *)view;

/* Moves the stack so that its top edge is at the given y. Call once,
 * after all rows have been added. */
- (void)moveToTop:(CGFloat)top;

/* Sizes the window's content to the stack plus the bottom button row,
 * moves the stack under the top margin and places the buttons (default
 * first). A window that is used beside another one can go without buttons,
 * its title bar closes it. Returns the resulting content height. */
- (CGFloat)finishInWindow:(NSWindow *)window buttons:(NSArray *)buttons;

/* Runs a panel that asks about the window in front as a sheet of that
 * window, where the desktop has sheets, and centered on it elsewhere. */
+ (NSInteger)runModal:(NSWindow *)panel;

@end

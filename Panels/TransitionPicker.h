/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VETransitionModel;

@protocol TransitionPickerDelegate <NSObject>
- (void)transitionPickerDidSelectTransition:(VETransitionModel *)transition;
- (void)transitionPickerDidCancel;
@end

@interface TransitionPicker : NSObject <NSWindowDelegate>

@property (nonatomic, assign) id<TransitionPickerDelegate> delegate;
@property (nonatomic, readonly) VETransitionModel *selectedTransition;

+ (instancetype)sharedPicker;

- (void)showTransitionPicker;

- (void)showTransitionPickerAtPoint:(NSPoint)point;

@end

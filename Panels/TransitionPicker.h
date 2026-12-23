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
/* Where the transition will go, in words, and how many cuts the film has;
 * both are to be set before the picker is shown. */
@property (nonatomic, copy) NSString *placeDescription;
@property (nonatomic, assign) NSUInteger numberOfCuts;
/* The user wants it at every cut of the film instead. */
@property (nonatomic, readonly) BOOL atAllCuts;

+ (instancetype)sharedPicker;

- (void)showTransitionPicker;
- (void)close;

- (void)showTransitionPickerAtPoint:(NSPoint)point;

@end

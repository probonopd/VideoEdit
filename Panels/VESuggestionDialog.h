/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Lists what VideoEdit suggests to do at several places of the film. Each
 * place can be looked at by selecting it, and left out by its checkbox. */
@interface VESuggestionDialog : NSObject

/* The choices are one popup that says how it is done; its label and tooltip
 * come with it. The lines may depend on the choice. */
- (instancetype)initWithTitle:(NSString *)title
                  choiceLabel:(NSString *)label
                      choices:(NSArray<NSString *> *)choices
                      toolTip:(NSString *)toolTip
                 confirmTitle:(NSString *)confirmTitle;
/* The same with some more below the choice, not wider than -contentWidth. */
- (instancetype)initWithTitle:(NSString *)title
                  choiceLabel:(NSString *)label
                      choices:(NSArray<NSString *> *)choices
                      toolTip:(NSString *)toolTip
                 confirmTitle:(NSString *)confirmTitle
                         more:(NSArray<NSView *> *)views;
+ (CGFloat)contentWidth;

/* What the list is about, or what is being done to fill it. */
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSArray<NSString *> *(^lines)(NSInteger choice);
@property (nonatomic, copy) void (^show)(NSUInteger line);

/* Instead of a fixed text: what it says about the lines that have a check
 * mark, asked again with every change. */
@property (nonatomic, copy) NSString *(^summary)(NSIndexSet *wanted);

/* Which lines have a check mark at the beginning; all without it. */
@property (nonatomic, copy) BOOL (^startsWanted)(NSUInteger line);

/* The lines are other ones now, with the check marks of the beginning. */
- (void)reload;

/* For a thread that finds the suggestions while the dialog is open: runs
 * the block on the main thread, also in the modal session. */
- (void)deliver:(void (^)(void))block;

/* Stands below the picture of the window, so that the place can be seen.
 * Answers which lines are wanted, or nil when it was cancelled. */
- (NSIndexSet *)runModalForWindow:(NSWindow *)window;
@property (nonatomic, assign) NSInteger choice;

- (void)cancel:(id)sender;
- (NSWindow *)window;

@end

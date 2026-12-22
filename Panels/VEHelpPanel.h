/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* A question a user has and what to do. The places in the menus are kept
 * apart from the text, so a test can look each of them up in the real
 * menus and the guide cannot send anybody to an item that is not there. */
@interface VEHelpTopic : NSObject
{
  NSString *_question;
  NSString *_answer;
  NSArray<NSArray<NSString *> *> *_menuPaths;
}

@property (nonatomic, readonly) NSString *question;
/* With the menu paths filled in, "Clip > Speed > Fast 2x". */
@property (nonatomic, readonly) NSString *answer;
/* The translated titles from the menu bar down to the item. */
@property (nonatomic, readonly) NSArray<NSArray<NSString *> *> *menuPaths;

@end

/* The Help menu's window: the guide, or the list of keys. */
@interface VEHelpPanel : NSObject
{
  NSWindow *_window;
  NSTextView *_textView;
}

+ (instancetype)sharedPanel;

+ (NSArray<VEHelpTopic *> *)topics;

/* @[ key, what it does ], first the ones in the menu, as they are there,
 * then those the timeline takes while it has the focus. */
+ (NSArray<NSArray<NSString *> *> *)shortcutsInMenu:(NSMenu *)mainMenu;
+ (NSArray<NSArray<NSString *> *> *)timelineShortcuts;

- (void)showGuide;
- (void)showKeyboardShortcuts;
/* The words of the trade, see VEGlossary. */
- (void)showGlossary;

@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) NSTextView *textView;

@end

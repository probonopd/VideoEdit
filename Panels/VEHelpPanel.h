/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* A question a user has and what to do. The places in the menus and the names
 * of buttons and labels are kept apart from the text, so a test can look each
 * of them up in the running application and the guide cannot send anybody to
 * something that is not there. */
@interface VEHelpTopic : NSObject
{
  NSString *_question;
  NSString *_answer;
  NSArray<NSArray<NSString *> *> *_menuPaths;
}

@property (nonatomic, readonly) NSString *question;
/* With the menu paths filled in, "Clip > Speed > Fast 2x". */
@property (nonatomic, readonly) NSString *answer;
/* The translated titles from the menu bar down to the item; a single one is
 * the title of a button, a label or a choice in a window. */
@property (nonatomic, readonly) NSArray<NSArray<NSString *> *> *menuPaths;

/* The text names each place with %@, in the order of the paths. */
- (instancetype)initWithQuestion:(NSString *)question
                            text:(NSString *)text
                       menuPaths:(NSArray<NSArray<NSString *> *> *)paths;

@end

/* The Help menu's window: the guide, the glossary or the list of keys, each
 * with its headings in a list at the left that leads to them. */
@interface VEHelpPanel : NSObject <NSTableViewDataSource, NSTableViewDelegate>
{
  NSWindow *_window;
  NSTextView *_textView;
  NSTableView *_contentsView;
  NSSearchField *_searchField;
  NSArray<NSArray *> *_headings;
}

+ (instancetype)sharedPanel;

+ (NSArray<VEHelpTopic *> *)topics;

/* @[ key, what it does ], first the ones in the menu, as they are there,
 * then those the timeline takes while it has the focus. */
+ (NSArray<NSArray<NSString *> *> *)shortcutsInMenu:(NSMenu *)mainMenu;
+ (NSArray<NSArray<NSString *> *> *)timelineShortcuts;

- (void)showGuide;
/* The guide, opened at one of its questions. */
- (void)showGuideAt:(NSString *)question;
- (void)showKeyboardShortcuts;
/* The words of the trade, see VEGlossary. */
- (void)showGlossary;

@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) NSTextView *textView;

@end

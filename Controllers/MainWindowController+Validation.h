/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MainWindowController.h"

/* One set of rules for the menu bar, the clip's menu and the toolbar. */
@interface MainWindowController (Validation)

/* Why this action cannot do anything now, as a sentence that says what to
 * select or do first; nil when it can. */
- (NSString *)reasonAgainstAction:(SEL)action tag:(NSInteger)tag;

@end

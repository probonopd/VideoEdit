/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class MainWindowController;

@interface AppDelegate : NSObject <NSApplicationDelegate>
{
}

@property (retain) MainWindowController *mainWindowController;

- (void)findClip:(id)sender;

@end

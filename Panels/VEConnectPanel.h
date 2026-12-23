/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Leads through connecting an AI application: the text to copy for each
 * kind, what to do with it, and a test of the connection. Not modal, as
 * VideoEdit does not answer an assistant while a dialog is open. */
@interface VEConnectPanel : NSObject

+ (instancetype)sharedPanel;

- (void)show;
- (NSWindow *)window;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The line in the main window that shows that an AI agent can read and change
 * the film, for some seconds what it has just changed, and what it has
 * started that takes longer, with a button to stop it. It also asks
 * whether an assistant may import from a folder. Hidden while AI Agent
 * Control is off. */
@interface VEAgentStatusView : NSView

/* What it says now; empty while it is hidden. */
@property (nonatomic, readonly) NSString *statusText;
@property (nonatomic, readonly) NSString *noticeText;
/* What is running; empty when nothing is. */
@property (nonatomic, readonly) NSString *jobText;

@end

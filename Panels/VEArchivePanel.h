/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEProject;

/* The window that is up while a project is packed into an archive: how far
 * it is, a way to stop it, and at the end where the archive is. It is not
 * modal, the film can be worked on meanwhile. */
@interface VEArchivePanel : NSObject

/* Archives the project as it is now. The panel keeps itself until its
 * window is closed. */
+ (VEArchivePanel *)archiveProject:(VEProject *)project
                        projectURL:(NSURL *)projectURL
                        archiveURL:(NSURL *)archiveURL;

/* What the Cancel button does, and the Close button it becomes. */
- (void)cancelOrClose:(id)sender;

@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) BOOL isArchiving;

@end

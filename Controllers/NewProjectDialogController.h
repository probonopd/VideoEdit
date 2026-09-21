/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEProjectTemplate.h"

@class VEProjectTemplate;

@interface NewProjectDialogController : NSWindowController
{
  NSArray<VEProjectTemplate *> *_templates;
  VEProjectTemplate *_selectedTemplate;
  NSTableView *_tableView;
}

@property (nonatomic, strong, readonly) VEProjectTemplate *selectedTemplate;

- (void)runModal;
- (VEProject *)createProject;

/* Built in code, so the window is made here rather than read from a nib. */
- (void)loadWindow;

/* The list of templates. */
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView;
- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row;
- (void)tableViewSelectionDidChange:(NSNotification *)notification;

@end

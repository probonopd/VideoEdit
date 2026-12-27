/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;

/* The subtitles of the film as a list that can be written in: one can be
 * put down at the playhead, its words and its times changed, and it can
 * be taken out again. Every change goes through the command stack. */
@interface VESubtitlePanel : NSObject
{
  NSWindow *_window;
  VideoDocument *_document;
  NSTableView *_tableView;
  NSTextField *_textField;
  NSTextField *_startField;
  NSTextField *_endField;
  NSTextField *_emptyNote;
  NSButton *_removeButton;
}

+ (instancetype)sharedPanel;

- (void)setDocument:(VideoDocument *)document;
- (VideoDocument *)document;
/* For a project that closes: the panel, which does not retain it, goes too
 * when it shows its subtitles. */
- (void)forgetDocument:(VideoDocument *)document;
- (void)showForDocument:(VideoDocument *)document;
- (NSWindow *)window;
- (void)reload;
/* Chooses this one in the list. */
- (void)selectSubtitleWithID:(NSString *)subtitleID;

/* What the buttons do, each one a command. */
- (void)addSubtitleAtTime:(double)time;
- (void)addSubtitleAtTime:(double)time text:(NSString *)text;
- (void)addAtPlayhead:(id)sender;
- (void)removeSubtitleAtIndex:(NSInteger)index;
- (void)setText:(NSString *)text forSubtitleAtIndex:(NSInteger)index;
- (void)setStart:(double)start end:(double)end
    forSubtitleAtIndex:(NSInteger)index;

/* The list. */
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView;
- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;

/* The mix of the whole film in one place: every track with its gain, its
 * place between the speakers and its mute and solo, all of it undoable
 * like any other edit (SPEC 19). */
@interface VEMixerPanel : NSObject
{
  NSWindow *_window;
  VideoDocument *_document;
  NSMutableArray *_rows;
}

+ (instancetype)sharedPanel;

- (void)showForDocument:(VideoDocument *)document;
- (void)rebuild;
- (NSWindow *)window;

/* The controls carry the track's index in their tag. */
- (void)gainChanged:(id)sender;
- (void)panChanged:(id)sender;
- (void)muteChanged:(id)sender;
- (void)soloChanged:(id)sender;

@end

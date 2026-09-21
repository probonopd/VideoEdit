/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class MainWindowController;
@class VEProjectTemplate;
@class VideoDocument;

@interface AppDelegate : NSObject <NSApplicationDelegate>
{
  NSMenu *_openRecentMenu;
}

@property (retain) MainWindowController *mainWindowController;

- (void)findClip:(id)sender;
/* The project menu actions work on: the frontmost project window's, even
 * when a panel such as the Mixer lies above it. */
- (VideoDocument *)currentVideoDocument;
- (void)newDocumentFromTemplate:(VEProjectTemplate *)projectTemplate;
- (void)showPreferences:(id)sender;
- (void)showMixer:(id)sender;
- (void)showSubtitles:(id)sender;
- (void)archiveProject:(id)sender;
- (void)importSubtitles:(id)sender;
- (void)exportSubtitles:(id)sender;
- (void)openRecentProject:(id)sender;
- (void)clearRecentProjects:(id)sender;

@end

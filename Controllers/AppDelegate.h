/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class MainWindowController;
@class VEProjectTemplate;

@interface AppDelegate : NSObject <NSApplicationDelegate>
{
  NSMenu *_openRecentMenu;
}

@property (retain) MainWindowController *mainWindowController;

- (void)findClip:(id)sender;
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

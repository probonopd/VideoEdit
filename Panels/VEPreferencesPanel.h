/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEShortcutButton;

/* What the editor does before a project says otherwise (SPEC 41: the UI
 * has to be adjustable): the format a new film gets, whether proxies are
 * made and how soon unsaved work is written away. */
@interface VEPreferencesPanel : NSObject
{
  NSWindow *_window;
  NSTextField *_widthField;
  NSTextField *_heightField;
  NSTextField *_fpsField;
  NSPopUpButton *_proxyPopup;
  NSSlider *_recoverySlider;
  NSTextField *_recoveryLabel;
  NSPopUpButton *_textSizePopup;
  NSButton *_contrastCheckbox;
  VEShortcutButton *_stopShortcut;
  VEShortcutButton *_pauseShortcut;
  NSButton *_agentCheckbox;
  NSButton *_agentPicturesCheckbox;
  NSButton *_agentConnectButton;
  NSTabView *_tabs;
  NSMutableArray *_panes;
}

+ (instancetype)sharedPanel;

- (void)show;
/* Shows one pane: "general", "recording", "agents" or "youtube". */
- (void)showPane:(NSString *)identifier;
/* Reads the controls into the preferences; the panel writes on every
 * change, so there is nothing to confirm. */
- (void)apply:(id)sender;
- (NSWindow *)window;

@end

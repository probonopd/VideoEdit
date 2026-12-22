/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;

/* File > Record...: records the screen or a camera, with or without
 * sound, and puts the recording into the project's library when it is
 * stopped. Recordings are kept in a folder of their own, not beside the
 * project, so they outlive a project that is thrown away. */
@interface VECapturePanel : NSObject

+ (instancetype)sharedPanel;

/* Where recordings go; the user's Movies folder unless set. */
@property (nonatomic, copy) NSString *folder;

- (void)showForDocument:(VideoDocument *)document;
/* File > Record Voice-Over...: the same panel with only the microphone;
 * the recording goes onto a sound track where the playhead was when it
 * started. */
- (void)recordVoiceOver:(id)sender;
- (void)showVoiceOverForDocument:(VideoDocument *)document;
/* Starts a recording, or stops the one that is running. */
- (void)toggleRecording:(id)sender;
- (BOOL)isRecording;

/* Sources carry the VECaptureSource as represented object and 0 for the
 * screen, 1 for a camera as tag; sounds the ffmpeg input name, none for
 * no sound. */
- (NSPopUpButton *)sourcePopup;
- (NSPopUpButton *)soundPopup;
- (NSWindow *)window;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEBuildOptions.h"

@class VideoDocument;
@class VECaptureController;
@class VELevelMeterView;

/* File > Record...: what is recorded of the screen, or a camera, with
 * which sound, and the button that starts it. When the recording ends it
 * goes into the project's library and into the film. Recordings are kept
 * in a folder of their own, not beside the project, so they outlive a
 * project that is thrown away. */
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
/* From the countdown until the files are complete. */
- (BOOL)isRecording;
/* The recording that runs, nil for none. */
- (VECaptureController *)capture;

/* Recordings that a crash or a power cut left behind are completed and
 * offered to the project in front, once, after the start of the
 * application. */
- (void)offerUnfinishedRecordings;

/* Sources carry the VECaptureSource as represented object and its kind as
 * tag; microphones the VESoundInput, none for no microphone. */
- (NSPopUpButton *)sourcePopup;
- (NSPopUpButton *)microphonePopup;
- (NSButton *)enhanceVoiceCheckbox;
- (NSButton *)computerSoundCheckbox;
/* Says why that box cannot be ticked in a build without JACK; nil in a
 * build with it. */
- (NSTextField *)computerSoundNote;
- (NSButton *)pointerCheckbox;
- (NSButton *)clicksCheckbox;
- (NSButton *)keysCheckbox;
/* The tag is the number of frames per second, or of seconds. */
- (NSPopUpButton *)frameRatePopup;
- (NSPopUpButton *)countdownPopup;
- (VELevelMeterView *)levelMeter;
/* The words below the choices. */
- (NSString *)hint;
- (NSButton *)recordButton;
- (NSString *)statusText;
- (NSWindow *)window;

#if VE_UPLOAD
/* Record and Stream; the button is nil in the voice-over panel. */
- (NSButton *)streamButton;
- (void)recordAndStream:(id)sender;
/* The server is being asked; nothing is recorded yet. */
- (BOOL)isConnecting;
#endif

@end

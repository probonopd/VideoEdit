/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VESpectrumView;
@class VEMediaDrop;
@class VEViewerFrameView;

typedef NS_ENUM(NSInteger, VESafeAreaMode) {
  VESafeAreaModeOff = 0,
  VESafeAreaModeBroadcast = 1,
  VESafeAreaModeStandard = 2
};

@protocol VEViewerDropTarget <NSObject>
- (void)frameView:(VEViewerFrameView *)view didAcceptDrop:(VEMediaDrop *)drop;
@end

/* Draws the current preview frame letterboxed and aspect-fit on black
 * (SPEC 8/25). Deliberately dumb: controllers hand it NSImages, so the
 * same instance can live in the viewer pane or in a fullscreen window
 * without knowing anything about MLT or playback state. */
@interface VEViewerFrameView : NSView

@property (nonatomic, retain) NSImage *frameImage;
@property (nonatomic, readonly) VESpectrumView *spectrumView;
@property (nonatomic, assign) VESafeAreaMode safeAreaMode;

/* Written over the picture while there is none to see; nil for nothing. */
@property (nonatomic, copy) NSString *hint;
/* Weak; receives stepBackward:/stepForward: for Left/Right arrow keys
 * while the frame view is first responder. */
@property (nonatomic, assign) id keyTarget;

/* Weak; told of media that is let go over the picture. */
@property (nonatomic, assign) id <VEViewerDropTarget> dropTarget;

- (void)updateFrequencyBands:(NSArray<NSNumber *> *)bands;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEClip;
@class VEViewerFrameView;

@protocol TitlePanelDelegate <NSObject>
- (void)titlePanelDidCreateTitleClip:(VEClip *)clip;
- (void)titlePanelDidUpdateTitleClip:(VEClip *)clip;
@end

@interface TitlePanel : NSObject <NSWindowDelegate>

@property (nonatomic, assign) id<TitlePanelDelegate> delegate;
@property (nonatomic, assign) VEClip *editingClip;
/* The project's video frame in pixels. The preview is rendered at this
 * size and scaled down, so the title looks as it will in the video. */
@property (nonatomic, assign) NSSize frameSize;

+ (instancetype)sharedPanel;

- (void)showTitlePanel;

- (void)showTitlePanelForClip:(VEClip *)clip;

@end

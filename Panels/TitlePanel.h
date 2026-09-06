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

+ (instancetype)sharedPanel;

- (void)showTitlePanel;

- (void)showTitlePanelForClip:(VEClip *)clip;

@end

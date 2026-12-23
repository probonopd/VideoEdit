/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEAutoMotionPreset.h"

@class TitlePanel;
@class VEClip;
@class VEViewerFrameView;

@protocol TitlePanelDelegate <NSObject>
- (void)titlePanelDidCreateTitleClip:(VEClip *)clip;
/* The new look of a title the user was editing. The panel does not write
 * it into the clip: the delegate does, through the command stack, so that
 * editing a title can be undone like every other change. */
- (void)titlePanelDidUpdateTitleClip:(VEClip *)clip
                         withPayload:(NSDictionary *)payload
                              motion:(VEAutoMotionPreset)motion;
/* The picture of the film where the title is or, with a nil clip, where a
 * new one will be, but without that title. */
- (NSImage *)titlePanel:(TitlePanel *)panel filmWithoutTitleClip:(VEClip *)clip;
@end

@interface TitlePanel : NSObject <NSWindowDelegate>

@property (nonatomic, assign) id<TitlePanelDelegate> delegate;
@property (nonatomic, retain) VEClip *editingClip;
/* The project's video frame in pixels. The preview is rendered at this
 * size and scaled down, so the title looks as it will in the video. */
@property (nonatomic, assign) NSSize frameSize;

+ (instancetype)sharedPanel;

- (void)showTitlePanel;

- (void)showTitlePanelForClip:(VEClip *)clip;

@end

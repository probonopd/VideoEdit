/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEMediaBrowserView;
@class ViewerController;
@class VETimelineView;
@class VETimelineLayout;
@class VEProject;
@class VideoDocument;
@class InspectorController;
@class MediaLibraryController;
@class TimelineController;

@interface MainWindowController : NSWindowController

@property (nonatomic, readonly) VEMediaBrowserView *mediaBrowser;
@property (nonatomic, readonly) ViewerController *viewerController;
@property (nonatomic, readonly) VETimelineView *timelineView;
@property (nonatomic, readonly) VETimelineLayout *timelineLayout;
@property (nonatomic, assign) VideoDocument *veDocument;

- (void)setInspectorController:(InspectorController *)controller;
- (void)setMediaLibraryController:(MediaLibraryController *)controller;
- (void)setTimelineController:(TimelineController *)controller;

- (void)showExportPanel:(id)sender;
- (void)showTitlePanel:(id)sender;
- (void)showTransitionPicker:(id)sender;

@end

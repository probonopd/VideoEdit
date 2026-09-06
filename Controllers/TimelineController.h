/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;
@class VETimelineView;
@class VEWaveformStore;

@interface TimelineController : NSObject
{
  VideoDocument *_document;
  VEWaveformStore *_waveformStore;
}

@property (nonatomic, assign) VideoDocument *document;

- (void)setTimelineView:(VETimelineView *)view;
- (VETimelineView *)timelineView;
- (void)setPlayheadTime:(double)seconds;
- (double)playheadTime;
- (void)syncEngineWithTimeline;
- (void)handleUndo:(id)sender;
- (void)handleRedo:(id)sender;

@end

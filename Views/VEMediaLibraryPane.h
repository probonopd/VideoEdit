/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEMediaBrowserView;

/* The library with its search field on top and the media scrolling below. */
@interface VEMediaLibraryPane : NSView

- (instancetype)initWithBrowser:(VEMediaBrowserView *)browser
                          frame:(NSRect)frame;
@property (nonatomic, readonly) NSScrollView *scrollView;

@end

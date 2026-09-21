/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Draws a title clip's payload the one way both the video and the Title
 * Editor's preview show it, so the two cannot drift apart: font sizes are
 * in pixels of the video frame, the text sits where the payload's place
 * says or, without one, centred vertically and placed by its alignment, and the background (only when the payload has a
 * background color) covers the frame at the payload's opacity. */
@interface VETitleRenderer : NSObject

/* Main thread only: drawing uses the AppKit backend. */
+ (NSImage *)imageForTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize;

@end

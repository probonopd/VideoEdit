/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Draws a title clip's payload the one way both the video and the Title
 * Editor's preview show it, so the two cannot drift apart: font sizes are
 * in pixels of the project's frame, the text sits where the payload's
 * place says or, without one, centred vertically and placed by its
 * alignment, and the background (only when the payload has a background
 * color) covers the frame at the payload's opacity, or as a plate with
 * round corners only what is behind the text. */
@interface VETitleRenderer : NSObject

/* Main thread only: drawing uses the AppKit backend. */
+ (NSImage *)imageForTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize;

/* How high the text of the payload is with all its lines, in whole pixels:
 * credits are drawn on a picture of this height and pass the frame. */
+ (int)heightOfTextInTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize
                       pixelScale:(double)pixelScale;

/* The same for a frame of another size than the project's, as an export
 * may have: everything given in pixels is multiplied by the scale. */
+ (NSImage *)imageForTitlePayload:(NSDictionary *)payload
                        frameSize:(NSSize)frameSize
                       pixelScale:(double)pixelScale;

/* Where the text is drawn, with its plate when it has one, in pixels from the
 * top left of the frame. Draws nothing. */
+ (NSRect)placeOfTitlePayload:(NSDictionary *)payload
                    frameSize:(NSSize)frameSize;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"

/* Zooms are ordinary keyframes of the clip's Transform. */
@interface VEClip (Zoom)

/* Makes a part of the frame fill it: half a second to get there from the
 * given moment of the film, some seconds that show it, and half a second
 * back to what the clip did before. Near the end of the clip it stays
 * there less long, or to the end when there is no time for the way back.
 * The area is what is seen at that moment, in parts of the frame from its
 * top left. Keyframes of size and position within the zoom are replaced.
 * Answers when the area fills the frame, NAN when there is no time for a
 * zoom. */
- (double)zoomToArea:(NSRect)area
              atTime:(double)time
           frameSize:(NSSize)frameSize;

/* The same with the seconds that the area is shown. */
- (double)zoomToArea:(NSRect)area
              atTime:(double)time
          forSeconds:(double)seconds
           frameSize:(NSSize)frameSize;

/* Whether the picture is enlarged at that moment by a zoom that has a
 * beginning; -removeZoomAtTime: takes that one out and leaves the others. */
- (BOOL)hasZoomAtTime:(double)time;
- (void)removeZoomAtTime:(double)time;

/* The part of the clip's own picture that is seen in an area of the frame
 * at a moment of the film, in parts of the picture from its top left. The
 * picture is fitted into the frame, or covers it, and is then moved and
 * enlarged. */
- (NSRect)areaOfPictureOfSize:(NSSize)pictureSize
                    seenInArea:(NSRect)area
                        atTime:(double)time
                     frameSize:(NSSize)frameSize;

/* The other way round, for a picture that is neither moved nor enlarged. */
+ (NSRect)areaOfFrameOfSize:(NSSize)frameSize
             showingPicture:(NSRect)part
                     ofSize:(NSSize)pictureSize
                   covering:(BOOL)covers;

/* Whether there is time enough for one. */
- (BOOL)canZoomAtTime:(double)time;

@end

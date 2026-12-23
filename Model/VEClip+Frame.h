/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"

/* How the picture of a clip sits in the frame of the film. */
@interface VEClip (Frame)

/* Whether the picture covers all of the frame, cropped where it has another
 * shape, rather than being fitted into it: when the clip fills the frame,
 * and while a motion preset travels over it, which would show the empty
 * sides otherwise. */
- (BOOL)coversFrame;

/* How much a picture is enlarged to be fitted into the frame, or to cover
 * it. */
+ (double)scaleOfPictureOfSize:(NSSize)picture
                       inFrame:(NSSize)frame
                      covering:(BOOL)covers;

/* Whether a picture leaves sides of the frame empty when it is fitted into
 * it; a difference of less than one in two hundred is not seen. */
+ (BOOL)pictureOfSize:(NSSize)picture hasShapeOfFrame:(NSSize)frame;

/* The film got another frame. What the clip counts in pixels of it, the
 * places of its keyframes, the size of a title, blur and size of its
 * effects, changes along, so that the film looks the same: an enlarged
 * picture goes on showing the same part, a small one in a corner stays
 * there and a title takes the same part of the width. The size of the
 * picture is empty for a title. */
- (void)adaptFromFrame:(NSSize)before
               toFrame:(NSSize)after
       ofPictureOfSize:(NSSize)picture;

@end

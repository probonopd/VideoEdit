/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Pictures that go to MLT through a file. */
@interface VEPictureFile : NSObject

/* A picture with its transparency as a PNG that is quick to write: a film
 * can have hundreds of titles, each as large as the frame and nearly
 * empty, and compressing one as well as possible takes longer than drawing
 * it. nil when the picture has no bitmap of 8 bit RGBA. */
+ (NSData *)PNGOfBitmap:(NSBitmapImageRep *)rep;

@end

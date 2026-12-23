/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A part of the screen as it was at a moment. */
@interface VEScreenPixels : NSObject

/* 32 bits for each pixel, 0x00RRGGBB, row after row from the top. */
- (instancetype)initWithPixels:(NSData *)pixels
                         width:(int)width height:(int)height;

@property (nonatomic, readonly) int width;
@property (nonatomic, readonly) int height;

/* Where in a menu bar something of a width can stand: in a stretch in which
 * every column of pixels looks like the one beside it, so that neither a menu
 * nor a status item is there. It is as near to the right end as possible and
 * keeps the distance from what stands beside it. NSNotFound when there is no
 * such place. */
- (NSInteger)freePlaceOfWidth:(int)width distance:(int)distance;

/* Red, green and blue from 0 to 255 at the left end of a row. */
- (void)getRed:(int *)red green:(int *)green blue:(int *)blue
         ofRow:(int)row;
/* A picture file that FFmpeg reads. */
- (NSData *)portablePixmap;

@end

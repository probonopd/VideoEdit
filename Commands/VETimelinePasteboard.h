/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEClip.h"

/* Clipboard bridge for timeline clips (SPEC 12 copy/paste). Clips travel
 * as serialized plist data under a custom pasteboard type, so every read
 * yields fresh deep copies and nothing on the board aliases live model
 * objects. Lives in its own pair because it is the only Commands file
 * that needs AppKit (NSPasteboard). */
extern NSString * const VETimelinePasteboardType;

@interface VETimelinePasteboard : NSObject

/* Serializes the given clips onto the general pasteboard. */
+ (void)copyClips:(NSArray<VEClip *> *)clips;

/* Fresh deep copies of whatever clips are on the board, or an empty
 * array when the board holds none of ours. */
+ (NSArray<VEClip *> *)clipsFromPasteboard;

@end

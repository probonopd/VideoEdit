/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VESubtitle;

/* SRT, the subtitle format everything else reads and writes. Times are
 * "hh:mm:ss,mmm"; entries are separated by an empty line. */
@interface VESubtitleFile : NSObject

+ (NSArray<VESubtitle *> *)subtitlesFromSRTString:(NSString *)text;
+ (NSString *)srtStringFromSubtitles:(NSArray<VESubtitle *> *)subtitles;

/* Reads a file, or writes one; both report why they could not. */
+ (NSArray<VESubtitle *> *)subtitlesFromURL:(NSURL *)url
                                       error:(NSError **)error;
+ (BOOL)writeSubtitles:(NSArray<VESubtitle *> *)subtitles
                 toURL:(NSURL *)url
                 error:(NSError **)error;

@end

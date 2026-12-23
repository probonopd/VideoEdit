/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEAgentFootage;

/* The film in words, like a shot list: for each clip what kind of picture it
 * is, what happens in it, when and where on the screen, and what is heard
 * meanwhile. Foundation only, any thread. */
@interface VEAgentShotList : NSObject

/* The scans are those of VEPictureScan and VESoundScan by the path of the
 * file. The answer is written as JSON in at most so many characters: what
 * matters least is left out first, and "lookCloser" says where. */
+ (NSDictionary *)listOfFootage:(NSArray<VEAgentFootage *> *)footage
                       pictures:(NSDictionary<NSString *, NSDictionary *> *)pictures
                         sounds:(NSDictionary<NSString *, NSDictionary *> *)sounds
                           from:(double)from to:(double)to
                     characters:(NSUInteger)most;

/* Where nothing is heard; what is not in the sounds counts as heard. */
+ (NSArray<NSArray<NSNumber *> *> *)
    silenceOfFootage:(NSArray<VEAgentFootage *> *)footage
              sounds:(NSDictionary<NSString *, NSDictionary *> *)sounds
                from:(double)from to:(double)to;

/* "upper right" for an area of the frame. */
+ (NSString *)wordsForArea:(NSArray<NSNumber *> *)area;

@end

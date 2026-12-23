/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Pictures of titles that were drawn once, kept in the Titles folder of
 * the caches. Drawing one takes the toolkit, a read back from the display
 * and a PNG of the whole frame, on the main thread: about a twentieth of a
 * second each, for every title of a film whenever it is opened and again
 * for every export. A picture is found by everything it was drawn from.
 *
 * An engine never uses a file of the cache itself: it gets a link to it
 * (a copy where links are not possible) under a path of its own, which it
 * may delete or hand to an export. */
@interface VETitleCache : NSObject

/* The name of the picture of a title: its payload as one text, the size
 * of the frame, the scale, the font that is really used (a missing one is
 * replaced) and this build of the program, whose drawing may differ from
 * that of another. Any thread. */
+ (NSString *)nameForTitleKey:(NSString *)titleKey
                      payload:(NSDictionary *)payload
                        width:(int)width
                       height:(int)height
                   pixelScale:(double)pixelScale;

/* Puts the picture of that name at the path. NO when there is none. */
+ (BOOL)putPictureNamed:(NSString *)name atPath:(NSString *)path;

/* Takes a picture that was just drawn into the cache. */
+ (void)keepPictureAtPath:(NSString *)path named:(NSString *)name;

/* How often a picture was found and how often one was taken in, since the
 * program began: tests count the drawing with it. */
+ (NSUInteger)foundCount;
+ (NSUInteger)keptCount;

/* Above this many bytes the pictures used longest ago are removed. */
+ (void)setLimit:(unsigned long long)bytes;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VECopyPlan;

extern NSString * const VESmartCopyErrorDomain;

/* Writes a film as a VECopyPlan says: the frames that the film does not
 * change are copied from their files packet by packet, the others are
 * rendered by melt from the film's own graph and encoded, the sound is
 * rendered whole, and all of it is joined into one file with one clock.
 *
 * How the parts become one stream: every part is written as a transport
 * stream that begins with a key picture; they are put one after the other
 * and every picture gets the time of its place in the film, counted in
 * frames, and a decoding time that only counts up. When all parts are
 * decoded with the same parameter sets these stand once in the file's
 * header, as in any film (avc1, hvc1); otherwise they stay in the stream
 * before every key picture and the file says so (avc3).
 *
 * Before the file is handed over it is looked at: it has every frame at
 * its time, it is decoded across every seam with any error counting, and
 * the first picture of every copied stretch is, decoded, the same as the
 * one decoded from its file. Whatever fails, here or before, ends in an
 * error of VESmartCopyErrorDomain and leaves no file; the caller then
 * renders the film the slow way. A cancelled one ends in
 * VEMediaEngineErrorCancelled.
 *
 * It keeps itself while it runs. The blocks are called on the main
 * thread. */
@interface VESmartCopy : NSObject

/* YES when the user's defaults say that a film may change its parameter
 * sets on the way (SmartCopyMixesEncoders, NO unless set). */
+ (BOOL)mixesEncoders;

/* xmlString: the film's graph as for VEExportTask; its files are left
 * alone, for the caller to hand on or remove. settings: as for
 * VEExportTask. */
- (instancetype)initWithPlan:(VECopyPlan *)plan
                   xmlString:(NSString *)xmlString
                        path:(NSString *)path
                    settings:(NSDictionary *)settings;

@property (nonatomic, copy) void (^progressHandler)(double fraction);
@property (nonatomic, copy) void (^completionHandler)(NSError *error);

- (void)start;
- (void)cancel;

/* For tests of what happens to a film that comes out wrong: the next film
 * gets its parts in the wrong order. */
+ (void)spoilNextFilm;

/* The graph with a list of its frame ranges ("first", "count") in the
 * place of the whole film, for melt to render only those. */
+ (NSString *)xmlString:(NSString *)xmlString
          playingRanges:(NSArray<NSDictionary *> *)ranges;

@end

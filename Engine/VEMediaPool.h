/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <framework/mlt.h>

@class VEMediaAsset;

/* Where in the film a cut of a medium plays, in frames, the last one not
 * included, and which seconds of the medium it shows. */
typedef struct
{
  int first;
  int end;
  double mediaIn;
  double mediaOut;
} VEMediaUse;

/* What the media are opened for: to watch and hear the film, only to hear
 * it, or to write it down for an export, which sets no limits. */
typedef enum
{
  VEMediaForViewer,
  VEMediaForSound,
  VEMediaForExport
} VEMediaPurpose;

/* The files a film is made of, as MLT producers. They are kept from one
 * graph to the next: every edit rebuilds the graph, and opening each file
 * again made an edit in a long film take seconds.
 *
 * Clips share the producer of their file unless they play at the same
 * moment or shortly after each other: a producer has one decoder, which
 * cannot be in two places. */
@interface VEMediaPool : NSObject

/* The profile must live longer than the pool. */
- (instancetype)initWithProfile:(mlt_profile)profile
                        purpose:(VEMediaPurpose)purpose;

/* Forgets who uses what, before the cuts of a graph are closed. */
- (void)forgetUses;

/* A cut over all of a medium, owned by the caller, or NULL when it cannot
 * be read. Properties that change what the medium produces (the frame a
 * hold repeats) make it another medium. The asset, if there is one, is
 * what the program knows about the file. */
- (mlt_producer)newCutOfService:(NSString *)service
                       resource:(NSString *)resource
                     properties:(NSDictionary<NSString *, NSNumber *> *)properties
                          asset:(VEMediaAsset *)asset
                            use:(VEMediaUse)use;

/* Closes what the graph just built does not use, so a file taken out of
 * the film is not held open for as long as the project is, and lets as many
 * decoders stay open as the film needs at once, not one for every file. */
- (void)closeUnused;

/* While the film plays, the clips that come next are opened and their
 * first picture is decoded in the background, so that the film does not
 * stop at every cut. Tells which frame is shown, and how large. */
- (void)prepareAfterFrame:(int)frame width:(int)width height:(int)height;

/* Waits until nothing in the background uses the media of a frame; to be
 * called before the graph is asked for it. */
- (void)takeMediaOfFrame:(int)frame;

/* How many producers there are. */
- (NSUInteger)count;

@end

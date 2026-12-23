/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VECopySource;
@class VEProject;

/* What of an export's settings decides whether pictures can be copied. */
@interface VECopyRequest : NSObject
@property (nonatomic, assign) NSInteger width;
@property (nonatomic, assign) NSInteger height;
@property (nonatomic, assign) double fps;
/* "h264" or "hevc". */
@property (nonatomic, copy) NSString *codec;
/* The most that a copied stretch may have, or 0 when the export asks for
 * quality only (Best Quality, Screen Recording). */
@property (nonatomic, assign) double bitsPerSecond;
/* Why these settings allow no copy at all (no film, a container or codec
 * that is not copied, a watermark), or nil. */
@property (nonatomic, copy) NSString *obstacle;
@end

/* Some frames of the film that are either all copied from one file or all
 * rendered and encoded. */
@interface VECopyStretch : NSObject
@property (nonatomic, readonly) NSInteger firstFrame;
@property (nonatomic, readonly) NSInteger frameCount;
/* Of a copied stretch; nil for one that is encoded. */
@property (nonatomic, readonly, strong) VECopySource *source;
/* The picture of the source that is the stretch's first frame. */
@property (nonatomic, readonly) NSInteger sourceFrame;
/* Why an encoded stretch is not copied, in words for the log. */
@property (nonatomic, readonly, copy) NSString *reason;
- (BOOL)isCopied;
@end

/* Which frames of a film an export can take from the files as they are
 * (smart rendering), and which it has to render and encode.
 *
 * A frame is copied only when the film shows a picture of the storyline's
 * file unchanged and the film's stream can hold that picture as it is
 * stored. A stretch is NOT copied, and its reason says which of these it
 * was, when
 *
 * - the export is not a film with pictures, or one in WebM, or it has a
 *   watermark: every picture changes or there is no place for a copy;
 * - the clip is no film file (a title, a gap, a still image), or its file
 *   is missing;
 * - the file cannot be copied from at all (VECopySource): two picture
 *   streams, pixels that are not square, interlaced or turned pictures, a
 *   variable frame rate or missing pictures;
 * - the codec is not the one asked for, or not H.264 (Constrained
 *   Baseline, Main, High) or HEVC (Main) with 8 bits and 4:2:0 as every
 *   player takes them, or its level is above what a picture of this size
 *   needs at most (4.2 up to 1080p, 5.1 above; HEVC 4.1 and 5.1);
 * - the pictures are not as large as the film, or the film has another
 *   shape than the project (bars would be added), or another frame rate;
 * - the colours are not the ones the film is rendered in (BT.709, limited
 *   range; a file that does not say counts as that from 720 lines on):
 *   copied and rendered pictures would differ in colour at every seam;
 * - the clip is changed as a whole: speed, reverse, freeze frame, opacity,
 *   flip, rotation, fill, automatic motion, an effect (colour, click
 *   rings, anything), a blend mode, stabilization;
 * - the frame lies where the clip's picture is changed for a while: an
 *   opacity fade, keyframes of position, scale, rotation or opacity that
 *   are not at rest (a zoom), a transition, or under a title, an overlay
 *   or a burnt-in subtitle;
 * - the frame comes before the first picture of the stretch that a decoder
 *   can begin with (a key picture of a closed group), or after the last
 *   place where the stream can end without leaving a picture that was
 *   predicted from a later one;
 * - the export asks for a bitrate (every purpose but Best Quality and
 *   Screen Recording, which only ask for quality, and copying loses none)
 *   and the stretch has more bits per second than that;
 * - the pictures would not all be decoded with the same parameter sets:
 *   they come from files that were encoded differently, or frames must be
 *   encoded between them and our encoder cannot write the file's very
 *   parameter sets (VECopySource's continuingEncoderArguments). Such a
 *   stream needs its parameter sets inside (avc3), which not every player
 *   reads; it is written only when mixesEncoders was asked for, and never
 *   for HEVC. Otherwise the files of the one kind that gives the most are
 *   copied and the others encoded;
 * - less than a third of the film could be copied: the gain would not be
 *   worth a second way of making the film.
 *
 * Sound is never part of the plan: it is always rendered. */
@interface VECopyPlan : NSObject

/* Why no frame of any film can be copied with these settings, or nil. */
+ (NSString *)reasonAgainstCopyingWithRequest:(VECopyRequest *)request
                                      project:(VEProject *)project;

/* The storyline's film files, which are worth reading (VECopyProbe) before
 * a plan is made; empty when the settings rule copying out. */
+ (NSArray<NSString *> *)pathsOfSourcesForProject:(VEProject *)project
                                          request:(VECopyRequest *)request;

/* sources: by path; a file that is not among them is not copied. */
+ (instancetype)planForProject:(VEProject *)project
                       request:(VECopyRequest *)request
                       sources:(NSDictionary<NSString *, VECopySource *> *)sources
                 mixesEncoders:(BOOL)mixesEncoders;

/* All frames of the film, in order; neighbours differ in kind or source. */
@property (nonatomic, readonly, copy) NSArray<VECopyStretch *> *stretches;
@property (nonatomic, readonly) NSInteger frameCount;
@property (nonatomic, readonly) NSInteger copiedFrames;
@property (nonatomic, readonly) NSInteger encodedFrames;
/* Why nothing is copied; nil when something is. */
@property (nonatomic, readonly, copy) NSString *reason;
/* What the encoder of the other frames is given so that its pictures
 * continue the copied stream; nil when nothing is encoded, or when the
 * parameter sets have to be in the stream. */
@property (nonatomic, readonly, copy) NSArray<NSString *> *encoderArguments;
/* YES when the film's pictures are decoded with more than one set of
 * parameters. */
@property (nonatomic, readonly) BOOL needsParameterSetsInStream;
/* The codec of what is copied. */
@property (nonatomic, readonly, copy) NSString *codec;
/* By how many pictures decoding runs ahead of showing in what is copied. */
@property (nonatomic, readonly) NSInteger reorderDepth;

/* One line for each stretch. */
- (NSString *)summary;

/* How large the pictures of the film come out: what is copied is as large
 * as it is in its file, what is encoded as the bitrate says. */
- (double)pictureBytesWithBitsPerSecond:(double)bitsPerSecond
                        framesPerSecond:(double)fps;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What has to be known of the pictures in a file before they can be copied
 * into a film instead of being decoded and encoded again: how they are
 * encoded, and every one of their packets, in the order in which they are
 * decoded and in the order in which they are shown.
 *
 * Pictures count from 0 in the order in which they are shown; the engine
 * counts the same way, so picture n is frame n of the file in a film of the
 * same frame rate. */
@interface VECopySource : NSObject

/* From what ffprobe writes with -of compact=nk=0:p=1 about the picture
 * streams and their packets (see +probeEntries). Never nil: a file that
 * cannot be read this way says why in -reasonAgainstCopying. */
+ (instancetype)sourceWithPath:(NSString *)path
                   probeOutput:(NSString *)output;

/* The same of a piece of a film that we wrote ourselves, at a frame rate
 * that we know: a piece of two pictures does not tell its rate, nor always
 * that its pictures are whole frames. */
+ (instancetype)pieceWithPath:(NSString *)path
                  probeOutput:(NSString *)output
                rateNumerator:(NSInteger)numerator
              rateDenominator:(NSInteger)denominator;

/* The value of ffprobe's -show_entries for the above. */
+ (NSString *)probeEntries;

@property (nonatomic, readonly, copy) NSString *path;
/* "h264" or "hevc"; other codecs are read but never copied. */
@property (nonatomic, readonly, copy) NSString *codec;
@property (nonatomic, readonly, copy) NSString *profile;
/* 40 for H.264 level 4.0, 120 for HEVC level 4.0. */
@property (nonatomic, readonly) NSInteger level;
@property (nonatomic, readonly) NSInteger width;
@property (nonatomic, readonly) NSInteger height;
@property (nonatomic, readonly, copy) NSString *pixelFormat;
/* YES when the stream says that its pixels are square, NO when it says
 * nothing about them (anything else is a reason against copying). */
@property (nonatomic, readonly) BOOL saysPixelsAreSquare;
@property (nonatomic, readonly) NSInteger rateNumerator;
@property (nonatomic, readonly) NSInteger rateDenominator;
/* "unknown" when the file does not say. */
@property (nonatomic, readonly, copy) NSString *colorRange;
@property (nonatomic, readonly, copy) NSString *colorSpace;
@property (nonatomic, readonly, copy) NSString *colorTransfer;
@property (nonatomic, readonly, copy) NSString *colorPrimaries;

/* Why no picture of this file can be copied whatever the film is like, in
 * words for the log, or nil: more than one picture stream, pixels that are
 * not square, interlaced or rotated pictures, pictures that are missing or
 * not evenly spaced (a variable frame rate), a packet without a time. */
@property (nonatomic, readonly, copy) NSString *reasonAgainstCopying;

@property (nonatomic, readonly) NSInteger frameCount;
/* When picture 0 is shown, in the file's own time. */
@property (nonatomic, readonly) double firstTime;
- (double)timeOfFrame:(NSInteger)frame;

/* Whether a decoder can begin with this picture and show it and all later
 * ones right: it is a key picture that was confirmed, everything before it
 * is decoded before it, and nothing that is decoded after it is shown
 * before it (which is what the pictures at the start of an open group
 * do). */
- (BOOL)canBeginAtFrame:(NSInteger)frame;

/* A container calls every picture a key picture that a decoder may begin
 * with; of those only the ones that no later picture looks behind (IDR)
 * are a beginning for a copy. Until the times of these are given, no
 * picture of a file is one. */
- (void)confirmKeyPicturesAtTimes:(NSArray<NSNumber *> *)times;

/* What was found out later against copying anything of the file. */
- (void)refuse:(NSString *)reason;
/* Whether the pictures before this one can stand without it and the later
 * ones: all of them are decoded before any of the later ones, so that none
 * of them is predicted from a picture that would be missing. Always YES
 * for the frame count. */
- (BOOL)canEndBeforeFrame:(NSInteger)frame;
/* The first picture at or after the given one that a copy can begin with,
 * or NSNotFound. */
- (NSInteger)beginningAtOrAfterFrame:(NSInteger)frame;
/* The last end at or before the given picture, at least 0. */
- (NSInteger)endAtOrBeforeFrame:(NSInteger)frame;
/* Bits per second of a stretch of pictures. */
- (double)bitrateFromFrame:(NSInteger)first count:(NSInteger)count;
/* By how many pictures decoding runs ahead of showing at most. */
@property (nonatomic, readonly) NSInteger reorderDepth;

/* Set by whoever tried it (VECopyProbe): an identifier of the parameter
 * sets (SPS and PPS) that the pictures are decoded with. Two files with the
 * same one can follow each other in a stream that has one set for all. */
@property (nonatomic, copy) NSString *parameterSetsID;
/* The arguments with which our own encoder writes pictures with these very
 * parameter sets, so that copied and encoded pictures can be one ordinary
 * stream; nil when it cannot. */
@property (nonatomic, copy) NSArray<NSString *> *continuingEncoderArguments;

@end

/* Parts of an H.264 stream in Annex B form. */
@interface VECopySource (Stream)

/* The bytes of all sequence and picture parameter sets in the first
 * picture's data, in their order, each once; nil without any. */
+ (NSData *)parameterSetsInAnnexB:(NSData *)stream;

/* Whether all parameter sets of a stream, of which only these were kept,
 * are one of each kind, repeated or not: a film whose description stands
 * once in front has no room for a second. codec is h264 or hevc. */
+ (BOOL)hasOneParameterSetOfEachKindInAnnexB:(NSData *)sets
                                       codec:(NSString *)codec;
/* What x264 notes in its streams about how it was set, name to value
 * ("cabac": "0", "crf": "16.0"); nil when the stream is not x264's. */
+ (NSDictionary<NSString *, NSString *> *)x264OptionsInAnnexB:(NSData *)stream;
/* -x264-params for an encoder that is to write the same parameter sets as
 * a stream with these options and this level; nil when the options are
 * not understood. Whether it does is for a trial to say. Without "crf="
 * or "qp=" in it the stream was made for a bitrate, and the encoder has to
 * be given one too. */
+ (NSString *)x264ParametersForOptions:(NSDictionary<NSString *, NSString *> *)options
                                 level:(NSInteger)level;

@end

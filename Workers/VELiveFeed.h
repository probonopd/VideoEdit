/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A copy of what is being recorded for another program that runs beside
 * the recording, such as the one that sends a live stream. The recording
 * comes first: whatever happens to the reader of the copy, the FFmpeg that
 * records is never held up by it.
 *
 *   FFmpeg that records --> picture.in --> this object --> picture.out
 *                       --> sound.in   -->             --> sound.out
 *
 * All four are named pipes in a folder that only the user may enter, so
 * nobody else on the machine sees the screen through them. FFmpeg writes
 * into its pipes through its "fifo" muxer, which drops what it cannot get
 * rid of. A thread of this object empties those pipes at all times and
 * hands on what the reader takes; what the reader does not take in time is
 * dropped here and counted. The reader's pipes are held open by this
 * object, so the reader sees no end when one part of the recording ends and
 * the next begins, and it does see the end when the application is gone.
 *
 * The copy is MPEG-TS: H.264 as it is recorded, and the sounds mixed as
 * AAC. Its times count from the moment the feed was made and go on through
 * pauses, in which a still picture with silence is sent. */
@interface VELiveFeed : NSObject

/* The folder is made for the user alone if it is not there. */
- (instancetype)initWithFolder:(NSString *)folder hasSound:(BOOL)hasSound;

/* Makes the pipes and begins to hand on. */
- (BOOL)open:(NSError **)error;
/* Ends the still picture and the handing on; the reader comes to its end.
 * The pipes are removed. */
- (void)close;
@property (nonatomic, readonly) BOOL isOpen;

@property (nonatomic, readonly) BOOL hasSound;
/* Where the reader reads; the sound is nil without sound. */
/* The pipes that FFmpeg writes into; see -[VECaptureProcess
 * orphanPipes]. */
- (NSArray<NSString *> *)inputPaths;
@property (nonatomic, readonly) NSString *picturePath;
@property (nonatomic, readonly) NSString *soundPath;

/* Seconds since the feed was made, the time its packets carry. */
- (double)time;

/* What has to be added to FFmpeg's arguments of a part that begins at a
 * moment in seconds since 1970. The picture's output takes the place of
 * the plain file, which is written exactly as without a feed. */
- (NSArray<NSString *> *)pictureOutputForFile:(NSString *)file
                                    container:(NSArray<NSString *> *)options
                                   startingAt:(double)epoch;
/* The inputs are FFmpeg's numbers of the sounds, one or two. */
- (NSArray<NSString *> *)soundOutputForInputs:(NSArray<NSNumber *> *)inputs
                                       filter:(NSString *)filter
                                   startingAt:(double)epoch;

/* Sends a still picture with silence from now on: the last picture of a
 * film file, or black of the given size when the file is nil. Returns when
 * it is on its way. */
- (BOOL)showStillOfFile:(NSString *)film
                   size:(NSSize)size
                   rate:(int)framesPerSecond;
- (void)endStill;
@property (nonatomic, readonly) BOOL showsStill;

/* Throws away what the reader has not taken yet, before a new reader
 * begins. */
- (void)emptyForNewReader;

/* How many bytes are kept for a reader that is busy for a moment; what
 * comes beyond that is dropped. To be set before -open:. */
@property (nonatomic, assign) NSUInteger room;

/* Bytes handed on, and bytes that the reader did not take in time. */
@property (readonly) unsigned long long bytesPassed;
@property (readonly) unsigned long long bytesDropped;

/* A file name as one output of FFmpeg's "tee" muxer takes it. */
+ (NSString *)teeEscaped:(NSString *)path;

@end

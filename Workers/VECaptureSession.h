/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VECaptureSource.h"
#import "VESoundInput.h"

extern NSString * const VECaptureErrorDomain;

/* What a recording left on the disk: the picture and each sound in a file
 * of its own, all beginning at the same moment. Paths are nil for what was
 * not recorded. */
@interface VERecording : NSObject
@property (nonatomic, copy) NSString *picturePath;
@property (nonatomic, copy) NSString *voicePath;
@property (nonatomic, copy) NSString *computerSoundPath;
/* What was clicked and which shortcuts were used, see VEInputEvents. */
@property (nonatomic, copy) NSString *eventsPath;
@property (nonatomic, assign) double duration;
/* Seconds at the beginning in which the countdown may still be seen. The
 * film begins after them. */
@property (nonatomic, assign) double unusableStart;
/* Seconds at the end in which the pointer was on its way to Stop. The film
 * ends before them. */
@property (nonatomic, assign) double unusableEnd;
/* What the user wants to see of the events in the film. */
@property (nonatomic, assign) BOOL showsKeys;
@property (nonatomic, assign) BOOL showsClicks;
/* Whether Enhance Voice is switched on for the clip of the voice. */
@property (nonatomic, assign) BOOL enhancesVoice;
/* What is missing in it, as a sentence; nil when all is there. */
@property (nonatomic, copy) NSString *problem;
- (NSArray<NSString *> *)mediaPaths;
@end

/* Records with FFmpeg. While it runs everything goes into a folder beside
 * the final place, named like the recording with the extension
 * "recording": one Matroska file for the picture and for each sound, and a
 * new set of them after each pause. Matroska can be read up to where it
 * stops, so neither a crash nor a full disk takes a recording away. When it
 * ends the parts are joined without coding them again.
 *
 * Picture and sound carry the time of the machine's clock, counted from the
 * moment the film begins. The sound card has a clock of its own, which runs
 * away by some tenths of a second in an hour; the sound is brought back to
 * the machine's clock while it is recorded. */
@interface VECaptureSession : NSObject

/* What FFmpeg is asked for: the part with the given number, which begins at
 * a moment in seconds since 1970, into files in the folder. */
+ (NSArray<NSString *> *)argumentsForSetup:(VECaptureSetup *)setup
                                startingAt:(double)epoch
                                    number:(int)number
                                  inFolder:(NSString *)folder;

/* The last part of the path is what the files of the recording share, such
 * as the time; before it each file says what it is: "Voice <time>.mka". */
- (instancetype)initWithSetup:(VECaptureSetup *)setup
                         path:(NSString *)path;

/* How long before the film begins FFmpeg should be started, so that its
 * first picture and its first sound are there in time. */
+ (double)leadIn;
/* The same for the beginning of this recording, when there is time for more.
 * After a pause it goes on as fast as it can. */
@property (nonatomic, assign) double firstLeadIn;
/* What FFmpeg does with each sound, to keep it with the picture. */
+ (NSString *)soundFilter;

/* Starts now and returns at once; the film begins after the lead-in. */
- (BOOL)start:(NSError **)error;
- (void)pause;
- (BOOL)resume:(NSError **)error;
/* Whether FFmpeg has really ended, so that nothing more gets into the
 * picture. */
- (BOOL)hasEndedPart;
/* After a pause: returns when FFmpeg looks at the screen no more. */
- (void)waitForEnd;
/* Lets FFmpeg finish and puts the files into their place. Takes time after
 * pauses, so call it in the background for anything long; nil when nothing
 * was recorded at all. */
- (VERecording *)finish:(NSError **)error;
/* Ends a recording that was never wanted and removes what it wrote. */
- (void)cancel;

/* From -start: until -pause, -finish: or the moment FFmpeg gave up. */
@property (nonatomic, readonly) BOOL isRecording;
@property (nonatomic, readonly) BOOL isPaused;
/* FFmpeg ended by itself; what it recorded until then is still there. */
@property (nonatomic, readonly) BOOL hasFailed;
/* What FFmpeg said last. */
@property (nonatomic, readonly) NSString *failureReason;

/* Seconds of film so far, below 0 during the lead-in, without the pauses. */
@property (nonatomic, readonly) double elapsed;
/* When the present part of the film began, in seconds since 1970, and how
 * much film came before it. */
@property (nonatomic, readonly) double partStart;
@property (nonatomic, readonly) double partOffset;

/* How much film there was at a moment, in seconds since 1970. */
- (double)filmTimeAt:(double)epoch;

/* The peak level of the microphone (or else of the computer's sound) in dB,
 * and how many seconds ago the last sound arrived. */
@property (nonatomic, readonly) double level;
@property (nonatomic, readonly) double secondsSinceSound;
/* Whether any sound came yet, be it silence. */
@property (nonatomic, readonly) BOOL hasHeardSound;
/* Whether anything of the part that runs is on the disk. FFmpeg writes
 * nothing before each of its sources has sent something. */
- (BOOL)hasWritten;

/* Moves what is recorded of the screen along with a window. To be called
 * again and again: FFmpeg does not hear it while it is still starting. */
- (void)moveToOrigin:(NSPoint)origin;

/* Where the events are to be written while the recording runs, with times
 * in seconds since 1970. */
@property (nonatomic, readonly) NSString *liveEventsPath;

/* Recordings in a folder that no running application is working on: what a
 * crash left behind. */
+ (NSArray<NSString *> *)unfinishedRecordingsInFolder:(NSString *)folder;
/* Makes files of such a recording like -finish: does. */
+ (VERecording *)finishRecordingLeftAt:(NSString *)folder
                                 error:(NSError **)error;

@end

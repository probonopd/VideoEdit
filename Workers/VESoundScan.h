/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEBackgroundTask;

/* Recognizes what the sound of a film is, by arithmetic and without an AI
 * model. Reading sound is cheap, so there is only one depth.
 *
 * The answer is a property list; times and "sure" as in VEPictureScan.
 * Levels are in dB of full scale.
 *
 *   version, from, to
 *   loudness   LUFS of the whole; missing when it is silent or too short
 *   truePeak   dBTP; missing when it is silent
 *   noiseFloor level of the quiet rest; missing when there is no rest
 *   silence    [ { from; to; level } ], half a second or longer
 *   speech     [ { from; to; sure } ], three seconds or longer; what is said
 *              over music is speech
 *   music      [ { from; to; sure } ]
 *              Sound that is in neither list is something else or unclear.
 *   breaks     [ { time; from; to; sure } ]
 *              between two sentences: a good place to cut is "time", and
 *              from "from" to "to" it is quiet
 *   clipping   [ { from; to; count } ], count is the number of places
 */
@interface VESoundScan : NSObject

/* As in VEPictureScan. Of several sound streams the first one is read. */
+ (NSDictionary *)scanOfFile:(NSString *)path from:(double)from to:(double)to
                        task:(VEBackgroundTask *)task
                       error:(NSError **)error;

+ (NSDictionary *)keptScanOfFile:(NSString *)path
                            from:(double)from to:(double)to;

/* What only both together tell, from two answers about the same time:
 *
 *   soundOverStill    [ { from; to } ]  there is sound but nothing moves:
 *                     room for a zoom, a picture or a title
 *   pictureInSilence  [ { from; to } ]  something moves but nothing sounds:
 *                     room for a voice, or worth speeding up
 *   idle              [ { from; to } ]  neither: worth cutting out
 */
+ (NSDictionary *)comparePicture:(NSDictionary *)picture
                           sound:(NSDictionary *)sound;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Finds how far apart two recordings of the same moment are, by their
 * sound, so clips from several cameras can be put in step (multicam). */
extern NSString * const VEAudioSyncErrorDomain;

@interface VEAudioSync : NSObject

/* The sound of a stretch of a file as mono 32-bit float samples at the
 * given rate, or nil with an error when it cannot be read. */
+ (NSData *)monoSamplesOfFile:(NSString *)path
                         from:(double)start
                     duration:(double)duration
                   sampleRate:(double)rate
                        error:(NSError **)error;

/* How many seconds later something happens in the probe than in the
 * reference, and how alike the two are at that offset, from 0 (nothing
 * in common) to 1 (the same sound). NO when either has no sound. */
+ (BOOL)offsetOfSamples:(NSData *)probe
      relativeToSamples:(NSData *)reference
             sampleRate:(double)rate
                 offset:(double *)offset
             confidence:(double *)confidence;

@end

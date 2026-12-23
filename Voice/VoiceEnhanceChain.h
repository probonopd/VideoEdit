/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VoiceEnhanceSettings;

/* The rate of all processed sound, in samples per second; the noise
 * reduction knows no other. */
extern const int VoiceEnhanceSampleRate;

/* What the passes find out about the sound. */
typedef struct
{
  /* Samples of each channel in the original, at VoiceEnhanceSampleRate. */
  long long sampleCount;
  /* Two channels with the same sound. */
  BOOL sidesAreEqual;
  /* Integrated loudness after the first stages, in LUFS, as it is heard from
   * two loudspeakers; -70 for silence. */
  double loudness;
} VoiceEnhanceMeasurement;

/* The settings written down for ffmpeg. Nothing here runs anything.
 *
 * The work is done in three passes. The first only takes the sound out of
 * its file, which may be a long film, and looks whether both channels are
 * the same: most voices are recorded with one microphone, and the noise
 * reduction, which takes most of the time, then has half as much to do.
 * The second does everything whose effect does not depend on the whole
 * recording, and measures the result. The third applies one gain to that
 * and limits it. What the passes hand on is lossless. */
@interface VoiceEnhanceChain : NSObject

/* The complete arguments of the passes. The model is the file for the
 * noise reduction; streamIndex counts the sound streams of the input from
 * 0. Progress and messages come on the standard error. */
+ (NSArray<NSString *> *)argumentsToRead:(NSString *)input
                             streamIndex:(NSInteger)streamIndex
                              outputPath:(NSString *)output;
+ (NSArray<NSString *> *)argumentsToProcess:(NSString *)input
                                measurement:(VoiceEnhanceMeasurement)measurement
                                   settings:(VoiceEnhanceSettings *)settings
                                  modelPath:(NSString *)modelPath
                                 outputPath:(NSString *)output;
+ (NSArray<NSString *> *)argumentsToFinish:(NSString *)input
                               measurement:(VoiceEnhanceMeasurement)measurement
                                  settings:(VoiceEnhanceSettings *)settings
                              alwaysStereo:(BOOL)alwaysStereo
                                outputPath:(NSString *)output;

/* What the first and the second pass said; NO when it is not in there. */
+ (BOOL)readSamplesInto:(VoiceEnhanceMeasurement *)measurement
               fromText:(NSString *)text;
+ (BOOL)readLoudnessInto:(VoiceEnhanceMeasurement *)measurement
                fromText:(NSString *)text;

/* What the last pass adds, in dB: never so much that a recording with
 * nothing in it becomes loud noise. */
+ (double)gainForMeasurement:(VoiceEnhanceMeasurement)measurement
                    settings:(VoiceEnhanceSettings *)settings;

/* All of it in one go for sound that is being recorded: a value for -af, or
 * a part of a -filter_complex between two labels. The loudness of what has
 * not been said yet is unknown, so a fixed gain stands in for it, which
 * comes within some 4 dB. The sound leaves the filter some seconds late, but
 * with the right times. */
+ (NSString *)liveFilterForSettings:(VoiceEnhanceSettings *)settings
                          modelPath:(NSString *)modelPath;

/* A value as it has to be written in a filter graph. */
+ (NSString *)escapedValue:(NSString *)value;

@end

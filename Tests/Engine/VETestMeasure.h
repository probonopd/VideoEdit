/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What a film looks and sounds like, measured: on the graph the preview
 * uses, and in the file that an export writes. */

#import <Foundation/Foundation.h>

@class VEMLTEngine;
@class VEProject;

/* The first channel's (or another one's) samples as doubles, 48000 of
 * them a second. Empty when there is nothing to measure. */
typedef struct
{
  double *samples;
  NSInteger count;
} VETestSound;

void VETestFreeSound(VETestSound sound);

/* The sound an engine that is in step with its project plays, pulled
 * frame after frame from start on. */
VETestSound VETestEngineSound(VEMLTEngine *engine, double start,
                              double seconds, int channel);

/* The first channel of an audio or video file, and part of one. */
VETestSound VETestFileSound(NSString *path);
VETestSound VETestPartOfSound(VETestSound sound, double start,
                              double seconds);

/* Root of the mean square. */
double VETestLevel(VETestSound sound);

/* How much of one frequency is in the sound, on the same scale. */
double VETestLevelOfFrequency(VETestSound sound, double hertz);

/* The strongest frequency between 100 and 2000 Hz. */
double VETestPitch(VETestSound sound);

/* Exports the project the way the application does and returns the path
 * of the file, or nil; the error says why. The settings are added to the
 * usual ones; under VETestTimeoutKey is how many seconds it may take, 240
 * without it. */
extern NSString * const VETestTimeoutKey;
NSString *VETestExport(VEProject *project, NSString *name,
                       NSDictionary *settings, NSError **error);

/* Red, green and blue of the picture at a moment of a file, one byte
 * each, or nil. */
NSData *VETestFilePicture(NSString *path, double time, int width,
                          int height);

/* The same from the preview. */
NSData *VETestEnginePicture(VEMLTEngine *engine, double time, int width,
                            int height);

/* Mean difference per byte, 0 to 255; 255 when the sizes differ. */
double VETestPictureDifference(NSData *a, NSData *b);

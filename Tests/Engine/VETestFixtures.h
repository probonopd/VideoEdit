/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Shared fixture generation for the engine tests. Every test process gets
 * its own /tmp/opencode/t<pid> directory so parallel runs never collide;
 * media is produced with the ffmpeg CLI because that is what the export
 * pipeline itself round-trips against. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

/* Creates the per-process fixture dir on first use and returns it. */
NSString *VETestFixtureDir(void);

/* Media paths; each call generates the file once if missing and dies hard
 * on generation failure so a broken environment cannot yield false passes.
 */
NSString *VETestRedMP4(void);
NSString *VETestBlueMP4(void);
NSString *VETestWAV(void);
NSString *VETestPNG(void);

/* Four seconds whose brightness rises from black to white, so that a
 * frame says where in the clip it came from - what a test of reverse
 * playback or a speed change needs. */
NSString *VETestRampMP4(void);

/* Four seconds of a detailed moving picture that is different in every
 * corner, 320x180, with a loud 440 Hz tone. */
NSString *VETestToneMP4(void);

/* Four seconds, 320x180, red at the top left, green at the top right,
 * blue at the bottom left and yellow at the bottom right, with the 440 Hz
 * tone of VETestToneMP4. */
NSString *VETestCornersMP4(void);

/* Four seconds, 320x180, of one grey, 40 percent bright. */
NSString *VETestGreyMP4(void);

/* Four seconds of white, as large as is said. */
NSString *VETestShapeMP4(int width, int height);

/* Redder to the right and greener to the bottom, in any size. */
NSString *VETestRampsMP4(int width, int height);

/* Four seconds, 320x180, of a still picture with much detail that is
 * shaken by a few pixels. */
NSString *VETestShakyMP4(void);

/* A loud 440 Hz tone for a second and then the same one 26 dB quieter;
 * and a tenth of a second of noise at half a second into silence. */
NSString *VETestLoudQuietWAV(void);
NSString *VETestBurstWAV(void);

/* Four seconds of a pure tone in both channels; full scale is 1. */
NSString *VETestSineWAV(int hertz, double amplitude);

/* Six seconds of pink noise that are the same on every run for one seed;
 * with a delay the same noise starts that many seconds later, after
 * silence - two cameras that heard the same room. */
NSString *VETestNoiseWAV(int seed, double delaySeconds);

/* Removes the whole per-process fixture tree (call at test end). */
void VETestCleanupFixtures(void);

/* First NSBitmapImageRep of an image, or nil. */
NSBitmapImageRep *VETestBitmapOf(NSImage *image);

/* Mean luma 0..255 over all pixels (0.299/0.587/0.114 weights). */
double VETestMeanLuminance(NSImage *image);

/* YES when some pixel in the central area has r,g,b all above 200 - i.e.
 * something bright was composited over a colored background. */
BOOL VETestHasBrightCenterPixel(NSImage *image);

/* Runs a shell command, returns YES on exit status 0. */
BOOL VETestRunShell(NSString *command);

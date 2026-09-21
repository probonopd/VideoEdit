/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Live capture: VideoEdit records the screen or a camera, with or without
 * sound, into a file that then goes into the library. The recording is
 * made by ffmpeg; this checks what it is asked to do and, on the test
 * display only (never a camera of the machine), that stopping leaves a
 * film of the length that was recorded. Needs DISPLAY. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VECaptureSession.h"
#import "VEMediaAsset.h"
#import "VEProbeWorker.h"

static BOOL containsSequence(NSArray *arguments, NSArray *sequence)
{
  for (NSUInteger i = 0; i + [sequence count] <= [arguments count]; i++)
    if ([[arguments subarrayWithRange: NSMakeRange(i, [sequence count])]
          isEqual: sequence])
      return YES;
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- what ffmpeg is asked for --- */
  VECaptureSource *camera =
    [VECaptureSource sourceWithKind: VECaptureKindCamera
                             device: @"/dev/video0"
                               name: @"Camera"];
  NSArray *arguments =
    [VECaptureSession argumentsForSource: camera
                              audioInput: @"pulse"
                                  output: @"/tmp/out.mkv"];
  PASS(containsSequence(arguments, @[ @"-f", @"v4l2", @"-i", @"/dev/video0" ]),
       "a camera is read through video4linux");
  PASS(containsSequence(arguments, @[ @"-f", @"pulse", @"-i", @"default" ]),
       "its sound from the chosen sound system");
  PASS([[arguments lastObject] isEqualToString: @"/tmp/out.mkv"],
       "into the file given");

  NSArray *silent =
    [VECaptureSession argumentsForSource:
                        [VECaptureSource sourceWithKind: VECaptureKindScreen
                                                 device: @":0"
                                                   name: @"Screen"]
                              audioInput: nil
                                  output: @"/tmp/out.mkv"];
  PASS(containsSequence(silent, @[ @"-f", @"x11grab" ])
       && ![silent containsObject: @"pulse"],
       "the screen is grabbed from X11, without sound when none is wanted");

  NSArray *sources = [VECaptureSession availableSources];
  PASS([sources count] >= 1
       && [(VECaptureSource *)sources[0] kind] == VECaptureKindScreen,
       "the screen is offered first (%lu sources)",
       (unsigned long)[sources count]);

  /* --- recording the test display --- */
  NSString *output = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-capture-%d.mkv", (int)getpid()]];
  VECaptureSource *screen =
    [VECaptureSource sourceWithKind: VECaptureKindScreen
                             device: [[[NSProcessInfo processInfo]
                                        environment] objectForKey: @"DISPLAY"]
                               name: @"Screen"];
  VECaptureSession *session =
    [[VECaptureSession alloc] initWithSource: screen
                                  audioInput: nil
                                      output: output];
  NSError *error = nil;
  PASS([session start: &error], "recording starts (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  PASS([session isRecording], "and is running");
  [NSThread sleepForTimeInterval: 2.0];
  PASS([session stop: &error], "and stops (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  PASS(![session isRecording], "and is no longer running");

  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: output];
  VEProbeWorker *probe = [[VEProbeWorker new] autorelease];
  PASS([probe probeAsset: asset error: NULL]
       && asset.mediaType == VEMediaTypeVideo
       && asset.durationSeconds > 1.0 && asset.durationSeconds < 3.5,
       "what was recorded is a film of about that length (%.2f s)",
       asset.durationSeconds);

  VECaptureSession *broken =
    [[VECaptureSession alloc]
      initWithSource: [VECaptureSource sourceWithKind: VECaptureKindCamera
                                               device: @"/nonexistent/video9"
                                                 name: @"Nothing"]
          audioInput: nil
              output: output];
  error = nil;
  PASS(![broken start: &error] && error != nil,
       "a source that is not there is an error at once");
  [broken release];

  [session release];
  [[NSFileManager defaultManager] removeItemAtPath: output error: NULL];
  [arp release];
  return 0;
}

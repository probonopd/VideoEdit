/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Recording the screen, a window, an area, a camera or sound alone. FFmpeg
 * makes the recording; this checks what it is asked to do and, on the test
 * display only (never a camera or a sound input of the machine -
 * AGENTS.md), what comes out: length, frames, pauses, a crash. Needs
 * DISPLAY. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VECaptureSession.h"
#import "VECaptureProcess.h"
#import "VECaptureTools.h"
#import "VEInputEvents.h"
#import "VEJackLink.h"
#import "VEMediaAsset.h"
#import "VEProbeWorker.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"
#import "VEXConnection.h"
#include <signal.h>
#include <X11/Xlib.h>
#include <unistd.h>

static NSString *folder;

static BOOL Contains(NSArray *arguments, NSArray *sequence)
{
  for (NSUInteger i = 0; i + [sequence count] <= [arguments count]; i++)
    if ([[arguments subarrayWithRange: NSMakeRange(i, [sequence count])]
          isEqual: sequence])
      return YES;
  return NO;
}

static NSArray *Arguments(VECaptureSetup *setup)
{
  return [VECaptureSession argumentsForSetup: setup startingAt: 1000.25
                                      number: 2 inFolder: @"/tmp/r"];
}

static VECaptureSetup *Setup(VECaptureSource *source)
{
  VECaptureSetup *setup = [[VECaptureSetup new] autorelease];
  setup.source = source;
  return setup;
}

static VESoundInput *Microphone(void)
{
  return [VESoundInput inputWithSystem: @"alsa" device: @"headset"
                                  name: @"Headset" isDefault: YES];
}

static void CheckListing(void)
{
  NSArray<VESoundInput *> *inputs = [VESoundInput inputsFromPCMTable:
    @"00-00: HDA Analog (*) :  : playback 1 : capture 1\n"
    @"00-03: HDMI1 (*) :  : playback 1\n"
    @"02-06: USB Headset : USB Headset : capture 1\n"
    @"nothing here\n"                      cards: @{ @(0): @"sofhdadsp" }];
  PASS([inputs count] == 2, "every device that records, no loudspeaker");
  PASS_EQUAL(inputs[0].name, @"HDA Analog (sofhdadsp)",
             "by the name people know");
  PASS_EQUAL(inputs[0].device, @"plughw:CARD=sofhdadsp,DEV=0",
             "and the one ALSA uses, which stays when cards change places");
  PASS_EQUAL(inputs[1].device, @"plughw:CARD=2,DEV=6",
             "a card without an id is known by its number");
  PASS([[VESoundInput inputsFromPCMTable: nil cards: nil] count] == 0,
       "a system without this table has none of them");
}

static NSDictionary *Port(NSString *client, NSString *port, BOOL input,
                          BOOL physical, NSArray *connections)
{
  return @{ @"name": [NSString stringWithFormat: @"%@:%@", client, port],
            @"client": client, @"isInput": @(input), @"isOutput": @(!input),
            @"isPhysical": @(physical), @"connections": connections };
}

static void CheckJackConnections(void)
{
  NSArray *own = @[ Port(@"me", @"input_1", YES, NO, @[]),
                    Port(@"me", @"input_2", YES, NO, @[]) ];
  NSArray *ports = [own arrayByAddingObjectsFromArray: @[
    Port(@"system", @"capture_1", NO, YES, @[]),
    Port(@"system", @"playback_1", YES, YES, @[ @"song:left", @"game:l" ]),
    Port(@"system", @"playback_2", YES, YES, @[ @"song:right" ]) ]];
  NSArray *microphone = @[ @[ @"system:capture_1", @"me:input_1" ],
                           @[ @"system:capture_1", @"me:input_2" ] ];
  PASS_EQUAL([VEJackLink connectionsForClient: @"me" role: VEJackMicrophone
                                        ports: ports], microphone,
             "a single microphone is heard on both sides");
  NSArray *speakers = @[ @[ @"song:left", @"me:input_1" ],
                         @[ @"game:l", @"me:input_1" ],
                         @[ @"song:right", @"me:input_2" ] ];
  PASS_EQUAL([VEJackLink connectionsForClient: @"me" role: VEJackSpeakers
                                        ports: ports], speakers,
             "the computer's sound is what goes to the speakers");
  PASS([[VEJackLink connectionsForClient: @"other" role: VEJackSpeakers
                                   ports: ports] count] == 0,
       "nothing before FFmpeg has its ports");
}

static NSTask *Launch(NSString *tool, NSArray *arguments)
{
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: [VEToolLocator pathOfExecutable: tool]];
  [task setArguments: arguments];
  /* melt listens to the keys of a terminal and stops without its input. */
  [task setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  [task launchRegistered];
  return task;
}

/* A server of this test's own, with devices that do not exist. */
static void CheckJack(void)
{
  PASS(![VEJackLink canPlay] && ![VEJackLink canRecord],
       "without a server JACK is not used");
  PASS([VESoundInput computerSound] == nil,
       "and the computer's sound is not offered");
  for (VESoundInput *input in [VESoundInput microphones])
    PASS(![input.system isEqualToString: @"jack"],
         "nor is a JACK microphone (%s)", [input.device UTF8String]);
  if ([VEToolLocator pathOfExecutable: @"jackd"] == nil)
    {
      printf("jackd is not installed, JACK itself is not tested\n");
      return;
    }
  NSString *own = [[[NSProcessInfo processInfo] environment]
                    objectForKey: @"JACK_DEFAULT_SERVER"];
  PASS([own hasPrefix: @"ve-test-"], "the programs started here get a server"
       " of their own (%s)", [own UTF8String]);
  if (![own hasPrefix: @"ve-test-"])
    return;
  NSTask *server = Launch(@"jackd", @[ @"--no-realtime",
    @"-n", [NSString stringWithUTF8String: getenv("JACK_DEFAULT_SERVER")],
    @"-d", @"dummy", @"-r", @"44100", @"-p", @"1024" ]);
  if (![VEJackLink isBuiltIn])
    {
      /* Long enough for the server to have its ports. */
      sleep(3);
      PASS(![VEJackLink canPlay] && ![VEJackLink canRecord]
           && [VESoundInput computerSound] == nil,
           "a build without JACK does not use a server that runs");
      for (VESoundInput *input in [VESoundInput microphones])
        PASS(![input.system isEqualToString: @"jack"],
             "nor take a microphone from it (%s)", [input.device UTF8String]);
      [server terminate];
      [server waitUntilExit];
      return;
    }
  for (int i = 0; i < 50 && ![VEJackLink canPlay]; i++)
    usleep(100000);
  PASS([VEJackLink canPlay] && [VEJackLink canRecord],
       "a server that was started meanwhile is found");
  PASS_EQUAL([[[VESoundInput microphones] firstObject] system], @"jack",
             "its microphone comes first");
  VESoundInput *computer = [VESoundInput computerSound];
  PASS(computer != nil, "and the computer's sound is offered");

  VECaptureProcess *process = [[VECaptureProcess new] autorelease];
  [process launch:
    [[@[ @"-hide_banner", @"-loglevel", @"quiet", @"-nostats" ]
      arrayByAddingObjectsFromArray: [computer inputArguments]]
      arrayByAddingObjectsFromArray:
        @[ @"-af", [VECaptureProcess levelFilter], @"-f", @"null", @"-" ]]
              log: nil];
  for (int i = 0; i < 50 && [process soundTime] == 0.0; i++)
    usleep(100000);
  PASS([process soundTime] > 0.0 && [process level] < -60.0,
       "silence is recorded while nothing plays (%g dB)", [process level]);
  NSTask *player = Launch(@"melt", @[ @"tone:", @"out=500",
                                      @"-consumer", @"jack" ]);
  for (int i = 0; i < 80 && [process level] < -20.0; i++)
    usleep(100000);
  PASS([process level] > -20.0,
       "a program that starts to play later is recorded (%g dB)",
       [process level]);
  [player terminate];
  [player waitUntilExit];
  [process killNow];
  [server terminate];
  [server waitUntilExit];
  PASS(![VEJackLink canPlay], "a server that ended is not used any more");
}

static void CheckArguments(void)
{
  VECaptureSetup *setup = Setup([VECaptureSource
    sourceWithKind: VECaptureKindCamera device: @"/dev/video0"
              name: @"Camera"]);
  setup.microphone = Microphone();
  setup.computerSound = [VESoundInput inputWithSystem: @"alsa"
    device: @"speakers" name: @"Speakers" isDefault: YES];
  NSArray *camera = Arguments(setup);
  PASS([camera containsObject: @"v4l2"]
       && Contains(camera, @[ @"-i", @"/dev/video0" ]),
       "a camera is read through video4linux");
  PASS(Contains(camera, @[ @"-i", @"headset" ])
       && Contains(camera, @[ @"-i", @"speakers" ]),
       "with the microphone and the sound of the computer");
  PASS(Contains(camera, @[ @"-map", @"1:a" ])
       && Contains(camera, @[ @"-map", @"2:a" ])
       && [camera containsObject: @"/tmp/r/2-picture.mkv"]
       && [camera containsObject: @"/tmp/r/2-voice.mka"]
       && [camera containsObject: @"/tmp/r/2-computer-sound.mka"],
       "each into a file of its own");
  NSUInteger offsets = 0;
  for (NSUInteger i = 0; i + 1 < [camera count]; i++)
    if ([camera[i] isEqualToString: @"-itsoffset"]
        && [camera[i + 1] isEqualToString: @"-1000.250000"])
      offsets++;
  PASS(offsets == 3 && [camera containsObject: @"-copyts"],
       "all on the clock of the machine, from the beginning of the film");

  setup = Setup([VECaptureSource sourceWithKind: VECaptureKindScreen
                                         device: @":0" name: @"Screen"]);
  NSArray *silent = Arguments(setup);
  PASS([silent containsObject: @"x11grab"] && ![silent containsObject: @"alsa"]
       && Contains(silent, @[ @"-framerate", @"30" ])
       && Contains(silent, @[ @"-draw_mouse", @"1" ]),
       "the screen without sound when none is wanted, 30 frames, a pointer");
  setup.showsPointer = NO;
  setup.framesPerSecond = 60;
  PASS(Contains(Arguments(setup), @[ @"-framerate", @"60" ])
       && Contains(Arguments(setup), @[ @"-draw_mouse", @"0" ]),
       "60 frames and no pointer when wanted");

  setup = Setup([VECaptureSource sourceWithKind: VECaptureKindArea
                                          frame: NSMakeRect(10, 21, 400, 300)
                                           name: @"Area"]);
  NSArray *area = Arguments(setup);
  PASS(Contains(area, @[ @"-video_size", @"400x300", @"-grab_x", @"10",
                         @"-grab_y", @"21" ]),
       "an area is all that is read of the screen");
  setup.source.window = 42;
  NSArray *window = Arguments(setup);
  PASS(![window containsObject: @"-video_size"]
       && [[window componentsJoinedByString: @" "]
            rangeOfString: @"crop=400:300:10.00021:"].length > 0,
       "a window is cut out of the screen, so that it can be followed");

  setup = Setup([VECaptureSource sourceWithKind: VECaptureKindAudio
                                         device: @"" name: @"Audio Only"]);
  setup.microphone = Microphone();
  NSArray *sound = Arguments(setup);
  PASS(![sound containsObject: @"x11grab"] && ![sound containsObject: @"v4l2"]
       && ![sound containsObject: @"libx264"]
       && Contains(sound, @[ @"-map", @"0:a" ]),
       "sound alone asks for no picture");

  PASS(NSEqualRects(VEEvenFrame(NSMakeRect(-3, 5, 104, 77),
                                NSMakeRect(0, 0, 1600, 1000)),
                    NSMakeRect(0, 5, 100, 76)),
       "a frame ends at the screen and has even sides");
  PASS([VECaptureProcess levelFromLine:
          @"lavfi.astats.Overall.Peak_level=-12.500000"] == -12.5
       && isnan([VECaptureProcess levelFromLine: @"frame:1 pts:2"])
       && isinf([VECaptureProcess levelFromLine:
                   @"lavfi.astats.Overall.Peak_level=-inf"]),
       "the level is understood");
}

static void CheckRefusals(void)
{
  NSString *path = [folder stringByAppendingPathComponent: @"no"];
  NSError *error = nil;
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: Setup([VECaptureSource sourceWithKind: VECaptureKindAudio
                                                  device: @""
                                                    name: @"Audio Only"])
             path: path] autorelease];
  PASS(![session start: &error] && error != nil,
       "sound alone without a sound input is refused");
  error = nil;
  session = [[[VECaptureSession alloc]
    initWithSetup: Setup([VECaptureSource sourceWithKind: VECaptureKindCamera
                                                  device: @"/nonexistent/v9"
                                                    name: @"Nothing"])
             path: path] autorelease];
  PASS(![session start: &error] && error != nil,
       "a camera that is not there is an error at once");
  error = nil;
  VECaptureSetup *broken = Setup([VECaptureSource
    sourceWithKind: VECaptureKindScreen device: @":9999" name: @"Nothing"]);
  session = [[[VECaptureSession alloc] initWithSetup: broken path: path]
              autorelease];
  PASS(![session start: &error] && [[error localizedDescription] length] > 0,
       "so is a screen that is not there (%s)",
       [[error localizedDescription] UTF8String]);
  PASS([[[NSFileManager defaultManager] contentsOfDirectoryAtPath: folder
                                                            error: NULL]
         count] == 0, "and nothing is left of it");
}

/* The number of frames and whether they are evenly spaced. */
/* The share of the samples that are silent, in pieces too long to be part
 * of a tone. */
static double SilentShare(NSString *path)
{
  NSString *raw = [folder stringByAppendingPathComponent: @"sound.raw"];
  system([[NSString stringWithFormat: @"ffmpeg -nostdin -v error -y -i '%@' "
    @"-ac 1 -f f32le '%@'", path, raw] UTF8String]);
  NSData *data = [NSData dataWithContentsOfFile: raw];
  [[NSFileManager defaultManager] removeItemAtPath: raw error: NULL];
  const float *samples = [data bytes];
  NSUInteger count = [data length] / sizeof(float);
  NSUInteger silent = 0, run = 0;
  /* The tone takes a moment to reach the recording. */
  for (NSUInteger i = 48000 / 2; i < count; i++)
    {
      run = samples[i] == 0.0f ? run + 1 : 0;
      if (run == 480)
        silent += run;
      else if (run > 480)
        silent++;
    }
  return count > 48000 ? (double)silent / count : 1.0;
}

static int Channels(NSString *path)
{
  NSString *list = [folder stringByAppendingPathComponent: @"channels"];
  system([[NSString stringWithFormat: @"ffprobe -v error -show_entries "
    @"stream=channels -of csv=p=0 '%@' > '%@'", path, list] UTF8String]);
  int channels = [[NSString stringWithContentsOfFile: list
    encoding: NSUTF8StringEncoding error: NULL] intValue];
  [[NSFileManager defaultManager] removeItemAtPath: list error: NULL];
  return channels;
}

/* The encoder of the picture must not hold pictures back: FFmpeg then stops
 * reading the sound until the picture has caught up, and JACK's small buffer
 * overflows meanwhile. */
static void CheckSoundBesidePicture(void)
{
  if (![VEJackLink isBuiltIn]
      || [VEToolLocator pathOfExecutable: @"jackd"] == nil)
    return;
  NSTask *server = Launch(@"jackd", @[ @"--no-realtime",
    @"-n", [NSString stringWithUTF8String: getenv("JACK_DEFAULT_SERVER")],
    @"-d", @"dummy", @"-r", @"48000", @"-p", @"512" ]);
  for (int i = 0; i < 50 && ![VEJackLink canPlay]; i++)
    usleep(100000);
  NSTask *player = Launch(@"melt", @[ @"tone:", @"out=2000",
                                      @"-consumer", @"jack" ]);
  sleep(1);
  VECaptureSetup *setup =
    Setup([VECaptureSource availableSources][0]);
  setup.computerSound = [VESoundInput computerSound];
  setup.microphone = [[VESoundInput microphones] firstObject];
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: setup
             path: [folder stringByAppendingPathComponent: @"Heard"]]
    autorelease];
  NSError *error = nil;
  PASS([session start: &error], "a screen is recorded with sound (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  while ([session elapsed] < 4.0)
    [NSThread sleepForTimeInterval: 0.01];
  VERecording *recording = [session finish: &error];
  double share = SilentShare(recording.computerSoundPath);
  PASS(share < 0.01, "the sound beside a picture has no gaps (%.0f %%)",
       share * 100.0);
  /* The two sides of a microphone pair differ a little, which sounds like
   * a stereo that is not there. */
  int voice = Channels(recording.voicePath);
  int heard = Channels(recording.computerSoundPath);
  PASS(voice == 1 && heard == 2,
       "the voice is mono, the computer's sound stereo (%d, %d)",
       voice, heard);
  [player terminate];
  [player waitUntilExit];
  [server terminate];
  [server waitUntilExit];
}

static NSUInteger Frames(NSString *path, BOOL *even)
{
  NSString *list = [folder stringByAppendingPathComponent: @"list"];
  system([[NSString stringWithFormat: @"ffprobe -v error -select_streams v "
    @"-show_entries packet=pts_time -of csv=p=0 '%@' > '%@'", path, list]
           UTF8String]);
  NSArray *lines = [[[NSString stringWithContentsOfFile: list
    encoding: NSUTF8StringEncoding error: NULL]
    stringByTrimmingCharactersInSet: [NSCharacterSet newlineCharacterSet]]
    componentsSeparatedByString: @"\n"];
  *even = YES;
  for (NSUInteger i = 1; i < [lines count]; i++)
    if (fabs([lines[i] doubleValue] - [lines[i - 1] doubleValue] - 1.0 / 30)
        > 0.002)
      *even = NO;
  [[NSFileManager defaultManager] removeItemAtPath: list error: NULL];
  return [lines count];
}

static VECaptureSession *StartScreen(NSString *name)
{
  VECaptureSource *screen =
    [VECaptureSource sourceWithKind: VECaptureKindArea
                              frame: NSMakeRect(100, 100, 320, 240)
                               name: @"Area"];
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: Setup(screen)
             path: [folder stringByAppendingPathComponent: name]] autorelease];
  NSError *error = nil;
  PASS([session start: &error], "recording starts (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  return session;
}

static void CheckRecording(void)
{
  VECaptureSession *session = StartScreen(@"One");
  PASS([session isRecording] && [session elapsed] < 0.0,
       "and runs before the film begins");
  while ([session elapsed] < 2.0)
    [NSThread sleepForTimeInterval: 0.01];
  NSError *error = nil;
  VERecording *recording = [session finish: &error];
  PASS(recording != nil && ![session isRecording], "it stops (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");

  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: recording.picturePath];
  VEProbeWorker *probe = [[VEProbeWorker new] autorelease];
  PASS([probe probeAsset: asset error: NULL]
       && asset.mediaType == VEMediaTypeVideo && asset.width == 320
       && asset.height == 240 && fabs(asset.framesPerSecond - 30.0) < 0.1,
       "what was recorded is a film of that size and rate");
  PASS(fabs(asset.durationSeconds - 2.0) < 0.25,
       "of that length (%.2f s)", asset.durationSeconds);
  BOOL even = NO;
  PASS([[recording.picturePath lastPathComponent]
         hasPrefix: @"Screen Recording "],
       "the name begins with what it is (%s)",
       [[recording.picturePath lastPathComponent] UTF8String]);
  NSUInteger frames = Frames(recording.picturePath, &even);
  PASS(even && fabs(frames / 30.0 - asset.durationSeconds) < 0.05,
       "with every frame in its place (%lu)", (unsigned long)frames);
}

static void CheckPause(void)
{
  VECaptureSession *session = StartScreen(@"Two");
  [[[VEInputEvents headerForPictureSize: NSMakeSize(320, 240)]
     stringByAppendingString: @"\n"]
    writeToFile: [session liveEventsPath] atomically: NO
       encoding: NSUTF8StringEncoding error: NULL];
  while ([session elapsed] < 1.0)
    [NSThread sleepForTimeInterval: 0.01];
  [session pause];
  PASS([session isPaused] && ![session isRecording], "it pauses");
  [NSThread sleepForTimeInterval: 1.0];
  double before = [session elapsed];
  PASS(fabs(before - 1.0) < 0.1, "time stands still then (%.2f s)", before);
  PASS([session resume: NULL] && [session isRecording], "and goes on");
  while ([session elapsed] < 2.0)
    [NSThread sleepForTimeInterval: 0.01];
  double length = [session elapsed];
  VERecording *recording = [session finish: NULL];
  BOOL even = NO;
  NSUInteger frames = Frames(recording.picturePath, &even);
  PASS(even && fabs(frames / 30.0 - length) < 0.1,
       "both parts are one film without a gap (%lu frames for %.2f s)",
       (unsigned long)frames, length);
  PASS([recording.eventsPath length] > 0, "with what was clicked");
  PASS(![[NSFileManager defaultManager] fileExistsAtPath:
          [folder stringByAppendingPathComponent: @"Two.recording"]],
       "and nothing else is left");
}

/* The application is gone; its recording is still there. */
static void CheckCrash(void)
{
  VECaptureSession *session = StartScreen(@"Three");
  while ([session elapsed] < 2.5)
    [NSThread sleepForTimeInterval: 0.01];
  system("pkill -KILL -f 'Three.recording/1-picture.mkv'");
  [NSThread sleepForTimeInterval: 0.5];
  PASS([session hasFailed] && ![session isRecording],
       "the end of FFmpeg is noticed");
  NSString *left = [folder stringByAppendingPathComponent: @"Three.recording"];
  PASS([[VECaptureSession unfinishedRecordingsInFolder: folder] count] == 0,
       "a recording of an application that runs is left alone");
  NSString *state = [left stringByAppendingPathComponent: @"recording.plist"];
  NSMutableDictionary *edited =
    [NSMutableDictionary dictionaryWithContentsOfFile: state];
  edited[@"process"] = @999999;
  [edited writeToFile: state atomically: YES];
  PASS_EQUAL([VECaptureSession unfinishedRecordingsInFolder: folder],
             @[ left ], "one whose application is gone is found");
  VERecording *recording = [VECaptureSession finishRecordingLeftAt: left
                                                             error: NULL];
  double length = [VECaptureTools lengthOfFile: recording.picturePath];
  PASS(length > 1.0 && length < 3.0,
       "and opens up to where it stopped (%.2f s)", length);
}

/* The microphone is unplugged during a pause: its second file has nothing
 * but a header. */
static void CheckLostMicrophone(void)
{
  NSString *left = [folder stringByAppendingPathComponent: @"Four.recording"];
  [[NSFileManager defaultManager] createDirectoryAtPath: left
    withIntermediateDirectories: YES attributes: nil error: NULL];
  system([[NSString stringWithFormat: @"cd '%@' && for i in 1 2; do "
    @"ffmpeg -nostdin -v error -f lavfi -i testsrc=s=320x240:r=30:d=1 "
    @"-c:v libx264 -preset ultrafast -pix_fmt yuv420p $i-picture.mkv; done; "
    @"ffmpeg -nostdin -v error -f lavfi -i sine=d=1:r=48000 -c:a flac "
    @"1-voice.mka; head -c 550 1-voice.mka > 2-voice.mka", left]
      UTF8String]);
  [@{ @"process": @999999, @"starts": @[ @100.0, @110.0 ],
      @"ends": @[ @101.0, @111.0 ], @"frames-per-second": @30,
      @"broken": @NO }
    writeToFile: [left stringByAppendingPathComponent: @"recording.plist"]
     atomically: YES];
  VERecording *recording = [VECaptureSession finishRecordingLeftAt: left
                                                             error: NULL];
  PASS(fabs([VECaptureTools lengthOfFile: recording.voicePath] - 2.0) < 0.05
       && fabs([VECaptureTools lengthOfFile: recording.picturePath] - 2.0)
            < 0.05 && recording.problem == nil,
       "a microphone that was gone after a pause is silent there");
}

static void CheckWindows(void)
{
  VEXConnection *x = [VEXConnection connection];
  PASS([[x monitors] count] >= 1 && !NSIsEmptyRect([x screenFrame]),
       "there is a screen");
  Display *display = [x display];
  Window window = XCreateSimpleWindow(display, [x root], 200, 150, 301, 201,
                                      0, 0, 0xff8000);
  XStoreName(display, window, "Demo");
  XMapWindow(display, window);
  PASS([x windowAtPoint: NSMakePoint(250, 200)] == window,
       "the window at a point is found");
  PASS_EQUAL([x titleOfWindow: window], @"Demo", "with its title");
  NSRect frame = [x frameOfWindow: window];
  PASS(NSEqualRects(frame, NSMakeRect(200, 150, 301, 201)), "and its place");

  VECaptureSource *source =
    [VECaptureSource sourceWithKind: VECaptureKindWindow
                              frame: VEEvenFrame(frame, [x screenFrame])
                               name: @"Demo"];
  source.window = window;
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: Setup(source)
             path: [folder stringByAppendingPathComponent: @"Window"]]
    autorelease];
  PASS([session start: NULL], "a window is recorded");
  while ([session elapsed] < 0.7)
    [NSThread sleepForTimeInterval: 0.01];
  /* Dragged about for two seconds; the picture must not lag behind. */
  while ([session elapsed] < 4.0)
    {
      double way = MIN(1.0, ([session elapsed] - 0.7) / 2.3);
      XMoveWindow(display, window, (int)(100 + way * 540),
                  (int)(60 + way * 420));
      XSync(display, False);
      [NSThread sleepForTimeInterval: 0.05];
      [session moveToOrigin: [x frameOfWindow: window].origin];
    }
  VERecording *recording = [session finish: NULL];
  NSString *raw = [folder stringByAppendingPathComponent: @"last.rgb"];
  system([[NSString stringWithFormat: @"ffmpeg -v error -y -sseof -0.3 -i "
    @"'%@' -frames:v 1 -vf scale=1:1:in_color_matrix=bt709 -f rawvideo "
    @"-pix_fmt rgb24 '%@'", recording.picturePath, raw] UTF8String]);
  const unsigned char *rgb = [[NSData dataWithContentsOfFile: raw] bytes];
  PASS(rgb != NULL && abs(rgb[0] - 255) < 6 && abs(rgb[1] - 128) < 6
       && rgb[2] < 6,
       "and followed when it moves, in its true color (%d %d %d)",
       rgb ? rgb[0] : -1, rgb ? rgb[1] : -1, rgb ? rgb[2] : -1);
  XDestroyWindow(display, window);
  PASS(NSIsEmptyRect([x frameOfWindow: window]),
       "a window that is gone does no harm");
}

/* Where a beep is, in seconds, after a piece of sound was lost at 1 s. */
static double BeepAfterLoss(NSString *filter, double lost)
{
  FILE *pipe = popen([[NSString stringWithFormat:
    @"ffmpeg -v error -f lavfi -i \"aevalsrc='if(between(t,3,3.1),"
    @"sin(6000*t),0)':s=48000:d=6,asetnsamples=1920,aselect='not(between(t,"
    @"1,%.3f))',asettb=1/1000000,%@\" -f s16le -ac 1 -", 1.0 + lost, filter]
    UTF8String], "r");
  short sample;
  long count = 0, found = -1;
  while (fread(&sample, sizeof(sample), 1, pipe) == 1)
    {
      if (found < 0 && abs(sample) > 8000)
        found = count;
      count++;
    }
  pclose(pipe);
  return found / 48000.0;
}

static void CheckLostSound(void)
{
  NSString *filter = [VECaptureSession soundFilter];
  double whole = BeepAfterLoss(filter, -1.0);
  PASS(fabs(whole - 3.0) < 0.002, "a sound stays where it is (%.4f)", whole);
  double after = BeepAfterLoss(filter, 0.03);
  PASS(fabs(after - 3.0) < 0.003,
       "also when 40 ms before it were lost (%.4f)", after);
}

int main(int argc, char **argv)
{
  /* Never the server the user listens to. NSTask gives its programs the
   * environment this one was started with, so it is started once more. */
  if (getenv("VE_TEST_JACK") == NULL)
    {
      char name[40];
      snprintf(name, sizeof(name), "ve-test-%d", (int)getpid());
      setenv("JACK_DEFAULT_SERVER", name, 1);
      setenv("VE_TEST_JACK", name, 1);
      execv(argv[0], argv);
      perror(argv[0]);
      return 1;
    }
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  CheckLostSound();
  folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-capture-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  NSArray<VECaptureSource *> *sources = [VECaptureSource availableSources];
  PASS([sources count] >= 4 && sources[0].kind == VECaptureKindScreen
       && [sources lastObject].kind == VECaptureKindAudio,
       "the screen is offered first, sound alone last (%lu sources)",
       (unsigned long)[sources count]);
  CheckListing();
  CheckJackConnections();
  CheckJack();
  CheckArguments();
  CheckRefusals();
  CheckRecording();
  CheckPause();
  CheckCrash();
  CheckLostMicrophone();
  CheckWindows();
  CheckSoundBesidePicture();
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A recording that is sent as a live stream while it is made, against
 * rtmpgate.py on 127.0.0.1; the real service is never contacted. What
 * arrives is measured: size, rate, bitrate, keyframes, sound, and whether
 * sound and picture are as far apart as in the recording. The stream key
 * is looked for in the arguments of every process. And the recording is
 * counted frame by frame while the server stops taking, cuts the
 * connection, refuses and comes back. Records on the test display only,
 * with a JACK server of its own. Needs DISPLAY.
 *
 * VE_LIVE_SECONDS=60 makes the measured run that long. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VELiveFeed.h"
#import "VECaptureSession.h"
#import "VEJackLink.h"
#import "VELiveSender.h"
#import "VELiveSettings.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"
#import "VEUploadTestServer.h"
#include <signal.h>
#include <X11/Xlib.h>
#include <unistd.h>

static NSString *folder;
static NSString * const kKey = @"k3y-of-the-test-7f3a-91c2";

#pragma mark - Helpers

static NSString *Output(NSString *command)
{
  NSString *file = [folder stringByAppendingPathComponent: @"output"];
  system([[NSString stringWithFormat: @"%@ > \"%@\" 2>&1", command, file]
           UTF8String]);
  return [NSString stringWithContentsOfFile: file
                                   encoding: NSUTF8StringEncoding
                                      error: NULL] ?: @"";
}

/* The number that follows some words in a text, NAN without them. */
static double NumberAfter(NSString *text, NSString *words)
{
  NSRange found = [text rangeOfString: words];
  if (found.location == NSNotFound)
    return NAN;
  return [[text substringFromIndex: NSMaxRange(found)] doubleValue];
}

static void Paint(BOOL white)
{
  Display *display = XOpenDisplay(NULL);
  int screen = DefaultScreen(display);
  Window root = RootWindow(display, screen);
  GC gc = XCreateGC(display, root, 0, NULL);
  XSetForeground(display, gc, white ? WhitePixel(display, screen)
                                    : BlackPixel(display, screen));
  XFillRectangle(display, root, gc, 100, 100, 320, 240);
  XFreeGC(display, gc);
  XFlush(display);
  XCloseDisplay(display);
}

static NSTask *Launch(NSString *tool, NSArray *arguments)
{
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: [VEToolLocator pathOfExecutable: tool]];
  [task setArguments: arguments];
  [task setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  [task launchRegistered];
  return task;
}

/* Looks after the sender until the condition holds. */
static BOOL Wait(VELiveSender *sender, double seconds, BOOL (^condition)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  for (;;)
    {
      [sender look];
      if (condition())
        return YES;
      if ([end timeIntervalSinceNow] <= 0.0)
        return NO;
      [NSThread sleepForTimeInterval: 0.05];
    }
}

/* Whether the arguments of any process on this machine contain the key. */
static BOOL KeyIsInArguments(void)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSData *key = [kKey dataUsingEncoding: NSUTF8StringEncoding];
  for (NSString *name in [fm contentsOfDirectoryAtPath: @"/proc" error: NULL])
    {
      if ([name intValue] <= 0 || [name intValue] == getpid())
        continue;
      for (NSString *what in @[ @"cmdline" ])
        {
          NSData *data = [NSData dataWithContentsOfFile:
            [NSString stringWithFormat: @"/proc/%@/%@", name, what]];
          /* The gate was given it by this test. */
          if (data != nil
              && [data rangeOfData: key options: 0
                             range: NSMakeRange(0, [data length])].location
                 != NSNotFound
              && [data rangeOfData:
                   [@"rtmpgate.py" dataUsingEncoding: NSUTF8StringEncoding]
                           options: 0
                             range: NSMakeRange(0, [data length])].location
                 == NSNotFound)
            {
              printf("the key is in the arguments of process %s\n",
                     [name UTF8String]);
              return YES;
            }
        }
    }
  NSString *ps = Output(@"ps -eo args | grep -v rtmpgate.py");
  return [ps rangeOfString: kKey].location != NSNotFound;
}

static VELiveQuality *Lightest(void)
{
  return [[VELiveQuality allQualities] firstObject];
}

/* NO in a build without JACK: there the test has neither a microphone nor
 * the computer's sound that is not a real one, and a stream of the picture
 * alone is measured. */
static BOOL withSound = YES;

static VECaptureSetup *SetupWithSound(VELiveFeed *feed)
{
  VECaptureSetup *setup = [[VECaptureSetup new] autorelease];
  setup.source = [VECaptureSource sourceWithKind: VECaptureKindArea
                                           frame: NSMakeRect(100, 100,
                                                             320, 240)
                                            name: @"Area"];
  setup.showsPointer = NO;
  if (withSound)
    {
      setup.microphone = [[VESoundInput microphones] firstObject];
      setup.computerSound = [VESoundInput computerSound];
    }
  setup.feed = feed;
  return setup;
}

#pragma mark - What is asked for

static void CheckArguments(void)
{
  VELiveFeed *feed = [[[VELiveFeed alloc]
    initWithFolder: [folder stringByAppendingPathComponent: @"f0"]
          hasSound: withSound] autorelease];
  VELiveQuality *quality = [VELiveQuality qualityWithID: @"1080p30-14"];
  NSArray *arguments = [VELiveSender
    argumentsForFeed: feed quality: quality
              server: @"rtmps://a.rtmps.youtube.com:443/live2"
             keyFile: @"/private/key.ffpreset" certificatesFile: nil];
  NSString *all = [arguments componentsJoinedByString: @" "];
  BOOL (^has)(NSString *) = ^BOOL(NSString *words)
    {
      return [all rangeOfString: words].location != NSNotFound;
    };
  PASS(has(@"-c:v libx264") && has(@"-profile:v high"),
       "the stream is H.264");
  PASS(has(@"-b:v 14000k -minrate 14000k -maxrate 14000k -bufsize 14000k")
       && has(@"nal-hrd=cbr"), "at a constant bitrate of 14 Mbit/s (CBR)");
  PASS(has(@"-g 60 -keyint_min 60 -sc_threshold 0"),
       "with a keyframe every two seconds");
  PASS(has(@"-bf 2"), "and two B-frames");
  PASS(has(@"scale=1920:1080") && has(@"fps=30"), "1080p at 30 pictures");
  PASS(has(@"-colorspace bt709"), "in the colours of Rec. 709");
  PASS(has(@"-c:a aac -b:a 128k -ar 44100 -ac 2"),
       "the sound is AAC, 128 kbit/s, 44.1 kHz, stereo");
  PASS(has(@"-tls_verify 1") && !has(@"-ca_file"),
       "the certificate of the server is checked against the system's");
  PASS([[arguments lastObject]
         isEqualToString: @"rtmps://a.rtmps.youtube.com:443/live2"]
       && has(@"-fpre /private/key.ffpreset"),
       "the address is without the key, which FFmpeg reads from a file");

  PASS([VELiveTarget problemWithServer:
         @"rtmps://a.rtmps.youtube.com:443/live2"] == nil,
       "an rtmps address is taken");
  PASS([VELiveTarget problemWithServer: @"rtmp://a.rtmp.youtube.com/live2"]
       != nil, "one without encryption is not");
  PASS([VELiveTarget problemWithServer: @"rtmp://127.0.0.1:1935/live"] == nil
       && [VELiveTarget problemWithServer: @"rtmp://localhost/live"] == nil,
       "unless it is this computer itself");
  PASS([VELiveTarget problemWithServer: @"rtmp://127.0.0.1@evil.example/x"]
       != nil && [VELiveTarget problemWithServer: @"https://youtube.com"]
       != nil && [VELiveTarget problemWithServer: @""] != nil,
       "nor is anything else");
  PASS([VELiveTarget problemWithKey: @"abcd-efgh-ijkl-mnop-qrst"] == nil
       && [VELiveTarget problemWithKey: @"two words"] != nil
       && [VELiveTarget problemWithKey: @"a\nrtmp_app=x"] != nil
       && [VELiveTarget problemWithKey: @""] != nil,
       "a key is one word");
  VELiveTarget *target = [VELiveTarget targetWithServer: @"rtmps://h/a"
                                                    key: kKey];
  PASS([[target description] rangeOfString: kKey].location == NSNotFound,
       "a target that is printed does not show its key");
}

#pragma mark - A stream that is measured

static void CheckMeasuredRun(double seconds)
{
  NSString *place = [folder stringByAppendingPathComponent: @"run"];
  VELiveTestGate *gate = [VELiveTestGate gateWithKey: kKey directory: place
                                                 tls: NO];
  VEUploadStore *store = VEUploadTestStore();
  NSError *error = nil;
  VELiveFeed *feed = [[[VELiveFeed alloc]
    initWithFolder: [store.directory stringByAppendingPathComponent: @"feed"]
          hasSound: withSound] autorelease];
  PASS([store prepare: &error] && [feed open: &error], "the feed opens (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  Paint(NO);
  [feed showStillOfFile: nil size: NSMakeSize(320, 240) rate: 30];
  VELiveSender *sender = [[[VELiveSender alloc]
    initWithFeed: feed quality: Lightest()
          target: [VELiveTarget targetWithServer: gate.server key: kKey]
           store: store] autorelease];
  PASS([sender start: &error], "the sender starts (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  NSString *keyFile = [store pathOfFileNamed: @"live-stream.ffpreset"];
  PASS(VEUploadTestMode(keyFile) == 0600,
       "the file with the key is the user's alone (%o)",
       VEUploadTestMode(keyFile));
  PASS(Wait(sender, 20.0, ^BOOL { return sender.sendingFor > 2.0; }),
       "black is on its way before the film begins");
  NSDictionary *first = [[gate connections] firstObject];
  PASS([[first objectForKey: @"key_ok"] boolValue]
       && [[first objectForKey: @"app"] isEqual: @"live2"],
       "the server got the key and the name of the application (%s)",
       [[first description] UTF8String]);
  PASS(!KeyIsInArguments(),
       "the key is in the arguments of no process (ps, /proc)");

  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: SetupWithSound(feed)
             path: [place stringByAppendingPathComponent: @"Film"]]
    autorelease];
  PASS([session start: &error], "recording starts (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  Wait(sender, 30.0, ^BOOL { return [session elapsed] >= 3.0; });
  Paint(YES);
  Wait(sender, 30.0, ^BOOL { return [session elapsed] >= 5.0; });
  NSTask *player = withSound
    ? Launch(@"melt", @[ @"tone:", @"out=5000", @"-consumer", @"jack" ])
    : nil;
  PASS(!KeyIsInArguments(), "nor while the film runs");
  Wait(sender, seconds + 30.0,
       ^BOOL { return [session elapsed] >= seconds; });
  PASS(sender.state == VELiveSenderSending && sender.interruptions == 0,
       "it was sent without a break (%d)", sender.interruptions);
  double speed = sender.speed;
  VERecording *recording = [session finish: &error];
  [sender stop];
  [feed close];
  [player terminate];
  [player waitUntilExit];
  PASS(recording != nil, "the recording is there (%s)",
       error ? [[error localizedDescription] UTF8String] : "-");
  PASS(VEUploadTestMode(keyFile) == -1, "the file with the key is gone");
  NSString *log = [NSString stringWithContentsOfFile:
    [store pathOfFileNamed: @"live-stream.log"]
                                            encoding: NSUTF8StringEncoding
                                               error: NULL];
  PASS(log != nil && [log rangeOfString: kKey].location == NSNotFound,
       "FFmpeg's log does not contain the key (%lu bytes)",
       (unsigned long)[log length]);
  if ([log length] > 0)
    printf("--- the sender's log\n%s---\n", [log UTF8String]);
  PASS(sender.droppedFrames < seconds * 30 * 0.02 && speed > 0.95,
       "the encoder kept up (speed %.2f, %d pictures left out)", speed,
       sender.droppedFrames);
  PASS([feed bytesDropped] == 0, "and nothing was dropped on the way");

  /* What arrived. */
  [NSThread sleepForTimeInterval: 1.0];
  NSString *got = [[gate files] firstObject];
  NSString *streams = Output([NSString stringWithFormat:
    @"ffprobe -v error -show_entries stream=codec_name,profile,width,height,"
    @"r_frame_rate,sample_rate,channels,color_space,pix_fmt "
    @"-of default=nw=1 \"%@\"", got]);
  BOOL (^has)(NSString *) = ^BOOL(NSString *words)
    {
      return [streams rangeOfString: words].location != NSNotFound;
    };
  PASS(has(@"codec_name=h264") && has(@"profile=High")
       && has(@"pix_fmt=yuv420p"), "what arrived is H.264 High, 4:2:0");
  PASS(has(@"width=1280") && has(@"height=720")
       && has(@"r_frame_rate=30/1"), "1280x720 at 30 pictures");
  PASS(has(@"codec_name=aac") && has(@"sample_rate=44100")
       && has(@"channels=2"), "with AAC sound, 44.1 kHz, stereo");
  if (!has(@"codec_name=aac"))
    printf("%s\n", [streams UTF8String]);

  NSString *packets = Output([NSString stringWithFormat:
    @"ffprobe -v error -select_streams v -show_entries "
    @"packet=pts_time,flags,size -of csv=p=0 \"%@\"", got]);
  double before = -1.0, least = 1e9, most = 0.0, firstTime = -1.0, last = 0;
  unsigned long long bytes = 0;
  NSUInteger pictures = 0, keys = 0;
  for (NSString *line in [packets componentsSeparatedByString: @"\n"])
    {
      NSArray *parts = [line componentsSeparatedByString: @","];
      if ([parts count] < 3)
        continue;
      double time = [parts[0] doubleValue];
      pictures++;
      bytes += [parts[1] longLongValue];
      if (firstTime < 0.0)
        firstTime = time;
      last = MAX(last, time);
      if ([parts[2] rangeOfString: @"K"].location == NSNotFound)
        continue;
      keys++;
      if (before >= 0.0)
        {
          least = MIN(least, time - before);
          most = MAX(most, time - before);
        }
      before = time;
    }
  double length = last - firstTime;
  PASS(keys >= 3 && fabs(least - 2.0) < 0.02 && fabs(most - 2.0) < 0.02,
       "a keyframe every 2 s (%lu keyframes, %.2f to %.2f s apart)",
       (unsigned long)keys, least, most);
  PASS(length > seconds && fabs(pictures / 30.0 - length) < 0.5,
       "%.1f s of stream with every picture (%lu)", length,
       (unsigned long)pictures);
  double rate = bytes * 8.0 / length / 1000.0;
  PASS(rate > 4000 * 0.9 && rate < 4000 * 1.1,
       "the picture has its bitrate (%.0f of 4000 kbit/s)", rate);

  /* Sound and picture: as far apart as in the recording. */
  double flashFilm = NumberAfter(Output([NSString stringWithFormat:
    @"ffmpeg -hide_banner -i \"%@\" -vf blackdetect=d=0.5:pix_th=0.2 -an "
    @"-f null -", recording.picturePath]), @"black_end:");
  NSString *stream = Output([NSString stringWithFormat:
    @"ffmpeg -hide_banner -i \"%@\" -vf blackdetect=d=0.5:pix_th=0.2 "
    @"%@-f null -", got,
    withSound ? @"-af silencedetect=n=-40dB:d=0.5 " : @""]);
  double flash = NumberAfter(stream, @"black_end:");
  if (withSound)
    {
      double toneFilm = NumberAfter(Output([NSString stringWithFormat:
        @"ffmpeg -hide_banner -i \"%@\" -af silencedetect=n=-40dB:d=0.5 "
        @"-f null -", recording.computerSoundPath]), @"silence_end: ");
      double tone = NumberAfter(stream, @"silence_end: ");
      PASS(!isnan(flashFilm) && !isnan(toneFilm) && !isnan(flash)
           && !isnan(tone),
           "the flash and the tone are found in the recording (%.2f, %.2f s) "
           "and in the stream (%.2f, %.2f s)", flashFilm, toneFilm, flash,
           tone);
      double apart = (tone - flash) - (toneFilm - flashFilm);
      PASS(fabs(apart) < 0.1,
           "sound and picture of the stream are together (%+.0f ms against "
           "the recording)", apart * 1000.0);
    }
  else
    {
      PASS(!isnan(flashFilm) && !isnan(flash),
           "the flash is found in the recording (%.2f s) and in the stream "
           "(%.2f s)", flashFilm, flash);
    }

  NSString *frames = Output([NSString stringWithFormat:
    @"ffprobe -v error -select_streams v -count_packets -show_entries "
    @"stream=nb_read_packets -of csv=p=0 \"%@\"", recording.picturePath]);
  PASS(fabs([frames intValue] / 30.0 - recording.duration) < 0.05,
       "the recording has every picture (%d in %.2f s)", [frames intValue],
       recording.duration);
  [gate stop];
}

#pragma mark - A server that makes trouble

static void CheckTrouble(void)
{
  NSString *place = [folder stringByAppendingPathComponent: @"trouble"];
  VELiveTestGate *gate = [VELiveTestGate gateWithKey: kKey directory: place
                                                 tls: NO];
  VEUploadStore *store = VEUploadTestStore();
  NSError *error = nil;
  VELiveFeed *feed = [[[VELiveFeed alloc]
    initWithFolder: [store.directory stringByAppendingPathComponent: @"feed"]
          hasSound: withSound] autorelease];
  [store prepare: NULL];
  [feed open: NULL];
  [feed showStillOfFile: nil size: NSMakeSize(320, 240) rate: 30];
  VELiveSender *sender = [[[VELiveSender alloc]
    initWithFeed: feed quality: Lightest()
          target: [VELiveTarget targetWithServer: gate.server key: kKey]
           store: store] autorelease];
  [sender start: &error];
  PASS(Wait(sender, 20.0, ^BOOL { return sender.sendingFor > 1.0; }),
       "trouble: the stream runs");
  VECaptureSession *session = [[[VECaptureSession alloc]
    initWithSetup: SetupWithSound(feed)
             path: [place stringByAppendingPathComponent: @"Film"]]
    autorelease];
  PASS([session start: &error], "trouble: recording starts");
  Wait(sender, 10.0, ^BOOL { return [session elapsed] >= 3.0; });

  [gate command: @"stall"];
  PASS(Wait(sender, 20.0,
            ^BOOL { return sender.state == VELiveSenderInterrupted; })
       && sender.problem != nil,
       "a server that takes nothing more is noticed (%s)",
       [sender.problem UTF8String]);
  /* Long enough for FFmpeg to give the connection up. */
  Wait(sender, 14.0, ^BOOL { return NO; });
  PASS([session isRecording] && ![session hasFailed],
       "the recording goes on meanwhile");
  [gate command: @"resume"];
  PASS(Wait(sender, 40.0, ^BOOL { return sender.sendingFor > 2.0; }),
       "when the server takes again the stream goes on");

  [gate command: @"cut"];
  PASS(Wait(sender, 15.0,
            ^BOOL { return sender.state == VELiveSenderInterrupted; }),
       "a connection that is cut is noticed (%s)",
       [sender.problem UTF8String]);
  PASS(Wait(sender, 30.0, ^BOOL { return sender.sendingFor > 2.0; }),
       "and made again");

  [gate command: @"refuse"];
  [gate command: @"cut"];
  PASS(Wait(sender, 15.0,
            ^BOOL { return sender.state == VELiveSenderInterrupted; }),
       "a server that is gone is noticed");
  Wait(sender, 8.0, ^BOOL { return NO; });
  PASS(sender.state == VELiveSenderInterrupted && [session isRecording],
       "and tried again and again while the recording goes on");
  [gate command: @"accept"];
  PASS(Wait(sender, 40.0, ^BOOL { return sender.sendingFor > 2.0; }),
       "a server that comes back gets the stream again");
  PASS(sender.interruptions >= 3 && sender.secondsInterrupted > 15.0
       && sender.secondsSending > 8.0,
       "the breaks are counted (%d, %.0f s without, %.0f s with the stream)",
       sender.interruptions, sender.secondsInterrupted,
       sender.secondsSending);
  PASS([feed bytesDropped] > 0 || [feed bytesPassed] > 0,
       "what the sender did not take was dropped (%llu bytes)",
       [feed bytesDropped]);

  /* The server stands still at the end as well. */
  [gate command: @"stall"];
  Wait(sender, 2.0, ^BOOL { return NO; });
  NSDate *asked = [NSDate date];
  VERecording *recording = [session finish: &error];
  double took = -[asked timeIntervalSinceNow];
  PASS(recording != nil && took < 2.5,
       "the recording ends when asked, in %.2f s", took);
  asked = [NSDate date];
  [sender stop];
  [feed close];
  PASS(-[asked timeIntervalSinceNow] < 8.0,
       "and the sender is ended although the server takes nothing (%.1f s)",
       -[asked timeIntervalSinceNow]);
  NSString *frames = Output([NSString stringWithFormat:
    @"ffprobe -v error -select_streams v -count_packets -show_entries "
    @"stream=nb_read_packets -of csv=p=0 \"%@\"", recording.picturePath]);
  PASS(recording.duration > 60.0
       && fabs([frames intValue] / 30.0 - recording.duration) < 0.05,
       "the recording has every picture of its %.1f s (%d)",
       recording.duration, [frames intValue]);
  NSString *sound = Output([NSString stringWithFormat:
    @"ffprobe -v error -show_entries format=duration -of csv=p=0 \"%@\"",
    recording.voicePath]);
  if (withSound)
    {
      PASS(fabs([sound doubleValue] - recording.duration) < 0.3,
           "and all of its sound (%.1f s)", [sound doubleValue]);
    }
  [gate command: @"resume"];
  [NSThread sleepForTimeInterval: 1.0];
  NSUInteger readable = 0;
  for (NSString *file in [gate files])
    if ([Output([NSString stringWithFormat:
          @"ffprobe -v error -select_streams v -count_packets -show_entries "
          @"stream=nb_read_packets -of csv=p=0 \"%@\"", file]) intValue] > 30)
      readable++;
  PASS(readable >= 3, "the server got a stream each time (%lu of %lu)",
       (unsigned long)readable, (unsigned long)[[gate files] count]);
  /* The senders that ended on the way took their shells with them. */
  NSString *left = Output([NSString stringWithFormat:
    @"ps -eo ppid=,args= | awk '$1 == %d' | grep -c '[p]rintf q'",
    (int)getpid()]);
  PASS([left intValue] == 0, "no sender of the breaks is left (%d)",
       [left intValue]);
  [gate stop];
}

#pragma mark - A wrong key, a wrong certificate

static VELiveSender *SenderTo(VELiveTestGate *gate, NSString *key,
                              VELiveFeed **feedOut)
{
  VEUploadStore *store = VEUploadTestStore();
  VELiveFeed *feed = [[[VELiveFeed alloc]
    initWithFolder: [store.directory stringByAppendingPathComponent: @"feed"]
          hasSound: NO] autorelease];
  [store prepare: NULL];
  [feed open: NULL];
  [feed showStillOfFile: nil size: NSMakeSize(320, 240) rate: 30];
  *feedOut = feed;
  return [[[VELiveSender alloc]
    initWithFeed: feed quality: Lightest()
          target: [VELiveTarget targetWithServer: gate.server key: key]
           store: store] autorelease];
}

static void CheckRefusals(void)
{
  VELiveFeed *feed = nil;
  VELiveTestGate *gate = [VELiveTestGate gateWithKey: kKey
    directory: [folder stringByAppendingPathComponent: @"wrong"] tls: NO];
  VELiveSender *sender = SenderTo(gate, @"another-key", &feed);
  [sender start: NULL];
  PASS(Wait(sender, 20.0, ^BOOL { return sender.interruptions >= 1; })
       && sender.problem != nil,
       "a key that the server does not know: the stream is ended, and it "
       "is said (%s)", [sender.problem UTF8String]);
  PASS(![[[[gate connections] firstObject] objectForKey: @"key_ok"]
          boolValue] && sender.sendingFor < 3.0,
       "it never counts as running");
  [sender stop];
  [feed close];
  [gate stop];

  gate = [VELiveTestGate gateWithKey: kKey
    directory: [folder stringByAppendingPathComponent: @"tls"] tls: YES];
  sender = SenderTo(gate, kKey, &feed);
  [sender start: NULL];
  PASS(Wait(sender, 20.0, ^BOOL { return sender.hasGivenUp; }),
       "a certificate that nobody vouches for: nothing is sent and it is "
       "not tried again (%s)", [sender.problem UTF8String]);
  unsigned long long sent = 0;
  for (NSDictionary *connection in [gate connections])
    sent += [[connection objectForKey: @"bytes"] unsignedLongLongValue];
  PASS(sent == 0 && sender.bytesSent == 0,
       "the server got neither the key nor a picture (%llu bytes)", sent);
  [sender stop];
  [feed close];

  /* With the certificate of the test the same server is believed, so it
   * was the check that refused, and RTMPS works. */
  sender = SenderTo(gate, kKey, &feed);
  sender.certificatesFile = gate.certificate;
  [sender start: NULL];
  PASS(Wait(sender, 25.0, ^BOOL { return sender.sendingFor > 2.0; }),
       "over RTMPS with a certificate that is vouched for the stream runs "
       "(%s)", [sender.problem UTF8String] ?: "-");
  PASS([[[[gate connections] lastObject] objectForKey: @"key_ok"] boolValue],
       "and the server gets the key through TLS");
  [sender stop];
  [feed close];
  [gate stop];
}

int main(int argc, char **argv)
{
  (void)argc;
  /* Never the JACK server the user listens to, see t_Workers_Capture. */
  if (getenv("VE_TEST_JACK") == NULL)
    {
      char name[40];
      snprintf(name, sizeof(name), "ve-live-%d", (int)getpid());
      setenv("JACK_DEFAULT_SERVER", name, 1);
      setenv("VE_TEST_JACK", name, 1);
      execv(argv[0], argv);
      perror(argv[0]);
      return 1;
    }
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-live-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: folder
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  CheckArguments();
  NSTask *server = nil;
  withSound = [VEJackLink isBuiltIn];
  if (withSound)
    {
      server = Launch(@"jackd", @[ @"--no-realtime",
        @"-n", [NSString stringWithUTF8String: getenv("JACK_DEFAULT_SERVER")],
        @"-d", @"dummy", @"-r", @"44100", @"-p", @"1024" ]);
      for (int i = 0; i < 50 && ![VEJackLink canPlay]; i++)
        usleep(100000);
      PASS([VEJackLink canPlay] && [VESoundInput computerSound] != nil,
           "a JACK server of the test's own runs");
    }
  else
    {
      printf("This build has no JACK: the stream is measured without "
             "sound.\n");
      PASS([VESoundInput computerSound] == nil,
           "a build without JACK offers no sound of the computer");
    }
  const char *wanted = getenv("VE_LIVE_SECONDS");
  const char *only = getenv("VE_LIVE_ONLY");
  if (only == NULL || strcmp(only, "run") == 0)
    CheckMeasuredRun(wanted != NULL ? atof(wanted) : 12.0);
  if (only == NULL || strcmp(only, "refusals") == 0)
    CheckRefusals();
  if (only == NULL || strcmp(only, "trouble") == 0)
    CheckTrouble();
  Paint(NO);
  [server terminate];
  [server waitUntilExit];
  [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}

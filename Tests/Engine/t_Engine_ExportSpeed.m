/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * An export does no work that nobody sees or hears, and what it leaves out
 * costs no quality: the colours of the file are those of the shots, every
 * frame is the one that belongs there, and a film that is exported as
 * sound alone does not render its pictures. Work is counted in time of the
 * processor, so that a busy machine says the same as an idle one.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#include <stdio.h>
#include <sys/resource.h>

#import "Testing.h"
#import "../../Engine/VEExportTask.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "../../Model/VETrack.h"
#import "../../Workers/VEExportSettings.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

static const double kSeconds = 6.0;

/* Processor time of the programs that were started and have ended. */
static double secondsOfHelpers(void)
{
  struct rusage usage;
  getrusage(RUSAGE_CHILDREN, &usage);
  return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec
         + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

/* Full HD with colours that change from pixel to pixel, a picture that is
 * different in every frame, frames that depend on later ones, and a tone. */
static NSString *shot(void)
{
  NSString *path =
    [VETestFixtureDir() stringByAppendingPathComponent: @"shot.mp4"];
  if (![[NSFileManager defaultManager] fileExistsAtPath: path]
      && !VETestRunShell([NSString stringWithFormat:
        @"ffmpeg -nostdin -v error -y -f lavfi -i testsrc2=s=1920x1080:r=25 "
        @"-f lavfi -i sine=f=440:r=48000 -af volume=8 -t %g -c:v libx264 "
        @"-preset veryfast -bf 2 -g 50 -crf 14 -pix_fmt yuv420p "
        @"-colorspace bt709 -color_primaries bt709 -color_trc bt709 "
        @"-c:a aac -b:a 160k -ac 2 '%@'", kSeconds, path]))
    {
      fprintf(stderr, "FATAL: no shot\n");
      exit(2);
    }
  return path;
}

static VEProject *film(void)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 1920;
  project.settings.height = 1080;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: shot()];
  asset.durationSeconds = kSeconds;
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = kSeconds;
  [project.timeline appendClipsToMain: @[ clip ]];
  return project;
}

/* Exports and says what melt was started with and what it cost. */
static NSString *exported(VEProject *project, NSString *name,
                          NSDictionary *more, NSArray **arguments,
                          double *cost)
{
  NSString *path = [VETestFixtureDir() stringByAppendingPathComponent: name];
  NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:
    @{ VEExportWidthKey: @(project.settings.width),
       VEExportHeightKey: @(project.settings.height),
       VEExportFPSKey: @(project.settings.fps) }];
  [settings addEntriesFromDictionary: more];
  NSError *error = nil;
  NSString *xml = [VEMLTEngine exportXMLStringForProject: project
    width: project.settings.width height: project.settings.height
    fps: project.settings.fps error: &error];
  if (xml == nil)
    return nil;
  __block BOOL done = NO;
  __block BOOL failed = NO;
  VEExportTask *task =
    [[VEExportTask alloc] initWithXMLString: xml
                                  outputURL: [NSURL fileURLWithPath: path]
                                   settings: settings];
  task.completionHandler = ^(NSURL *url, NSError *e) {
    if (e != nil)
      fprintf(stderr, "no export: %s\n", e.localizedDescription.UTF8String);
    failed = e != nil;
    done = YES;
  };
  double before = secondsOfHelpers();
  [task start];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 600.0];
  while (!done && [deadline timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
  *cost = secondsOfHelpers() - before;
  *arguments = [[[task meltArguments] retain] autorelease];
  [task release];
  return done && !failed ? path : nil;
}

static NSString *textOf(NSString *command)
{
  FILE *pipe = popen(command.UTF8String, "r");
  NSMutableData *data = [NSMutableData data];
  char buffer[4096];
  size_t n;
  while (pipe != NULL && (n = fread(buffer, 1, sizeof(buffer), pipe)) > 0)
    [data appendBytes: buffer length: n];
  if (pipe != NULL)
    pclose(pipe);
  return [[[NSString alloc] initWithData: data
                                encoding: NSUTF8StringEncoding] autorelease];
}

/* A number that ffmpeg's comparison prints after a name, such as "u:". */
static double numberAfter(NSString *text, NSString *name)
{
  NSRange found = [text rangeOfString: name options: NSBackwardsSearch];
  return found.location == NSNotFound ? -1.0
    : [[text substringFromIndex: NSMaxRange(found)] doubleValue];
}

static void checkPictures(void)
{
  NSArray *arguments = nil;
  double cost = 0.0;
  NSString *path = exported(film(), @"pictures.mp4",
                            @{ VEExportVideoBitrateKey: @40000 },
                            &arguments, &cost);
  PASS(path != nil, "a Full HD shot is exported");
  PASS([arguments containsObject: @"mlt_image_format=yuv420p"]
       && [arguments containsObject: @"pix_fmt=yuv420p"],
       "melt hands the pictures to the encoder as the encoder wants them");

  NSString *said = textOf([NSString stringWithFormat:
    @"ffmpeg -nostdin -i '%@' -i '%@' -lavfi '[0:v][1:v]psnr' -an -f null - "
    @"2>&1 | grep 'PSNR y:'", path, shot()]);
  double y = numberAfter(said, @" y:"), u = numberAfter(said, @" u:");
  double v = numberAfter(said, @" v:"), worst = numberAfter(said, @" min:");
  double average = numberAfter(said, @" average:");
  PASS(y > 38.0, "the file shows the shot (%.1f dB)", y);
  PASS(u > y && v > y, "its colours are not resampled on the way "
       "(%.1f and %.1f dB, brightness %.1f dB)", u, v, y);
  PASS(worst > average - 6.0, "and every frame is the one that belongs "
       "there (the worst %.1f dB of %.1f dB)", worst, average);
}

static void checkSoundAlone(void)
{
  double before = secondsOfHelpers();
  VETestRunShell([NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -threads 1 -i '%@' -an -f null -", shot()]);
  double reading = secondsOfHelpers() - before;

  NSArray *arguments = nil;
  double cost = 0.0;
  NSString *path = exported(film(), @"sound.m4a",
    @{ VEExportAudioOnlyKey: @YES, VEExportFormatKey: @"ipod",
       VEExportAudioBitrateKey: @192 }, &arguments, &cost);
  PASS(path != nil, "the film is exported as sound alone");
  PASS([arguments containsObject: @"video_off=1"],
       "melt is told not to render pictures");
  PASS(cost < reading * 0.8, "which costs %.2f s of the processor, less "
       "than reading the pictures alone would (%.2f s)", cost, reading);

  VETestSound sound = VETestFileSound(path);
  double tone = VETestLevelOfFrequency(sound, 440.0);
  PASS(fabs(sound.count / 48000.0 - kSeconds) < 0.1 && tone > 0.3,
       "and it has the film's sound in its whole length (%.2f s, the tone "
       "at %.2f)", sound.count / 48000.0, tone);
  VETestFreeSound(sound);
  NSString *streams = textOf([NSString stringWithFormat:
    @"ffprobe -v error -show_entries stream=codec_type -of csv=p=0 '%@'",
    path]);
  PASS([streams rangeOfString: @"video"].location == NSNotFound,
       "and no pictures");
}

/* What a purpose asks of the encoder. */
static NSString *presetOf(VEExportPurpose purpose, void (^change)(VEExportSettings *))
{
  VEProject *project = film();
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: purpose project: project];
  if (change != nil)
    change(settings);
  return [settings taskSettingsForProject: project][VEExportEncoderPresetKey];
}

/* A film that is kept gets all the time the encoder wants. One for a web
 * site or of a screen is encoded faster where that cannot be seen at the
 * bitrate of its purpose; whoever lowers the bitrate or picks another
 * codec gets the careful encoder again. */
static void checkPresets(void)
{
  PASS(presetOf(VEExportPurposeBest, nil) == nil
       && presetOf(VEExportPurposeMail, nil) == nil
       && presetOf(VEExportPurposeCustom, nil) == nil,
       "a film to keep, one to mail and one with settings of the user's "
       "own are encoded as carefully as before");
  PASS([presetOf(VEExportPurposeWeb, nil) isEqual: @"faster"]
       && [presetOf(VEExportPurpose1080, nil) isEqual: @"faster"]
       && [presetOf(VEExportPurposeUpright, nil) isEqual: @"faster"],
       "one for the web is encoded faster (%s)",
       [presetOf(VEExportPurposeWeb, nil) UTF8String]);
  PASS([presetOf(VEExportPurposeScreen, nil) isEqual: @"veryfast"],
       "a screen recording faster still (%s)",
       [presetOf(VEExportPurposeScreen, nil) UTF8String]);
  PASS(presetOf(VEExportPurposeWeb, ^(VEExportSettings *settings) {
         settings.videoKbps = settings.videoKbps / 2;
       }) == nil, "not at a bitrate below that of the purpose");
  PASS(presetOf(VEExportPurposeWeb, ^(VEExportSettings *settings) {
         settings.codec = VEExportCodecH265;
       }) == nil, "and not with another codec");

  NSArray *careful = nil, *fast = nil;
  double carefulCost = 0.0, fastCost = 0.0;
  NSDictionary *web = @{ VEExportVideoBitrateKey: @6200, VEExportGOPKey: @50 };
  NSMutableDictionary *faster = [NSMutableDictionary dictionaryWithDictionary: web];
  faster[VEExportEncoderPresetKey] = @"faster";
  NSString *slow = exported(film(), @"careful.mp4", web, &careful,
                            &carefulCost);
  NSString *quick = exported(film(), @"faster.mp4", faster, &fast, &fastCost);
  PASS(slow != nil && quick != nil && [fast containsObject: @"preset=faster"]
       && [careful filteredArrayUsingPredicate: [NSPredicate
            predicateWithFormat: @"SELF BEGINSWITH 'preset='"]].count == 0,
       "the encoder is told so");
  double sizes[2], decibels[2];
  NSString *files[2] = { slow, quick };
  for (int i = 0; i < 2; i++)
    {
      sizes[i] = [[[NSFileManager defaultManager]
        attributesOfItemAtPath: files[i] error: NULL] fileSize];
      decibels[i] = numberAfter(textOf([NSString stringWithFormat:
        @"ffmpeg -nostdin -i '%@' -i '%@' -lavfi '[0:v][1:v]psnr' -an "
        @"-f null - 2>&1 | grep 'PSNR y:'", files[i], shot()]), @" average:");
    }
  PASS(fastCost < carefulCost, "which takes less of the processor (%.1f s "
       "instead of %.1f s)", fastCost, carefulCost);
  PASS(sizes[1] < sizes[0] * 1.05 && decibels[1] > decibels[0] - 1.0,
       "for a file of the same size that shows the same (%.0f and %.0f kB, "
       "%.1f and %.1f dB)", sizes[1] / 1000.0, sizes[0] / 1000.0,
       decibels[1], decibels[0]);
  BOOL refused = NO;
  @try
    {
      [[[VEExportTask alloc] initWithXMLString: @"<mlt/>"
          outputURL: [NSURL fileURLWithPath: @"/tmp/none.mp4"]
           settings: @{ VEExportEncoderPresetKey: @"quick" }] autorelease];
    }
  @catch (NSException *exception)
    {
      refused = YES;
    }
  PASS(refused, "a preset that does not exist is refused");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  checkPictures();
  checkSoundAlone();
  checkPresets();
  VETestCleanupFixtures();
  [arp release];
  return 0;
}

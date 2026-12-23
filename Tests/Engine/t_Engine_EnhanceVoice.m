/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Enhance Voice on a clip: the film plays and exports the processed sound,
 * at the right place whatever part of the media the clip shows and however
 * fast, and volume comes after it. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEMLTEngine.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"
#import "VEVoiceCache.h"
#import "VEWaveformStore.h"
#import "VoiceEnhanceSettings.h"
#import "VoiceTestSound.h"

/* Runs until the file is there or could not be made. */
static BOOL waitFor(VEVoiceRequest *request)
{
  VEVoiceCache *cache = [VEVoiceCache sharedCache];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 120.0];
  while ([limit timeIntervalSinceNow] > 0.0)
    {
      VEVoiceState state = [cache stateOfRequest: request];
      if (state == VEVoiceStateReady || state == VEVoiceStateFailed)
        return state == VEVoiceStateReady;
      [[NSRunLoop currentRunLoop]
        runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
  return NO;
}

static double db(double level)
{
  return 20.0 * log10(MAX(level, 1e-6));
}

/* The largest difference in level between two sounds, in dB, compared in
 * steps of 50 ms; what is quieter than -45 dB in both does not count. */
static double difference(VETestSound a, VETestSound b, double gain)
{
  double worst = 0.0;
  NSInteger count = MIN(a.count, b.count) / 2400;
  for (NSInteger i = 1; i + 1 < count; i++)
    {
      VETestSound x = VETestPartOfSound(a, i * 0.05, 0.05);
      VETestSound y = VETestPartOfSound(b, i * 0.05, 0.05);
      double one = db(VETestLevel(x)), other = db(VETestLevel(y)) + gain;
      if (MAX(one, other) > -35.0)
        worst = MAX(worst, fabs(one - other));
      VETestFreeSound(x);
      VETestFreeSound(y);
    }
  return worst;
}

static VEProject *film(NSString *path, VEMediaType type)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = 320;
  project.settings.height = 180;
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = type;
  asset.hasAudio = YES;
  asset.durationSeconds = 6.0;
  [project addAsset: asset];
  return project;
}

/* The sound of the film with a clip changed in some way must be that of
 * the processed file changed in the same way. */
static void compare(const char *what, NSString *media, VEVoiceRequest *voice,
                    double gain, void (^change)(VEClip *clip))
{
  NSString *processed = [[VEVoiceCache sharedCache] pathOfRequest: voice];
  VETestSound sounds[2];
  double lengths[2];
  for (int i = 0; i < 2; i++)
    {
      VEProject *project = i == 0 ? film(media, VEMediaTypeVideo)
                                  : film(processed, VEMediaTypeAudio);
      VEMediaAsset *asset = project.assets[0];
      VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
      clip.sourceOut = 6.0;
      change(clip);
      clip.enhancesVoice = i == 0;
      if (i == 1)
        clip.volume = 1.0;
      if (i == 0)
        [project.timeline appendClipsToMain: @[ clip ]];
      else
        {
          VETrack *music = nil;
          for (VETrack *track in project.timeline.tracks)
            if (track.kind == VETrackKindMusic)
              music = track;
          [music addClip: clip];
        }
      VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
      NSError *error = nil;
      BOOL built = [engine synchronizeWithProject: project error: &error];
      if (!built)
        NSLog(@"%@", error);
      lengths[i] = [engine duration];
      sounds[i] = VETestEngineSound(engine, 0.0, lengths[i], 0);
    }
  double worst = difference(sounds[0], sounds[1], gain);
  PASS(fabs(lengths[0] - lengths[1]) < 0.05, "%s: the film is as long as ever",
       what);
  PASS(db(VETestLevel(sounds[0])) > -35.0 && worst < 1.0,
       "%s: it plays the processed sound (%.1f dB, off by %.2f dB)", what,
       db(VETestLevel(sounds[0])), worst);
  VETestFreeSound(sounds[0]);
  VETestFreeSound(sounds[1]);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *directory = VETestFixtureDir();
  [VEWaveformStore setCacheBaseDirectory:
    [directory stringByAppendingPathComponent: @"Cache"]];
  VEVoiceCache *cache = [VEVoiceCache sharedCache];
  cache.modelPath = [[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"../../Voice/VoiceModel/std.rnnn"];

  /* A noisy voice, one sentence loud, two quiet, in a video. */
  double levels[3] = { -32.0, -14.0, -30.0 };
  double times[3][2];
  NSString *noisy = [VoiceTestSound addNoiseTo:
    [VoiceTestSound writeSentencesNamed: @"voice.wav" levels: levels
                                  times: times]];
  NSString *video = [directory stringByAppendingPathComponent: @"voice.mp4"];
  [VoiceTestSound runFFmpeg: @[ @"-y", @"-f", @"lavfi", @"-i",
    @"testsrc=size=320x180:rate=25", @"-i", noisy, @"-shortest",
    @"-c:v", @"mpeg4", @"-c:a", @"aac", @"-b:a", @"192k", video ]];

  VEProject *project = film(video, VEMediaTypeVideo);
  VEMediaAsset *asset = project.assets[0];
  asset.durationSeconds = times[2][1];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = times[2][1];
  [project.timeline appendClipsToMain: @[ clip ]];

  PASS([[VEVoiceRequest requestsOfProject: project] count] == 0,
       "nothing is processed that nobody asked for");
  clip.enhancesVoice = YES;
  VEVoiceRequest *request = [[VEVoiceRequest requestsOfProject: project]
                              firstObject];
  PASS(request != nil && [cache pathOfRequest: request] == nil,
       "switched on, the sound is asked for");

  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  PASS([engine synchronizeWithProject: project error: NULL],
       "until it is ready the film plays the recorded sound");
  VETestSound original = VETestEngineSound(engine, 0.0, [engine duration], 0);
  NSError *error = nil;
  NSString *xml = [VEMLTEngine exportXMLStringForProject: project width: 320
                                height: 180 fps: 25.0 error: &error];
  PASS(xml == nil && [error code] == VEMediaEngineErrorVoiceNotReady
       && [[error localizedDescription] length] > 0,
       "but it is not exported that way: %s",
       [[error localizedDescription] UTF8String]);

  [cache setRequests: @[ request ] forOwner: project];
  BOOL ready = waitFor(request);
  PASS(ready, "the sound is made (%s)",
       [[[cache errorOfRequest: request] description] UTF8String]);

  NSString *path = VETestExport(project, @"enhanced.mp4", nil, &error);
  PASS(path != nil, "now the film is exported (%s)",
       [[error description] UTF8String]);
  VETestSound film = VETestFileSound(path);
  double before[3], after[3];
  for (int i = 0; i < 3; i++)
    {
      double length = times[i][1] - times[i][0];
      VETestSound a = VETestPartOfSound(original, times[i][0], length);
      VETestSound b = VETestPartOfSound(film, times[i][0], length);
      before[i] = db(VETestLevel(a));
      after[i] = db(VETestLevel(b));
      VETestFreeSound(a);
      VETestFreeSound(b);
    }
  double spreadBefore = before[1] - MIN(before[0], before[2]);
  double spreadAfter = MAX(after[0], MAX(after[1], after[2]))
                       - MIN(after[0], MIN(after[1], after[2]));
  PASS(spreadBefore > 10.0 && spreadAfter < 5.0,
       "in the exported film the sentences are as loud as each other "
       "(%.1f dB apart, %.1f before)", spreadAfter, spreadBefore);
  VETestSound pause = VETestPartOfSound(original, times[0][1] + 0.4,
                                        times[1][0] - times[0][1] - 0.5);
  VETestSound quiet = VETestPartOfSound(film, times[0][1] + 0.4,
                                        times[1][0] - times[0][1] - 0.5);
  PASS(db(VETestLevel(quiet)) < db(VETestLevel(pause)) - 6.0,
       "and the pauses are quieter (%.1f dB, %.1f before)",
       db(VETestLevel(quiet)), db(VETestLevel(pause)));
  /* An encoder may shift all sound a little; a film without Enhance Voice
   * has to be the measure of that. */
  clip.enhancesVoice = NO;
  NSString *plain = VETestExport(project, @"plain.mp4", nil, &error);
  clip.enhancesVoice = YES;
  VoiceTestSound *processed =
    [VoiceTestSound soundOfFile: [cache pathOfRequest: request]];
  double shift = [[VoiceTestSound soundOfFile: path] delayBehind: processed];
  double usual = [[VoiceTestSound soundOfFile: plain]
    delayBehind: [VoiceTestSound soundOfFile: video]];
  PASS(fabs(shift - usual) < 1.0,
       "the sound is at its place (%.1f ms, %.1f ms without)", shift, usual);

  NSData *picture = VETestFilePicture(path, 1.0, 320, 180);
  clip.enhancesVoice = NO;
  [engine synchronizeWithProject: project error: NULL];
  double changed = VETestPictureDifference(picture,
    VETestEnginePicture(engine, 1.0, 320, 180));
  PASS(changed < 8.0, "the picture is the same (%.1f)", changed);
  VETestSound off = VETestEngineSound(engine, 0.0, [engine duration], 0);
  PASS(difference(off, original, 0.0) < 0.2,
       "switched off, the recorded sound is back at once");

  compare("a part of it", video, request, 0.0, ^(VEClip *c) {
    c.sourceIn = 1.4;
    c.sourceOut = 5.0;
  });
  compare("at half volume", video, request, 20.0 * log10(0.5), ^(VEClip *c) {
    c.volume = 0.5;
  });
  compare("twice as fast", video, request, 0.0, ^(VEClip *c) {
    c.sourceIn = 1.0;
    c.sourceOut = 5.0;
    c.speed = 2.0;
    c.keepsPitch = NO;
  });
  compare("backwards", video, request, 0.0, ^(VEClip *c) {
    c.sourceIn = 1.0;
    c.sourceOut = 5.0;
    c.reversed = YES;
  });

  /* The same file with the same settings, whatever part a clip shows. */
  clip.enhancesVoice = YES;
  [project.timeline splitClipWithID: clip.uniqueID atTime: 2.0];
  PASS([[VEVoiceRequest requestsOfProject: project] count] == 1,
       "both parts of a split clip use the same file");
  clip.voiceSettings = [[VoiceEnhanceSettings settingsWithPreset:
    VoiceEnhancePresetStrong] dictionaryRepresentation];
  PASS([[VEVoiceRequest requestsOfProject: project] count] == 2,
       "another preset is another file");

  VETestFreeSound(original);
  VETestFreeSound(film);
  VETestFreeSound(off);
  VETestFreeSound(pause);
  VETestFreeSound(quiet);
  [cache setRequests: nil forOwner: project];
  [VoiceTestSound removeDirectory];
  [arp release];
  return 0;
}

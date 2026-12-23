/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The files that Enhance Voice makes: once for each sound, only while
 * somebody needs them, and gone when nobody has used them for long. */

#import <Foundation/Foundation.h>
#import <sys/time.h>
#import "Testing.h"

#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEVoiceCache.h"
#import "VEWaveformStore.h"
#import "VoiceEnhanceSettings.h"
#import "VoiceTestSound.h"

static VEVoiceCache *cache;

static void run(double seconds)
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL becomes(VEVoiceRequest *request, VEVoiceState state)
{
  for (int i = 0; i < 1200; i++)
    {
      if ([cache stateOfRequest: request] == state)
        return YES;
      run(0.05);
    }
  return NO;
}

static VEVoiceRequest *requestFor(NSString *path, VoiceEnhancePreset preset)
{
  VEProject *project = [[VEProject new] autorelease];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.hasAudio = YES;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = 1.0;
  clip.enhancesVoice = YES;
  clip.voiceSettings = [[VoiceEnhanceSettings settingsWithPreset: preset]
                         dictionaryRepresentation];
  return [VEVoiceRequest requestForClip: clip inProject: project];
}

static NSUInteger filesIn(NSString *directory)
{
  return [[[NSFileManager defaultManager]
            contentsOfDirectoryAtPath: directory error: NULL] count];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *directory = [VoiceTestSound directory];
  [VEWaveformStore setCacheBaseDirectory:
    [directory stringByAppendingPathComponent: @"Cache"]];
  cache = [VEVoiceCache sharedCache];
  cache.modelPath = [[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"../../Voice/VoiceModel/std.rnnn"];
  double levels[3] = { -20.0, -14.0, -30.0 };
  double times[3][2];
  NSString *voice = [VoiceTestSound writeSentencesNamed: @"voice.wav"
                                                 levels: levels times: times];
  NSString *longOne = [directory stringByAppendingPathComponent: @"long.wav"];
  [VoiceTestSound runFFmpeg: @[ @"-y", @"-stream_loop", @"60", @"-i", voice,
                                longOne ]];

  id film = @"one film", other = @"another film";
  VEVoiceRequest *medium = requestFor(voice, VoiceEnhancePresetMedium);
  VEVoiceRequest *strong = requestFor(voice, VoiceEnhancePresetStrong);
  PASS([medium isEqual: requestFor(voice, VoiceEnhancePresetMedium)]
       && ![medium isEqual: strong],
       "equal settings are the same sound, others are not");
  PASS([cache stateOfRequest: medium] == VEVoiceStateNone
       && [cache pathOfRequest: medium] == nil, "nothing is there at first");

  __block int changes = 0;
  __block double furthest = 0.0;
  [[NSNotificationCenter defaultCenter]
    addObserverForName: VEVoiceCacheDidChangeNotification object: nil
                 queue: nil usingBlock: ^(NSNotification *note) {
      (void)note;
      changes++;
      furthest = MAX(furthest, [cache progressOfRequest: medium]);
    }];
  NSArray *both = @[ medium, strong ];
  [cache setRequests: both forOwner: film];
  PASS([cache stateOfRequest: medium] == VEVoiceStateRunning
       && [cache stateOfRequest: strong] == VEVoiceStateWaiting,
       "one is made after the other");
  PASS(becomes(medium, VEVoiceStateReady), "the first gets ready");
  PASS(changes > 1 && furthest == 1.0, "and says how far it is");
  PASS(becomes(strong, VEVoiceStateReady), "then the second");
  NSString *path = [cache pathOfRequest: medium];
  PASS(path != nil && filesIn(cache.cacheDirectory) == 2,
       "two files are in the cache and nothing else");
  NSDate *made = [[[NSFileManager defaultManager]
    attributesOfItemAtPath: path error: NULL] fileModificationDate];
  [cache setRequests: nil forOwner: film];
  [cache setRequests: both forOwner: film];
  PASS([cache stateOfRequest: medium] == VEVoiceStateReady && made != nil,
       "a sound that is there is ready at once");

  /* Two films want the same sound; it goes on until neither does. */
  VEVoiceRequest *slow = requestFor(longOne, VoiceEnhancePresetMedium);
  NSArray *one = @[ slow ];
  [cache setRequests: one forOwner: film];
  [cache setRequests: one forOwner: other];
  run(0.3);
  [cache setRequests: nil forOwner: film];
  run(0.3);
  PASS([cache stateOfRequest: slow] == VEVoiceStateRunning,
       "what another film needs goes on");
  [cache setRequests: nil forOwner: other];
  PASS(becomes(slow, VEVoiceStateNone), "what nobody needs is given up");
  PASS(filesIn(cache.cacheDirectory) == 2, "and leaves nothing behind");

  /* Off and on again before it has stopped. */
  [cache setRequests: one forOwner: film];
  run(0.2);
  [cache setRequests: nil forOwner: film];
  [cache setRequests: one forOwner: film];
  run(1.0);
  PASS([cache stateOfRequest: slow] == VEVoiceStateRunning,
       "switched off and on again, it starts again");
  [cache setRequests: nil forOwner: film];
  becomes(slow, VEVoiceStateNone);

  /* No sound in the file. */
  NSString *text = [directory stringByAppendingPathComponent: @"text.wav"];
  [@"This is no sound" writeToFile: text atomically: YES
                          encoding: NSUTF8StringEncoding error: NULL];
  VEVoiceRequest *broken = requestFor(text, VoiceEnhancePresetMedium);
  NSArray *wrong = @[ broken ];
  [cache setRequests: wrong forOwner: film];
  PASS(becomes(broken, VEVoiceStateFailed)
       && [[[cache errorOfRequest: broken] localizedDescription] length] > 0,
       "a file that cannot be read fails and says why: %s",
       [[[cache errorOfRequest: broken] localizedDescription] UTF8String]);
  [cache setRequests: wrong forOwner: film];
  PASS([cache stateOfRequest: broken] == VEVoiceStateFailed,
       "it is not tried over and over");
  [cache setRequests: nil forOwner: film];

  /* A file that is written anew has another sound. */
  [[NSFileManager defaultManager] removeItemAtPath: voice error: NULL];
  [[NSFileManager defaultManager] copyItemAtPath: longOne toPath: voice
                                           error: NULL];
  VEVoiceRequest *anew = requestFor(voice, VoiceEnhancePresetMedium);
  PASS(![anew isEqual: medium]
       && [cache stateOfRequest: anew] == VEVoiceStateNone,
       "a file that was recorded again is another one");

  /* Cleaning up. */
  struct timeval longAgo[2] = { { time(NULL) - 40 * 86400, 0 },
                                { time(NULL) - 40 * 86400, 0 } };
  utimes([path fileSystemRepresentation], longAgo);
  NSString *left = [cache.cacheDirectory stringByAppendingPathComponent:
    @"abc.unfinished-999999999.wav"];
  [@"x" writeToFile: left atomically: NO encoding: NSUTF8StringEncoding
              error: NULL];
  [cache removeFilesUnusedForDays: 30.0];
  PASS([cache pathOfRequest: medium] == nil
       && [cache pathOfRequest: strong] != nil
       && filesIn(cache.cacheDirectory) == 1,
       "what was not used for a month or was left unfinished is removed");

  [VoiceTestSound removeDirectory];
  [arp release];
  return 0;
}

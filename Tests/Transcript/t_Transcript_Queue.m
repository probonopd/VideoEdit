/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Speech is recognized in the background, file by file, gives way to what is
 * more important, goes on where it stopped and never does anything twice. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NSTask+VELaunch.h"
#import "VEBackgroundTask.h"
#import "VEPreferences.h"
#import "VESoundLevels.h"
#import "VESpeechEngine.h"
#import "VESpeechQueue.h"
#import "VESpeechStore.h"
#import "VETestSpeech.h"
#import "VEToolLocator.h"
#import "VEWaveformStore.h"
#include <unistd.h>

static VETestSpeechService *service;
static VESpeechQueue *queue;
static BOOL busy = NO;

static void run(double seconds)
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

/* Waits until so many recognizers were asked for in all. */
static BOOL asked(NSUInteger count)
{
  for (int i = 0; i < 600 && [service.recognizers count] < count; i++)
    run(0.05);
  return [service.recognizers count] == count;
}

static NSString *text(NSString *path)
{
  VESpeech *speech = [[VESpeechStore sharedStore]
    speechOfFile: path model: [queue modelID] language: nil];
  return [[speech.words valueForKey: @"text"]
           componentsJoinedByString: @" "];
}

/* A tone from 0 to 4 s and from 6 to 10 s. */
static NSString *sound(NSString *folder, NSString *name)
{
  NSString *path = [folder stringByAppendingPathComponent: name];
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: [VEToolLocator pathOfExecutable: @"ffmpeg"]];
  [task setArguments: @[ @"-v", @"error", @"-y", @"-f", @"lavfi", @"-i",
    @"aevalsrc=0.3*sin(2*PI*300*t)*(lt(t\\,4)+gt(t\\,6)):d=10:s=16000",
    path ]];
  [task launchRegistered];
  [task waitUntilExit];
  return path;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-speech-%d", (int)getpid()]];
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath: folder withIntermediateDirectories: YES
                    attributes: nil error: NULL];
  [VEWaveformStore setCacheBaseDirectory:
    [folder stringByAppendingPathComponent: @"cache"]];
  [[VEPreferences sharedPreferences] resetToDefaults];

  NSString *first = sound(folder, @"first.wav");
  NSString *second = sound(folder, @"second.wav");

  /* --- the loudness --- */
  NSError *error = nil;
  VESoundLevels *levels = [VESoundLevels levelsOfFile: first task: nil
                                                error: &error];
  PASS(fabs([levels duration] - 10.0) < 0.05
       && [levels levelAtTime: 2.0] > -20.0
       && [levels levelAtTime: 5.0] <= -95.0
       && [levels highestLevelFrom: 4.5 to: 6.5] > -20.0
       && [levels highestLevelFrom: 4.5 to: 5.5] <= -95.0,
       "it is known where it is loud (%.1f dB) and where it is quiet",
       [levels levelAtTime: 2.0]);
  PASS([VESoundLevels levelsOfFile: @"/nowhere.wav" task: nil error: &error]
         == nil && [[error localizedDescription] length] > 0,
       "a file that cannot be read has a reason");

  service = [VETestSpeechService new];
  queue = [VESpeechQueue new];
  queue.service = service;
  queue.isBusy = ^BOOL { return busy; };
  NSObject *film = [[NSObject new] autorelease];
  NSObject *other = [[NSObject new] autorelease];

  /* --- one after the other --- */
  PASS([queue stateOfFile: first] == VESpeechStateNone,
       "nothing begins by itself");
  [queue recognizeFile: first length: 10.0 vocabulary: @[ @"Gershwin" ]
              forOwner: film];
  [queue recognizeFile: second length: 10.0 vocabulary: nil forOwner: film];
  PASS(asked(1), "the first file is recognized");
  VETestRecognizer *recognizer = [service last];
  PASS_EQUAL(recognizer.path, first, "the one that was asked for");
  PASS_EQUAL(recognizer.ranges, (@[ @[ @0.0, @10.0 ] ]), "all of it");
  PASS([recognizer.modelID isEqualToString: @"small"]
       && recognizer.language == nil
       && [recognizer.vocabulary isEqual: @[ @"Gershwin" ]],
       "with the best model, in any language, expecting the names");
  PASS([queue stateOfFile: first] == VESpeechStateRunning
       && [queue stateOfFile: second] == VESpeechStateWaiting,
       "the second waits");

  /* --- bit by bit --- */
  __block NSUInteger told = 0;
  id observer = [[NSNotificationCenter defaultCenter]
    addObserverForName: VESpeechQueueDidChangeNotification object: queue
                 queue: nil usingBlock: ^(NSNotification *note) {
      if ([[note userInfo][@"files"] containsObject: first])
        told++;
    }];
  [recognizer say: @"Hello there." at: 0.5];
  [recognizer reach: 0.2];
  PASS_EQUAL(text(first), @"Hello there.", "the first words can be used at once");
  PASS(told == 2 && fabs([queue progressOfFile: first] - 0.2) < 1e-9,
       "and it is told how far it is");
  /* Whisper is known to write something into silence. */
  [recognizer say: @"Thanks." at: 4.8];
  PASS_EQUAL(text(first), @"Hello there.",
             "what was said in silence was not said");
  [recognizer say: @"We begin." at: 7.0];

  /* --- it gives way --- */
  busy = YES;
  run(0.8);
  PASS(recognizer.isPaused && [queue stateOfFile: first] == VESpeechStatePaused,
       "it stands still while something else needs the computer");
  busy = NO;
  run(0.8);
  PASS(!recognizer.isPaused
       && [queue stateOfFile: first] == VESpeechStateRunning,
       "and goes on afterwards");

  /* --- stopped, and gone on with --- */
  [queue removeOwner: film];
  PASS(recognizer.isCancelled && [queue stateOfFile: first] == VESpeechStateNone,
       "when its project is closed it stops");
  run(0.8);
  PASS([service.recognizers count] == 1, "for good");
  [queue release];
  queue = [VESpeechQueue new];
  queue.service = service;
  queue.isBusy = ^BOOL { return busy; };
  [queue resumeFile: @"/nowhere.wav" length: 10.0 vocabulary: nil
           forOwner: film];
  [queue resumeFile: first length: 10.0 vocabulary: nil forOwner: film];
  PASS(asked(2), "it goes on the next time");
  recognizer = [service last];
  PASS([recognizer.ranges count] == 1
       && fabs([recognizer.ranges[0][0] doubleValue] - 7.75) < 1e-6
       && [recognizer.ranges[0][1] doubleValue] == 10.0,
       "where it stopped (%s)", [[recognizer.ranges description] UTF8String]);
  [recognizer say: @"The end." at: 8.5];
  [recognizer endWithError: nil];
  PASS_EQUAL(text(first), @"Hello there. We begin. The end.",
             "nothing is lost and nothing is there twice");
  PASS([queue stateOfFile: first] == VESpeechStateComplete,
       "then it is complete");

  /* --- never twice --- */
  [queue recognizeFile: first length: 10.0 vocabulary: nil forOwner: other];
  [queue resumeFile: first length: 10.0 vocabulary: nil forOwner: other];
  run(0.8);
  PASS([service.recognizers count] == 2, "a complete one is not done again");
  service.installed = @"tiny";
  PASS_EQUAL(text(first), @"Hello there. We begin. The end.",
             "also not when there is another model now");

  /* --- cancelled by the user --- */
  [queue recognizeFile: second length: 10.0 vocabulary: nil forOwner: film];
  PASS(asked(3) && [[service last].modelID isEqualToString: @"tiny"],
       "a model that is there is used although another one would suit better");
  [[service last] say: @"One two." at: 1.0];
  [queue cancelFile: second];
  PASS([service last].isCancelled
       && [text(second) isEqualToString: @"One two."],
       "what was recognized until then stays");
  [queue resumeFile: second length: 10.0 vocabulary: nil forOwner: film];
  run(0.8);
  PASS([service.recognizers count] == 3, "and it does not begin again by itself");

  /* --- a failure --- */
  [queue recognizeFile: second length: 10.0 vocabulary: nil forOwner: film];
  asked(4);
  [[service last] endWithError: [NSError errorWithDomain: @"Test" code: 1
    userInfo: @{ NSLocalizedDescriptionKey: @"No memory." }]];
  PASS([queue stateOfFile: second] == VESpeechStateFailed
       && [[[queue errorOfFile: second] localizedDescription]
            isEqualToString: @"No memory."], "a failure is told");
  [queue recognizeFile: second length: 10.0 vocabulary: nil forOwner: film];
  PASS(asked(5) && [queue stateOfFile: second] == VESpeechStateRunning,
       "and it can be tried again");

  /* --- several ranges --- */
  [queue cancelFile: second];
  VESpeech *parts = [[[VESpeech alloc] initWithWords: @[] language: nil
    covered: @[ @[ @2.0, @3.0 ] ] complete: NO] autorelease];
  [[VESpeechStore sharedStore] setSpeech: parts ofFile: second model: @"tiny"
                                language: nil error: NULL];
  [queue recognizeFile: second length: 10.0 vocabulary: nil forOwner: film];
  asked(6);
  recognizer = [service last];
  PASS_EQUAL(recognizer.ranges, (@[ @[ @0.0, @2.0 ], @[ @3.0, @10.0 ] ]),
             "only what is missing is asked for");
  [recognizer say: @"later" at: 3.2];
  PASS_EQUAL([[[VESpeechStore sharedStore] ownSpeechOfFile: second
                model: @"tiny" language: nil] missingInLength: 10.0],
             (@[ @[ @(3.2 + 0.35), @10.0 ] ]),
             "words of the second range say that the first is done");

  /* --- once more --- */
  [queue cancelFile: second];
  VESpeechStore *store = [VESpeechStore sharedStore];
  [queue recognizeFileAgain: first length: 10.0 vocabulary: nil
                   forOwner: film];
  NSArray *all = @[ @[ @0.0, @10.0 ] ];
  PASS(asked(7) && [[service last].modelID isEqualToString: @"tiny"]
       && [[service last].ranges isEqual: all],
       "a complete one can be recognized again, from the beginning");
  [[service last] say: @"Other words." at: 0.5];
  PASS_EQUAL(text(first), @"Hello there. We begin. The end.",
             "until that is done its words stay");
  [queue cancelFile: first];
  PASS_EQUAL(text(first), @"Hello there. We begin. The end.",
             "and when it is cancelled");
  [queue recognizeFileAgain: first length: 10.0 vocabulary: nil
                   forOwner: film];
  asked(8);
  [[service last] say: @"Other" at: 0.5];
  [queue removeOwner: film];
  [queue resumeFile: first length: 10.0 vocabulary: nil forOwner: film];
  PASS(asked(9) && [[[service last].ranges firstObject][0] doubleValue] > 0.5,
       "it goes on after the project was closed");
  [[service last] say: @"words." at: 1.0];
  [[service last] endWithError: nil];
  PASS_EQUAL(text(first), @"Other words.", "then the new ones take over");
  PASS([store ownSpeechOfFile: first model: @"small" language: nil] == nil
       && ![store isWantedAgain: first], "and the old ones are gone");
  [queue recognizeFileAgain: first length: 10.0 vocabulary: nil
                   forOwner: film];
  asked(10);
  [[service last] endWithError: [NSError errorWithDomain: @"Test" code: 1
                                                userInfo: @{}]];
  PASS([queue stateOfFile: first] == VESpeechStateFailed
       && [text(first) isEqualToString: @"Other words."],
       "a failure loses nothing");
  [queue recognizeFile: first length: 10.0 vocabulary: nil forOwner: film];
  PASS(asked(11), "and it can be tried again");
  [queue cancelFile: first];

  /* --- nothing to recognize with --- */
  service.installed = nil;
  [queue recognizeFile: second length: 10.0 vocabulary: nil forOwner: film];
  run(0.8);
  PASS([queue stateOfFile: second] == VESpeechStateNoModel
       && [service.recognizers count] == 11 && [service.downloads count] == 0,
       "without a model it waits, and nothing is downloaded unasked");
  PASS_EQUAL([queue modelIDToFetch], @"small", "it knows which would suit");
  service.available = NO;
  PASS([queue stateOfFile: second] == VESpeechStateNoService,
       "and without a recognizer as well");
  service.available = YES;
  service.installed = @"small";
  [queue lookAgain];
  PASS(asked(12), "it begins when the model is there");
  [queue removeOwner: film];

  /* --- a file that was written anew is another one --- */
  [files removeItemAtPath: first error: NULL];
  first = sound(folder, @"first.wav");
  PASS_EQUAL(text(first), nil, "a new file of the same name is not known");

  /* --- the real one, whose models are most likely not there --- */
  VESpeechEngine *engine = [[VESpeechEngine new] autorelease];
  PASS([[engine models] count] > 0 && [engine recommendedModelID] != nil
       && [[engine languages] count] > 0,
       "the recognizer of VideoEdit names its models");

  [[NSNotificationCenter defaultCenter] removeObserver: observer];
  [queue release];
  [service release];
  [[VEPreferences sharedPreferences] resetToDefaults];
  [files removeItemAtPath: folder error: NULL];
  [arp release];
  return 0;
}

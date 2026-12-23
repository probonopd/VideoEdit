/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Really recognizes something, when there is a model: one that applications
 * use, or one in the folder that SPEECH_MODELS names.
 */

#import "Testing.h"
#import "SpeechTestSupport.h"

#include <stdlib.h>

static SRModel *theModel = nil;

static Listener *Recognize(NSString *path, void (^setUp)(SRRecognizer *))
{
  Listener *listener = [[Listener new] autorelease];
  SRRecognizer *recognizer =
    [[[SRRecognizer alloc] initWithModel: theModel] autorelease];
  recognizer.delegate = listener;
  recognizer.inBackground = NO;
  if (setUp != nil)
    setUp(recognizer);
  NSError *error = nil;
  if (![recognizer startWithFile: path error: &error])
    [NSException raise: NSGenericException format: @"%@", error];
  for (int i = 0; i < 5 && listener->ends == 0; i++)
    WaitUntil(^{ return (BOOL)(listener->ends > 0); });
  if (listener->error != nil)
    NSLog(@"%@ %@", listener->error, [listener->error userInfo]);
  return listener;
}

static SRWord *Word(Listener *listener, NSString *beginning)
{
  for (SRSegment *segment in listener->segments)
    for (SRWord *word in segment.words)
      if ([[word.text lowercaseString] hasPrefix: beginning])
        return word;
  return nil;
}

static BOOL Begins(Listener *listener, NSString *beginning, double time)
{
  SRWord *word = Word(listener, beginning);
  if (word == nil || fabs(word.start - time) > 0.35)
    NSLog(@"%@ is at %@, not %.2f", beginning, word, time);
  return word != nil && fabs(word.start - time) <= 0.35;
}

static BOOL InOrder(Listener *listener)
{
  double before = 0.0;
  for (SRSegment *segment in listener->segments)
    for (SRWord *word in segment.words)
      {
        if (word.start < before - 0.001 || word.end <= word.start
            || word.start < segment.start - 0.001
            || word.end > segment.end + 0.001 || word.confidence <= 0.0
            || word.confidence > 1.0)
          {
            NSLog(@"%@ after %.3f", word, before);
            return NO;
          }
        before = word.end;
      }
  return YES;
}

/* When the English words begin is from an alignment made by others (Montreal
 * Forced Aligner). For the German ones two models agreed on it. */
static void CheckEnglish(Listener *listener, double offset)
{
  NSString *text = [[listener text] lowercaseString];
  PASS([text rangeOfString: @"pointed up to the sky and questioned me with"
         @" her glance"].location != NSNotFound, "the English sentence")
  PASS(Begins(listener, @"pointed", offset + 0.77)
       && Begins(listener, @"questioned", offset + 2.26)
       && Begins(listener, @"glance", offset + 3.09), "when its words begin")
}

static void CheckGerman(Listener *listener, double offset)
{
  NSString *text = [listener text];
  PASS([text rangeOfString: @"Er sagte, dass er eine"].location != NSNotFound
       && [text rangeOfString: @"gebaut"].location != NSNotFound,
       "the German sentence")
  PASS(Begins(listener, @"sagte", offset + 1.10)
       && Begins(listener, @"gebaut", offset + 2.83),
       "when its words begin")
}

int main(void)
{
  @autoreleasepool
    {
      [SRRecognizer setEngineFolder: EngineFolder()];
      const char *folder = getenv("SPEECH_MODELS");
      if (folder != NULL)
        [SRModel setOwnFolder: @(folder)];
      for (NSString *name in @[ @"base-q8_0", @"base-q5_1", @"base",
                                @"small-q8_0", @"small-q5_1", @"small" ])
        if (theModel == nil && [SRModel modelWithIdentifier: name].isInstalled)
          theModel = [[SRModel modelWithIdentifier: name] retain];
      if (theModel == nil)
        {
          printf("NOTE: no speech model is installed, so nothing was really "
                 "recognized. Name a folder with ggml-base-q8_0.bin in "
                 "SPEECH_MODELS.\n");
          PASS(YES, "without a model there is nothing to recognize")
          return 0;
        }
      printf("with the model %s\n", [theModel.identifier UTF8String]);

      /* English from 2.0, German from 8.0 s, with silence around them. */
      NSString *both = TestPath(@"both.mkv");
      OutputOf(@[ @"ffmpeg", @"-v", @"error", @"-i", @"english.ogg", @"-i",
        @"german.ogg", @"-filter_complex",
        (@"[0]adelay=2000:all=1,apad=whole_dur=10[a];"
         @"[1]adelay=1000:all=1,apad=pad_dur=2[b];[a][b]concat=v=0:a=1"),
        @"-c:a", @"flac", both ]);

      START_SET("words and their times")
        Listener *listener = Recognize(@"english.ogg", nil);
        NSLog(@"%@", listener->segments);
        PASS(listener->error == nil, "it goes well")
        PASS_EQUAL_TO(listener->language, @"en", "English is found out");
        PASS(InOrder(listener), "the words follow each other")
        CheckEnglish(listener, 0.0);

        listener = Recognize(@"german.ogg", nil);
        NSLog(@"%@", listener->segments);
        PASS_EQUAL_TO(listener->language, @"de", "so is German");
        PASS(InOrder(listener), "the words follow each other")
        CheckGerman(listener, 0.0);
      END_SET("words and their times")

      START_SET("ranges")
        Listener *listener = Recognize(both, ^(SRRecognizer *recognizer) {
          recognizer.language = @"de";
          recognizer.ranges = @[ @[ @10.0, @60.0 ] ];
        });
        PASS(InOrder(listener), "the words follow each other")
        CheckGerman(listener, 11.0);
        PASS(listener->language == nil, "a language that was given is not told")
        listener = Recognize(both, ^(SRRecognizer *recognizer) {
          recognizer.ranges = @[ @[ @0.0, @10.0 ] ];
        });
        CheckEnglish(listener, 2.0);
        PASS([[listener->progress lastObject] doubleValue] == 10.0
             && listener->total == 10.0, "progress is that of the range")
      END_SET("ranges")

      START_SET("nobody speaks")
        NSDictionary *sounds = @{
          @"silence": @"anullsrc=r=48000:cl=stereo",
          @"room": @"anoisesrc=c=pink:a=0.02:seed=1",
          @"wind": @"anoisesrc=c=brown:a=0.8:seed=2",
          @"rain": @"anoisesrc=c=white:a=0.3:seed=3",
          @"music": @"aevalsrc='0.2*(sin(2*PI*220*t)+sin(2*PI*277.2*t)"
            @"+sin(2*PI*329.6*t))*exp(-3*mod(t,0.5))"
            @"+0.1*sin(2*PI*(440+110*floor(mod(t,4)))*t)'" };
        for (NSString *name in sounds)
          {
            NSString *path = TestPath([name stringByAppendingString: @".wav"]);
            OutputOf(@[ @"ffmpeg", @"-v", @"error", @"-f", @"lavfi", @"-i",
                        sounds[name], @"-t", @"45", path ]);
            Listener *listener = Recognize(path, nil);
            PASS(listener->error == nil && [listener->segments count] == 0,
                 "%s: nothing is made up", [name UTF8String]);
          }
      END_SET("nobody speaks")

      [theModel release];
      RemoveTestFolder();
    }
  return 0;
}

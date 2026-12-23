/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What is made of a transcript: subtitles that can be read, places for
 * chapters, and the times at which the film is cut. Foundation only. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VESpeech.h"
#import "VESpeechCuts.h"
#import "VESpeechSubtitles.h"
#import "VESubtitle.h"
#import "VETestSpeech.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VETranscript.h"

/* A film that says these lines, @[ time, text ] each. */
static VETranscript *film(NSArray<NSArray *> *lines, double length)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.mediaType = VEMediaTypeVideo;
  asset.hasAudio = YES;
  asset.durationSeconds = length;
  VEProject *project = [[VEProject new] autorelease];
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceOut = length;
  [[project.timeline trackForKind: VETrackKindMain] addClip: clip];
  NSMutableArray *words = [NSMutableArray array];
  for (NSArray *line in lines)
    [words addObjectsFromArray:
      [VETestSpeechService wordsOf: line[1] at: [line[0] doubleValue]]];
  VESpeech *speech = [[[VESpeech alloc] initWithWords: words language: @"en"
    covered: @[ @[ @0.0, @(length) ] ] complete: YES] autorelease];
  return [[[VETranscript alloc] initWithProject: project
    speech: @{ asset.uniqueID: speech }] autorelease];
}

static NSString *texts(NSArray<VESubtitle *> *subtitles)
{
  return [[[subtitles valueForKey: @"text"]
    componentsJoinedByString: @" | "]
      stringByReplacingOccurrencesOfString: @"\n" withString: @"/"];
}

static void testSubtitles(void)
{
  PASS_EQUAL([VESpeechSubtitles linesOfText: @"Short."], @"Short.",
             "a short text is one line");
  PASS_EQUAL([VESpeechSubtitles linesOfText:
      @"When the window is open, choose the folder with your films"],
    @"When the window is open,\nchoose the folder with your films",
    "a long one has two, rather after a comma");

  VETranscript *talk = film(@[
    @[ @1.0, @"Welcome. This is the file manager." ],
    @[ @6.0, (@"It shows all of your files and folders, and it lets you move "
             @"them around, copy them, give them other names and throw them "
             @"away when you do not need them any more.") ],
    @[ @30.0, @"Yes." ] ], 40.0);
  NSArray<VESubtitle *> *subtitles =
    [VESpeechSubtitles subtitlesOfTranscript: talk filmLength: 40.0];
  BOOL fits = YES, reads = YES, apart = YES;
  VESubtitle *last = nil;
  for (VESubtitle *subtitle in subtitles)
    {
      NSArray *lines = [subtitle.text componentsSeparatedByString: @"\n"];
      if ([lines count] > 2)
        fits = NO;
      for (NSString *line in lines)
        if ([line length] > 42)
          fits = NO;
      double seconds = subtitle.endTime - subtitle.startTime;
      if (seconds > 7.0 + 1e-6 || [subtitle.text length] / seconds > 20.0)
        reads = NO;
      if (last != nil && subtitle.startTime < last.endTime + 0.07)
        apart = NO;
      last = subtitle;
    }
  PASS(fits, "two lines of 42 characters are enough (%s)",
       [texts(subtitles) UTF8String]);
  PASS(reads, "everybody can read as fast as that");
  PASS(apart, "and there is never more than one");
  PASS([subtitles[0].text hasPrefix: @"Welcome."]
       && fabs(subtitles[0].startTime - 1.0) < 1e-6,
       "they come with the first word");
  BOOL ends = YES;
  for (NSUInteger i = 0; i + 1 < [subtitles count]; i++)
    {
      unichar mark = [subtitles[i].text characterAtIndex:
                       [subtitles[i].text length] - 1];
      if (mark != '.' && mark != ',')
        ends = NO;
    }
  PASS(ends, "and end where the sentence allows it");
  PASS([last.text isEqualToString: @"Yes."]
       && fabs(last.endTime - last.startTime - 1.0) < 1e-6,
       "a single word stays for a second");

  NSString *words = @"word word word word word word word word word word word "
    @"word word word word word word word word word word word word word word "
    @"word word word word word word word word word word word word word word";
  subtitles = [VESpeechSubtitles subtitlesOfTranscript:
    film(@[ @[ @0.0, words ] ], 20.0) filmLength: 20.0];
  PASS([subtitles count] >= 3 && [[[texts(subtitles)
         stringByReplacingOccurrencesOfString: @" | " withString: @" "]
         stringByReplacingOccurrencesOfString: @"/" withString: @" "]
           isEqualToString: words],
       "speech without any mark is divided as well, and nothing is lost");
  PASS([[VESpeechSubtitles subtitlesOfTranscript: film(@[], 5.0)
                                      filmLength: 5.0] count] == 0,
       "no speech, no subtitles");
  subtitles = [VESpeechSubtitles subtitlesOfTranscript:
    film(@[ @[ @4.5, @"The end." ] ], 5.4) filmLength: 5.4];
  PASS([subtitles[0] endTime] <= 5.4 + 1e-6, "none outlasts the film");
}

static void testChapters(void)
{
  VETranscript *talk = film(@[
    @[ @0.5, @"Hello and welcome to this little film. It is short." ],
    @[ @10.0, @"Not yet." ],
    @[ @40.0, @"The file manager, which" ],
    @[ @46.0, @"shows files." ],
    @[ @80.0, @"Settings are in this window over here on the left." ] ],
    90.0);
  NSArray<VEChapterPlace *> *places =
    [VEChapterPlace placesInTranscript: talk afterPausesOf: 3.0];
  PASS_EQUAL([[places valueForKey: @"label"]
               componentsJoinedByString: @" | "],
    @"Hello and welcome to this little | The file manager, which | "
    @"Settings are in this window over",
    "chapters begin after long pauses between sentences");
  PASS([places[0] time] == 0.0 && fabs([places[1] time] - 39.7) < 1e-6,
       "the first at the beginning, the others just before the words");
  PASS([[VEChapterPlace placesInTranscript: talk afterPausesOf: 34.0] count]
         == 1, "the user says how long a pause has to be");
}

static NSString *said(NSArray<NSArray<NSNumber *> *> *ranges)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    [parts addObject: [NSString stringWithFormat: @"%.2f-%.2f",
      [range[0] doubleValue], [range[1] doubleValue]]];
  return [parts componentsJoinedByString: @" "];
}

static NSRange items(NSUInteger from, NSUInteger count)
{
  return NSMakeRange(from, count);
}

static void testCuts(void)
{
  /* 0 one 1.0-1.35, 1 two 1.4-1.75, 2 three 1.8-2.15, 3 four 2.2-2.55,
   * 4 pause, 5 five 6.55-6.9, 6 six 6.95-7.3; the film ends at 7.35. */
  VETranscript *talk = film(@[ @[ @1.0, @"one two three four" ],
                               @[ @6.55, @"five six" ] ], 7.35);
  /* Begins with a pause of a second, which is shown. */
  PASS([talk.items count] == 8 && talk.items[0].isPause, "as it was meant");
  VESpeechCuts *cuts = [[[VESpeechCuts alloc] initWithTranscript: talk
    framesPerSecond: 100.0 filmLength: 7.35 level: nil] autorelease];
  PASS([[cuts rangesOfItems: items(2, 0)] count] == 0,
       "nothing selected, nothing cut");
  NSString *plain = said([cuts rangesOfItems: items(2, 1)]);
  PASS([plain isEqualToString: @"1.38-1.77"]
       || [plain isEqualToString: @"1.37-1.78"]
       || [plain isEqualToString: @"1.38-1.78"]
       || [plain isEqualToString: @"1.37-1.77"],
       "a word goes from the middle of one gap to the middle of the other "
       "(%s)", [plain UTF8String]);
  PASS([said([cuts rangesOfItems: items(4, 1)]) hasSuffix: @"-2.61"],
       "the pause beside a word stays");
  PASS_EQUAL(said([cuts rangesOfItems: items(5, 1)]), @"2.61-6.49",
             "a selected pause goes, but for a breath");
  PASS_EQUAL(said([cuts rangesOfItems: items(5, 3)]), @"2.61-7.35",
             "at the end all of the rest goes");

  /* The recognizer said "two" a little too early: it is loud until 1.88 and
   * quiet at 1.92. */
  cuts = [[[VESpeechCuts alloc] initWithTranscript: talk
    framesPerSecond: 25.0 filmLength: 7.35 level: ^double(double time) {
      return fabs(time - 1.92) < 0.021 ? -60.0 : -20.0;
    }] autorelease];
  NSArray *ranges = [cuts rangesOfItems: items(2, 1)];
  PASS(fabs([ranges[0][1] doubleValue] - 1.92) < 1e-6,
       "a cut goes to the quietest place near by (%s)",
       [said(ranges) UTF8String]);
  cuts = [[[VESpeechCuts alloc] initWithTranscript: talk
    framesPerSecond: 25.0 filmLength: 7.35 level: ^double(double time) {
      return time > 1.98 ? -90.0 : -20.0;
    }] autorelease];
  ranges = [cuts rangesOfItems: items(2, 1)];
  PASS([ranges[0][1] doubleValue] <= 1.975 + 1e-6,
       "but never into a word that stays (%s)", [said(ranges) UTF8String]);
  BOOL whole = YES;
  for (NSArray *range in ranges)
    for (NSNumber *time in range)
      if (fabs([time doubleValue] * 25.0 - round([time doubleValue] * 25.0))
            > 1e-6)
        whole = NO;
  PASS(whole, "and always between two pictures");

  /* --- several at once --- */
  cuts = [[[VESpeechCuts alloc] initWithTranscript: talk
    framesPerSecond: 100.0 filmLength: 7.35 level: nil] autorelease];
  ranges = [cuts rangesOfItemGroups: @[
    [NSValue valueWithRange: items(6, 1)],
    [NSValue valueWithRange: items(1, 1)],
    [NSValue valueWithRange: items(2, 1)] ]];
  PASS([ranges count] == 2 && [ranges[0][0] doubleValue]
         < [ranges[1][0] doubleValue],
       "neighbours are one cut, and they are in order (%s)",
       [said(ranges) UTF8String]);

  /* --- pauses --- */
  NSArray<NSNumber *> *pauses = [cuts pausesLongerThan: 0.4];
  PASS_EQUAL(pauses, (@[ @0, @5 ]), "the pauses that can be shorter");
  ranges = [cuts rangesOfPauses: @[ @5 ] leaving: 0.4];
  PASS_EQUAL(said(ranges), @"2.75-6.35", "the middle of a pause goes");
  PASS(fabs([VESpeechCuts lengthOfRanges: ranges] - 3.6) < 1e-6,
       "and it is known how much shorter the film gets");

  /* "five" really begins 0.35 s before the time that the recognizer gave,
   * and "four" ends 0.2 s after it. */
  cuts = [[[VESpeechCuts alloc] initWithTranscript: talk
    framesPerSecond: 100.0 filmLength: 7.35 level: ^double(double time) {
      return time < 2.745 || time > 6.195 ? -25.0
        : time > 4.0 && time < 4.1 ? -30.0 : -58.0;
    }] autorelease];
  ranges = [cuts rangesOfPauses: @[ @5 ] leaving: 0.4];
  PASS(fabs([ranges[0][0] doubleValue] - 2.95) < 0.03
         && fabs([ranges[0][1] doubleValue] - 5.99) < 0.03,
       "the sound decides where a word beside a pause begins and ends (%s)",
       [said(ranges) UTF8String]);
  ranges = [cuts rangesOfItems: items(5, 1)];
  PASS([ranges[0][0] doubleValue] > 2.74 && [ranges[0][1] doubleValue] < 6.2,
       "also when all of the pause goes (%s)", [said(ranges) UTF8String]);

  /* A rustle at 3.0 in a very quiet room is no speech. */
  cuts = [[[VESpeechCuts alloc] initWithTranscript: talk
    framesPerSecond: 100.0 filmLength: 7.35 level: ^double(double time) {
      return time < 2.545 || time > 6.555 ? -22.0
        : time > 2.9 && time < 3.0 ? -57.0 : -70.0;
    }] autorelease];
  PASS_EQUAL(said([cuts rangesOfPauses: @[ @5 ] leaving: 0.4]), @"2.75-6.35",
             "a faint rustle does not keep a pause long");
  PASS([[cuts pausesLongerThan: 5.0] count] == 0,
       "short pauses are left alone");
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  testSubtitles();
  testChapters();
  testCuts();
  [arp release];
  return 0;
}

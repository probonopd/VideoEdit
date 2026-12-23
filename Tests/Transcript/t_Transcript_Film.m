/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The transcript is what is heard in the film: it follows every edit of the
 * clips, so its times have to be right for trims, speed, reverse, several
 * tracks and what is muted. Text edits are cut by these times. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VESpeech.h"
#import "VETranscript.h"

#define NEAR(a, b) (fabs((a) - (b)) < 1e-6)

/* Words of half a second, one each second: w0 at 0.0, w1 at 1.0, ... */
static VESpeech *counting(int count)
{
  NSMutableArray *words = [NSMutableArray array];
  for (int i = 0; i < count; i++)
    [words addObject: [VESpokenWord
      wordWithText: [NSString stringWithFormat: @"w%d", i]
             start: i end: i + 0.5 confidence: 0.9]];
  return [[[VESpeech alloc] initWithWords: words language: @"en" covered: @[]
                                 complete: YES] autorelease];
}

/* "/" is a second of silence, "//" are two; a word takes 0.4 s. */
static VESpeech *saying(NSString *text)
{
  NSMutableArray *words = [NSMutableArray array];
  double now = 0.0;
  for (NSString *part in [text componentsSeparatedByString: @" "])
    {
      if ([part hasPrefix: @"/"])
        {
          now += [part length];
          continue;
        }
      [words addObject: [VESpokenWord wordWithText: part start: now
                                               end: now + 0.35
                                        confidence: 0.9]];
      now += 0.4;
    }
  return [[[VESpeech alloc] initWithWords: words language: @"en" covered: @[]
                                 complete: YES] autorelease];
}

static VEMediaAsset *sound(VEProject *project, NSString *name, double seconds)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.uniqueID = name;
  asset.name = name;
  asset.mediaType = VEMediaTypeAudio;
  asset.durationSeconds = seconds;
  asset.hasAudio = YES;
  [project addAsset: asset];
  return asset;
}

static VEClip *clipOf(NSString *asset, double from, double to)
{
  VEClip *clip = [[VEClip clipWithAssetID: asset] autorelease];
  clip.sourceIn = from;
  clip.sourceOut = to;
  return clip;
}

static VETranscript *transcript(VEProject *project, NSDictionary *speech)
{
  return [[[VETranscript alloc] initWithProject: project speech: speech]
           autorelease];
}

static NSString *text(VETranscript *made)
{
  return [[[made words] valueForKey: @"text"] componentsJoinedByString: @" "];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  VEProject *project = [[VEProject new] autorelease];
  sound(project, @"voice", 10.0);
  sound(project, @"other", 10.0);
  VETrack *music = [project.timeline trackForKind: VETrackKindMusic];
  VETrack *second = [project.timeline addTrackOfKind: VETrackKindMusic
                                           mediaType: VETrackMediaTypeAudio];
  NSDictionary *known = @{ @"voice": counting(10), @"other": counting(10) };

  VETranscript *made = transcript(project, known);
  PASS([made.items count] == 0 && made.language == nil,
       "an empty film says nothing");
  PASS([made indexOfItemAtTime: 3.0] == NSNotFound, "at no time");

  /* --- a trimmed clip --- */
  VEClip *clip = clipOf(@"voice", 2.0, 5.0);
  clip.timelineStart = 10.0;
  [music addClip: clip];
  made = transcript(project, known);
  PASS_EQUAL(text(made), @"w2 w3 w4", "only what the clip shows");
  VETranscriptItem *first = [made words][0];
  PASS(NEAR(first.start, 10.0) && NEAR(first.end, 10.5)
       && NEAR(first.sourceStart, 2.0), "where it is in the film");
  PASS([made.items[0] isPause] && NEAR([made.items[0] duration], 10.0),
       "before it is a pause");
  PASS_EQUAL(made.language, @"en", "the language is known");
  PASS([made indexOfItemAtTime: 0.0] == 0 && [made indexOfItemAtTime: 10.2] == 1
       && [made indexOfItemAtTime: 10.7] == 1
       && [made indexOfItemAtTime: 11.0] == 2, "words are found by time");

  /* --- a cut through a word: it belongs to the larger part --- */
  clip.sourceIn = 2.2;
  made = transcript(project, known);
  PASS_EQUAL(text(made), @"w2 w3 w4", "more than half of it is there");
  PASS(NEAR([[made words][0] start], 10.0) && NEAR([[made words][0] end], 10.3),
       "and it does not begin before its clip");
  clip.sourceIn = 2.3;
  PASS_EQUAL(text(transcript(project, known)), @"w3 w4",
             "less than half of it is not a word any more");

  /* --- speed --- */
  clip.sourceIn = 2.0;
  clip.speed = 2.0;
  made = transcript(project, known);
  PASS(NEAR([[made words][1] start], 10.5) && NEAR([[made words][1] end], 10.75),
       "twice as fast is twice as short");

  /* --- backwards --- */
  clip.speed = 1.0;
  clip.reversed = YES;
  made = transcript(project, known);
  PASS_EQUAL(text(made), @"w4 w3 w2", "backwards the last word comes first");
  PASS(NEAR([[made words][0] start], 10.5) && NEAR([[made words][0] end], 11.0),
       "at the place where it is heard");
  clip.reversed = NO;

  /* --- what is not heard --- */
  clip.muted = YES;
  PASS([[transcript(project, known) items] count] == 0, "a muted clip is silent");
  clip.muted = NO;
  music.muted = YES;
  PASS([[transcript(project, known) items] count] == 0,
       "a clip on a muted track too");
  music.muted = NO;
  second.soloed = YES;
  PASS([[transcript(project, known) items] count] == 0,
       "and one beside a track that plays solo");
  second.soloed = NO;
  clip.frozen = YES;
  PASS([[transcript(project, known) items] count] == 0, "a held picture says nothing");
  clip.frozen = NO;
  PASS([[transcript(project, @{}) items] count] == 0,
       "nor does media that was not recognized");

  /* --- several clips and tracks --- */
  VEClip *later = clipOf(@"other", 7.0, 9.0);
  later.timelineStart = 11.6;
  [second addClip: later];
  made = transcript(project, known);
  PASS_EQUAL(text(made), @"w2 w3 w7 w4 w8", "two voices are read in turn");
  /* The same words from another microphone at the same time. */
  later.sourceIn = 2.0;
  later.sourceOut = 5.0;
  later.timelineStart = 10.1;
  PASS_EQUAL(text(transcript(project, known)), @"w2 w3 w4",
             "what two microphones have heard is said once");
  /* Said twice, one after the other. */
  later.timelineStart = 13.0;
  PASS_EQUAL(text(transcript(project, known)), @"w2 w3 w4 w2 w3 w4",
             "but what is said twice is read twice");
  [second removeClip: later];

  /* --- corrections belong to the media, wherever its clips are --- */
  VETranscriptItem *w3 = [transcript(project, known) words][1];
  project.spokenCorrections = [project correctionsWithText: @"Gershwin."
                                                   forItem: w3];
  made = transcript(project, known);
  PASS_EQUAL(text(made), @"w2 Gershwin. w4", "a correction is shown");
  PASS([[made words][1] isCorrected] && [[made words][1] confidence] == 1.0
       && [[made words][1] endsSentence], "as certain, with its punctuation");
  clip.sourceIn = 1.0;
  PASS_EQUAL(text(transcript(project, known)), @"w1 w2 Gershwin. w4",
             "also after a trim");
  project.spokenCorrections = [project correctionsWithText: @"" forItem: w3];
  made = transcript(project, known);
  VETranscriptItem *removed = nil;
  for (VETranscriptItem *item in made.items)
    if (item.isRemoved)
      removed = item;
  PASS([removed.text isEqualToString: @"w3"]
       && [[made rangesOfText: @"w3"] count] == 0
       && [[made textOfItems: NSMakeRange(0, [made.items count])]
            isEqualToString: @"w1 w2 w4"],
       "a word that was taken out is there to be seen, and only that");
  PASS_EQUAL(text(transcript(project, known)), @"w1 w2 w4",
             "an empty one takes the word away");
  project.spokenCorrections = [project correctionsWithText: nil forItem: w3];
  PASS([project.spokenCorrections count] == 0
       && [text(transcript(project, known)) isEqualToString: @"w1 w2 w3 w4"],
       "and it can be taken back");

  /* --- pauses, sentences and paragraphs --- */
  known = @{ @"voice": saying(@"Hello there. This is // a film. / Bye") };
  clip.timelineStart = 0.0;
  clip.sourceIn = 0.0;
  clip.sourceOut = 10.0;
  made = transcript(project, known);
  PASS([made.items count] == 10, "seven words and three pauses (%lu)",
       (unsigned long)[made.items count]);
  PASS([made.items[4] isPause] && NEAR([made.items[4] duration], 2.05),
       "a pause is as long as nothing is said");
  PASS([made paragraphBeginsAtIndex: 5] && ![made paragraphBeginsAtIndex: 6],
       "after it a paragraph begins");
  NSArray *sentences = [made sentences];
  PASS([sentences count] == 4
       && NSEqualRanges([sentences[0] rangeValue], NSMakeRange(0, 2))
       && NSEqualRanges([sentences[1] rangeValue], NSMakeRange(2, 2)),
       "sentences end with a mark or a pause (%lu)",
       (unsigned long)[sentences count]);
  PASS(NSEqualRanges([made sentenceAtIndex: 6], NSMakeRange(5, 2)),
       "the sentence of a word is found");
  PASS_EQUAL([made textOfItems: NSMakeRange(0, 7)],
             @"Hello there. This is\na film.", "it can be read as a text");

  /* Another clip that is heard, of which nothing is known. */
  VEClip *other = [[VEClip clipWithAssetID: @"second"] autorelease];
  sound(project, @"second", 1.5);
  other.sourceIn = 0.0;
  other.sourceOut = 1.5;
  other.timelineStart = 2.0;
  VETrack *more = [project.timeline trackForKind: VETrackKindMusic];
  [more addClip: other];
  VETranscript *partly = transcript(project, known);
  NSUInteger unknown = 0;
  for (VETranscriptItem *item in partly.items)
    if (item.isUnknown)
      {
        unknown++;
        PASS(item.start < 3.5 && item.end > 2.0, "where the other one is");
      }
  PASS(unknown > 0, "where a clip is heard that nobody recognized is no pause");
  PASS([transcript(project, @{}).items count] == 0,
       "without any speech there is no transcript");
  [more removeClip: other];

  /* --- corrections after it was recognized again --- */
  VESpeech *anew = [[[VESpeech alloc] initWithWords: @[
    [VESpokenWord wordWithText: @"one" start: 1.1 end: 1.4 confidence: 1.0],
    [VESpokenWord wordWithText: @"two" start: 2.0 end: 2.3 confidence: 1.0],
    [VESpokenWord wordWithText: @"six" start: 6.0 end: 6.3 confidence: 1.0] ]
         language: @"en" covered: @[] complete: YES] autorelease];
  NSDictionary *placed = [VETranscript corrections:
    @{ @"1000": @"won", @"2600": @"", @"9000": @"nine", @"6000": @"sicks" }
                                          inSpeech: anew];
  NSDictionary *expected = @{ @"1100": @[ @"1000", @"won" ],
                              @"6000": @[ @"6000", @"sicks" ] };
  PASS_EQUAL(placed, expected, "corrections go to the word nearest in time");

  /* What was not recognized yet is no pause. */
  VESpeech *half = [[[VESpeech new] autorelease] speechByAddingWords:
    [[saying(@"Hello there.") words] subarrayWithRange: NSMakeRange(0, 2)]
                                      language: @"en" from: 0.0 to: 4.0];
  made = transcript(project, @{ @"voice": half });
  PASS([[made.items lastObject] isPause] && [[made.items lastObject] isUnknown],
       "where the recognition has not been yet, something may be said");
  made = transcript(project, @{ @"voice": [[VESpeech new] autorelease] });
  PASS([made.items count] == 1 && [made.items[0] isUnknown],
       "also before the first word is there");

  /* --- searching --- */
  known = @{ @"voice":
    saying(@"Click on Save. Then / click on the Savings menu.") };
  made = transcript(project, known);
  NSArray *found = [made rangesOfText: @"save"];
  PASS([found count] == 1 && NSEqualRanges([found[0] rangeValue],
                                          NSMakeRange(2, 1)),
       "a word is found without its capital and mark");
  PASS([[made rangesOfText: @"sav"] count] == 2, "and by its beginning");
  found = [made rangesOfText: @"then click o"];
  PASS([found count] == 1 && NSEqualRanges([found[0] rangeValue],
                                          NSMakeRange(3, 4)),
       "several words are found across a pause");
  PASS([[made rangesOfText: @"on save"] count] == 1
       && [[made rangesOfText: @"  "] count] == 0
       && [[made rangesOfText: @"nothing"] count] == 0,
       "but only what is there");

  /* --- said again --- */
  known = @{ @"voice": saying(@"Now we open the menu. / "
    @"Now we open the main menu. This is quite another sentence here. "
    @"And here we / And here we save the film.") };
  clip.sourceOut = 60.0;
  made = transcript(project, known);
  NSArray *retakes = [made retakes];
  PASS([retakes count] == 2, "two of them are said again (%lu)",
       (unsigned long)[retakes count]);
  if ([retakes count] == 2)
    {
      PASS_EQUAL([made textOfItems: [retakes[0][1] rangeValue]],
                 @"Now we open the main menu.", "with other words in between");
      PASS_EQUAL([made textOfItems: [retakes[1][0] rangeValue]],
                 @"And here we", "or broken off");
    }
  known = @{ @"voice": saying(@"Click on the first button here. "
    @"Click on the second field now. Yes. Yes. That was all of it.") };
  PASS([[transcript(project, known) retakes] count] == 0,
       "sentences that are alike are not the same");

  /* --- an hour of speech --- */
  NSMutableArray *many = [NSMutableArray array];
  for (int i = 0; i < 10000; i++)
    [many addObject: i % 14 == 13 ? @"end." : [NSString stringWithFormat:
                                                 @"word%d", i * 7 % 997]];
  known = @{ @"voice": saying([many componentsJoinedByString: @" "]) };
  clip.sourceOut = 3600.0;
  clock_t began = clock();
  made = transcript(project, known);
  double seconds = (double)(clock() - began) / CLOCKS_PER_SEC;
  PASS([[made words] count] == 9000 && seconds < 0.3,
       "an hour of speech is there at once (%lu words, %.0f ms)",
       (unsigned long)[[made words] count], seconds * 1000.0);
  began = clock();
  [made retakes];
  [made rangesOfText: @"word7"];
  seconds = (double)(clock() - began) / CLOCKS_PER_SEC;
  PASS(seconds < 1.0, "and looked through (%.0f ms)", seconds * 1000.0);

  [arp release];
  return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReader+Transcript.h"

#import "MainWindowController.h"
#import "VEFilmSpeech.h"
#import "VEProject+Speech.h"
#import "VESpeechCuts.h"
#import "VETranscript.h"
#import "VETranscriptController+Edits.h"

static const NSUInteger kSentences = 200;
static const NSUInteger kMostSentences = 1000;
/* The recognizer was not sure of a word below this. */
static const double kUnsure = 0.5;

@implementation VEAgentReader (Transcript)

+ (NSArray<NSDictionary *> *)transcriptMethods
{
  return @[
    @{ @"name": @"getTranscript", @"tool": @"get_transcript",
       @"description":
         @"What is said in the film, sentence by sentence in the order of the "
         @"film, as it was recognized on this computer. \"cutFrom\" and "
         @"\"cutTo\" are the quiet places around a sentence or word. To take "
         @"it out of the film give them as a range to the operation "
         @"\"cutPauses\" with 0 for \"after\" and \"before\", and join ranges "
         @"that touch. \"pauseAfter\" says how long nobody speaks then. Sentences with the same \"retake\" "
         @"say about the same, probably because the first went wrong: ask "
         @"the user which one stays. The times of words are not exact, and "
         @"sounds like \"um\" are mostly missing. After every change of the "
         @"film read it again. Only the user can have speech recognized.",
       @"inputSchema": VEAgentParameters (@{
         @"from": VEAgentTimeSchema (@"Where in the film to begin."),
         @"to": VEAgentTimeSchema (@"Where in the film to end."),
         @"words": VEAgentWordSchema (@[ @"no", @"yes" ],
           @"\"yes\" lists every word with its times; without it only the "
           @"sentences."),
         @"limit": VEAgentNumberSchema (@"integer", 1, kMostSentences,
           @"The most sentences to list; 200 without it. \"leftOut\" says "
           @"from where to go on.") }, nil) } ];
}

+ (NSMutableDictionary *)entryForItems:(NSRange)range
                                  text:(NSString *)text
                                    of:(VETranscript *)transcript
                                  cuts:(VESpeechCuts *)cuts
{
  NSMutableDictionary *entry =
    [NSMutableDictionary dictionaryWithDictionary:
      @{ @"start": VEAgentTime (transcript.items[range.location].start),
         @"end": VEAgentTime (transcript.items[NSMaxRange(range) - 1].end),
         @"filmText": text }];
  NSArray<NSNumber *> *cut = [[cuts rangesOfItems: range] firstObject];
  if (cut != nil)
    {
      entry[@"cutFrom"] = VEAgentTime ([cut[0] doubleValue]);
      entry[@"cutTo"] = VEAgentTime ([cut[1] doubleValue]);
    }
  return entry;
}

+ (NSString *)stateOfDocument:(VideoDocument *)document
{
  VEFilmSpeech *speech = document.speech;
  if ([[document.project clipsHeard] count] == 0)
    return @"There is no sound in the film.";
  if ([[speech assetsAtWork] count] > 0)
    return @"The speech is still being recognized; more words will come.";
  if ([[speech assetsToRecognize] count] > 0)
    return @"Not all of the film was recognized. The user can do it with "
      @"\"Recognize Speech\" in the Speech menu.";
  return @"All of the film was recognized.";
}

+ (id)getTranscript:(NSDictionary *)params document:(VideoDocument *)document
              error:(NSError **)error
{
  double from = 0.0, to = 0.0;
  BOOL part = params[@"from"] != nil || params[@"to"] != nil;
  if (part && ![self range: &from to: &to ofParams: params document: document
                     error: error])
    return nil;
  VETranscriptController *controller =
    document.mainWindowController.transcriptController;
  VETranscript *transcript = [controller transcript];
  VESpeechCuts *cuts = [controller cuts];
  NSArray<VETranscriptItem *> *items = transcript.items;
  BOOL words = [params[@"words"] isEqual: @"yes"];
  NSUInteger limit = params[@"limit"] == nil ? kSentences
    : [params[@"limit"] unsignedIntegerValue];

  NSMutableDictionary<NSNumber *, NSNumber *> *retakes =
    [NSMutableDictionary dictionary];
  NSUInteger number = 0;
  for (NSArray<NSValue *> *group in [transcript retakes])
    {
      number++;
      for (NSValue *sentence in group)
        retakes[@([sentence rangeValue].location)] = @(number);
    }

  NSMutableArray *sentences = [NSMutableArray array];
  NSUInteger leftOut = 0;
  NSNumber *goOn = nil;
  for (NSValue *value in [transcript sentences])
    {
      NSRange range = [value rangeValue];
      if (part && (items[range.location].start >= to
                   || items[NSMaxRange(range) - 1].end <= from))
        continue;
      if ([sentences count] == limit)
        {
          if (leftOut++ == 0)
            goOn = VEAgentTime (items[range.location].start);
          continue;
        }
      NSMutableDictionary *entry =
        [self entryForItems: range text: [transcript textOfItems: range]
                         of: transcript cuts: cuts];
      NSNumber *retake = retakes[@(range.location)];
      if (retake != nil)
        entry[@"retake"] = retake;
      if (NSMaxRange(range) < [items count]
          && items[NSMaxRange(range)].isPause
          && !items[NSMaxRange(range)].isUnknown)
        entry[@"pauseAfter"] =
          VEAgentTime (items[NSMaxRange(range)].duration);
      if (words)
        {
          NSMutableArray *list = [NSMutableArray array];
          for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
            {
              if (items[i].isPause || items[i].isRemoved)
                continue;
              NSMutableDictionary *word =
                [self entryForItems: NSMakeRange(i, 1) text: items[i].text
                                 of: transcript cuts: cuts];
              if (items[i].confidence < kUnsure)
                word[@"unsure"] = @YES;
              [list addObject: word];
            }
          entry[@"words"] = list;
        }
      [sentences addObject: entry];
    }

  NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"sentences": sentences,
       @"state": [self stateOfDocument: document] }];
  if (transcript.language != nil)
    answer[@"language"] = transcript.language;
  if (leftOut > 0)
    answer[@"leftOut"] = @{ @"sentences": @(leftOut), @"from": goOn };
  return answer;
}

@end

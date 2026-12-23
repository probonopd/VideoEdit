/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What an assistant reads of the speech, and that it can cut with the times
 * that it gets. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VEAgentEditor.h"
#import "VEAgentReader+Transcript.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VESoundLevels.h"
#import "VESpeechStore.h"
#import "VETestFilm.h"
#import "VETestSpeech.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VideoDocument.h"

static NSDictionary *ask(VideoDocument *document, NSDictionary *params)
{
  NSError *error = nil;
  NSDictionary *answer =
    [VEAgentReader callMethod: @"getTranscript" params: params
                     document: document error: &error];
  if (error != nil)
    NSLog(@"%@", error);
  PASS(answer != nil && [NSJSONSerialization isValidJSONObject: answer],
       "the answer can be sent");
  return answer;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  VETestFilm *film = [[VETestFilm alloc] initWithWords: @[
      @[ @0.52, @"We open the window." ],
      @[ @5.21, @"We open the window." ],
      @[ @12.0, @"It shows ?every file." ] ] length: 16.0];
  VideoDocument *document = film.document;

  NSDictionary *answer = ask(document, nil);
  PASS([answer[@"sentences"] count] == 0
       && [answer[@"state"] rangeOfString: @"The user can"].length > 0,
       "before the recognition it says who can start it");
  PASS([film.service.recognizers count] == 0, "and does not start it");

  [film recognize];
  answer = ask(document, @{ @"words": @"yes" });
  NSArray<NSDictionary *> *sentences = answer[@"sentences"];
  PASS([sentences count] == 3
       && [sentences[2][@"filmText"] isEqual: @"It shows every file."]
       && [answer[@"language"] isEqual: @"en"], "every sentence is there");
  PASS([sentences[0][@"retake"] isEqual: @1]
       && [sentences[1][@"retake"] isEqual: @1]
       && sentences[2][@"retake"] == nil, "with those that are said again");
  PASS([sentences[0][@"pauseAfter"] doubleValue] > 2.0,
       "and the pauses between them");
  NSArray<NSDictionary *> *words = sentences[2][@"words"];
  PASS([words count] == 4 && [words[2][@"unsure"] isEqual: @YES]
       && words[1][@"unsure"] == nil, "words say when they are not certain");

  answer = ask(document, @{ @"limit": @1 });
  PASS([answer[@"sentences"] count] == 1
       && answer[@"sentences"][0][@"words"] == nil
       && [answer[@"leftOut"][@"sentences"] isEqual: @2],
       "it comes in pages");
  answer = ask(document, @{ @"limit": @1,
                            @"from": answer[@"leftOut"][@"from"] });
  PASS([answer[@"sentences"] count] == 1
       && fabs([answer[@"sentences"][0][@"start"] doubleValue] - 5.21) < 0.01,
       "and goes on where the last one ended");

  /* --- cutting with these times --- */
  VEClip *clip = [document.project.timeline
                   trackForKind: VETrackKindMain].clips[0];
  NSError *error = nil;
  id done = [VEAgentEditor apply: @[ @{ @"op": @"cutPauses",
      @"clip": clip.uniqueID,
      @"ranges": @[ @[ sentences[0][@"cutFrom"], sentences[0][@"cutTo"] ],
                    @[ words[2][@"cutFrom"], words[2][@"cutTo"] ] ],
      @"after": @0, @"before": @0, @"fade": @0 } ]
    label: @"Cut" document: document command: NULL error: &error];
  PASS(done != nil, "the times can be given to the operation as they are (%s)",
       [[error localizedDescription] UTF8String]);
  [VETestFilm run: 0.1];
  sentences = ask(document, nil)[@"sentences"];
  PASS([sentences count] == 2
       && [sentences[1][@"filmText"] isEqual: @"It shows file."],
       "and exactly these words are gone (%s)",
       [[[sentences valueForKey: @"filmText"] description] UTF8String]);
  VESoundLevels *levels = [[VESpeechStore sharedStore]
    levelsOfFile: [film.asset.fileURL path]];
  BOOL quiet = YES;
  NSArray<VEClip *> *clips = [document.project.timeline
                               trackForKind: VETrackKindMain].clips;
  for (NSUInteger i = 0; i + 1 < [clips count]; i++)
    if ([levels levelAtTime: clips[i].sourceOut] > -50.0
        || [levels levelAtTime: clips[i + 1].sourceIn] > -50.0)
      quiet = NO;
  PASS(quiet && [clips count] >= 2, "with every cut where nobody speaks");

  NSString *all = [[VEAgentEditor operations] description];
  PASS([all rangeOfString: @"ecognize"].length == 0,
       "no operation has speech recognized");
  [film end];
  [film release];
  [arp release];
  return 0;
}

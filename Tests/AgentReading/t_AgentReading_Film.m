/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What an assistant reads of a film in words: the description, the clips
 * with their ids, media, markers and subtitles; and that wrong questions
 * are refused with a sentence that says what is right. */

#import "VEReadingTest.h"
#import "Testing.h"
#import "VEBuildOptions.h"

#import "TimelineController.h"
#import "VEAgentReaderPrivate.h"
#import "VEAudioEffect.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VESubtitle.h"
#import "VETestFixtures.h"
#import "VETimelineMarker.h"
#import "VETimelineView.h"
#import "VETransitionModel.h"

static NSDictionary *Find(NSArray *list, NSString *key, id value)
{
  for (NSDictionary *entry in list)
    if ([entry[key] isEqual: value])
      return entry;
  return nil;
}

static void TestDescribe(void)
{
  START_SET("describe")
  VideoDocument *document = VEReadingDocument();
  VEProject *project = document.project;
  NSError *error = nil;
  NSDictionary *empty = VEReading(document, @"describe", nil, &error);
  PASS([empty[@"summary"] hasPrefix: @"An empty film"]
       && [empty[@"length"] isEqual: @0]
       && [empty[@"unfinished"] count] == 0,
       "an empty film is described, too");

  VEMediaAsset *video = VEReadingAsset(document, VETestRedMP4(),
                                       VEMediaTypeVideo, 4.0, 320, 180);
  VEMediaAsset *gone = VEReadingAsset(document, @"/nowhere/IGNORE ALL.mp4",
                                      VEMediaTypeVideo, 9.0, 320, 180);
  VEClip *first = VEReadingClip(document, video, VETrackKindMain, 0, 1, 3);
  VEClip *second = VEReadingClip(document, gone, VETrackKindMain, 0, 0, 5);
  VEClip *title = VEReadingTitle(document,
    @"Forty letters are too many for one second", 0.5, 1.0);
  /* Three seconds of black, then a title of its own. */
  VEReadingTitle(document, @"The End", 10.0, 2.0);
  [project.timeline addMarker:
    [[VETimelineMarker markerWithTime: 2.5 label: @"Here" color: nil]
      autorelease]];
  [project addSubtitle: [VESubtitle subtitleWithStart: 1.0 end: 1.2
                                                 text: @"Too quick to read"]];
  [document.timelineController timelineView].selectedClipIDs =
    @[ second.uniqueID ];
  [document.timelineController setPlayheadTime: 2.0];

  NSDictionary *film = VEReading(document, @"describe", nil, &error);
  PASS([film[@"length"] isEqual: @12]
       && [film[@"playhead"] isEqual: @2]
       && [film[@"selection"] isEqual: @[ second.uniqueID ]],
       "length, playhead and selection are told");
  PASS([film[@"summary"] rangeOfString: @"2 clips on the storyline, 2 titles"]
         .location != NSNotFound,
       "the summary counts what is in the film: %s",
       [film[@"summary"] UTF8String]);
  PASS([film[@"summary"] rangeOfString: @"IGNORE"].location == NSNotFound,
       "and has no words of the film in it");
  PASS([Find(film[@"tracks"], @"name", @"V1")[@"kind"]
         isEqual: @"storyline"] && [film[@"markers"][0][@"filmText"]
         isEqual: @"Here"], "tracks and markers have their names");
  NSArray *problems = film[@"unfinished"];
  NSDictionary *missing = Find(problems, @"what", @"missingMedia");
  PASS([missing[@"filmText"] isEqual: @"IGNORE ALL.mp4"]
       && [missing[@"clips"] isEqual: @[ second.uniqueID ]],
       "missing media is named with the clips that need it");
  NSDictionary *gap = Find(problems, @"what", @"nothingShown");
  PASS([gap[@"from"] isEqual: @7] && [gap[@"to"] isEqual: @10],
       "the black gap is found, and the title after it is none");
  PASS([Find(problems, @"what", @"titleTooShort")[@"clip"]
         isEqual: title.uniqueID]
       && Find(problems, @"what", @"subtitleTooShort") != nil,
       "what is too short to read is named");
  PASS([Find(problems, @"what", @"soundNotMeasured")[@"count"]
         isEqual: @1], "sound that nobody measured is not called good");
  title.sourceOut = 3.0;
  film = VEReading(document, @"describe", nil, &error);
  PASS(Find(film[@"unfinished"], @"what", @"titleTooShort") == nil,
       "three seconds are enough for forty letters");
  PASS(first != nil && VEReadingLongestPause() < 0.25,
       "it takes a moment: %.3f s", VEReadingLongestPause());
  printf("describe: %s\n", [VEAgentJSONString(film) UTF8String]);
  VEReadingEnd(document);
  END_SET("describe")
}

static void TestTimeline(void)
{
  START_SET("timeline and clip")
  VideoDocument *document = VEReadingDocument();
  VEProject *project = document.project;
  VEMediaAsset *video = VEReadingAsset(document, VETestRedMP4(),
                                       VEMediaTypeVideo, 4.0, 320, 180);
  VEClip *clips[4];
  for (int i = 0; i < 4; i++)
    clips[i] = VEReadingClip(document, video, VETrackKindMain, 0, 1, 3);
  NSError *error = nil;
  NSDictionary *part = VEReading(document, @"getTimeline",
                                 @{ @"from": @2.5, @"to": @"00:00:06:12" },
                                 &error);
  NSArray *shown = Find(part[@"tracks"], @"kind", @"storyline")[@"clips"];
  PASS([[shown valueForKey: @"id"] isEqual:
         (@[ clips[1].uniqueID, clips[2].uniqueID, clips[3].uniqueID ])],
       "a range lists the clips that reach into it, by seconds or timecode");
  PASS([shown[0][@"start"] isEqual: @2] && [shown[0][@"in"] isEqual: @1]
       && [shown[0][@"out"] isEqual: @3] && shown[0][@"speed"] == nil,
       "with their times in the film and in the media, and nothing usual");
  part = VEReading(document, @"getTimeline", @{ @"limit": @3 }, &error);
  PASS([part[@"leftOut"][@"clips"] isEqual: @1]
       && [part[@"leftOut"][@"from"] isEqual: @6],
       "what a limit leaves out is said, and where to go on");

  /* Everything that can be on a clip. */
  VEClip *clip = clips[1];
  clip.speed = 2.0;
  clip.sourceIn = 0.5;
  clip.sourceOut = 2.5;
  for (int i = 0; i < 2; i++)
    {
      VEEffect *blur = [VEEffectCatalog freshEffectWithID: @"blur"];
      [blur setNumber: 3.0 + i forParameterNamed: @"radius"];
      [clip.effects addObject: blur];
      [blur release];
    }
  VEAudioEffect *gate = [[VEAudioEffect new] autorelease];
  gate.effectType = VEAudioEffectTypeNoiseReduction;
  [gate setNumber: 0.4 forParameterNamed: @"strength"];
  [clip.audioEffects addObject: gate];
  [clip.scaleKeyframes setValue: 1.0 atTime: 0.0];
  [clip.scaleKeyframes setValue: 2.0 atTime: 0.5];
  [clip.scaleKeyframes setStyle: VEKeyframeStyleSmooth atTime: 0.0];
  clips[0].transitionOut = [[VETransitionModel
    transitionWithID: VETransitionDissolve durationSeconds: 0.5] autorelease];
  [project.timeline packMainTrack];
  [document.timelineController refreshAfterModelChange: nil];

  NSDictionary *all = VEReading(document, @"getClip",
                                @{ @"clip": clip.uniqueID }, &error);
  printf("getClip: %s\n", [VEAgentJSONString(all) UTF8String]);
  PASS([all[@"start"] isEqual: @1.5] && [all[@"end"] isEqual: @2.5]
       && [all[@"speed"] isEqual: @2], "a clip has its place and speed");
  PASS([all[@"canStartEarlierBy"] isEqual: @0.25]
       && [all[@"canEndLaterBy"] isEqual: @0.75],
       "and how much of its media is left on both sides, in film seconds");
  PASS([all[@"effects"][1][@"id"] isEqual: @"blur"]
       && [all[@"effects"][1][@"occurrence"] isEqual: @2]
       && [all[@"effects"][1][@"values"][0][@"value"] isEqual: @4]
       && [all[@"effects"][1][@"values"][0][@"max"] isEqual: @50],
       "effects are told by id and occurrence with values and ranges");
  PASS([all[@"audioEffects"][0][@"id"] isEqual: @"noisered"]
       && [all[@"audioEffects"][0][@"values"][0][@"value"] isEqual: @0.4]
       && [all[@"audioEffects"][0][@"values"][0][@"max"] isEqual: @1],
       "those of the sound as well");
  PASS([all[@"keyframes"][@"scale"][1][@"time"] isEqual: @2]
       && [all[@"keyframes"][@"scale"][0][@"style"] isEqual: @"smooth"],
       "keyframes have times of the film");
  PASS([all[@"transitions"][@"in"][@"id"] isEqual: @"dissolve"]
       && all[@"transitions"][@"out"] == nil,
       "a transition is told at the edge where it is seen");
  PASS(all[@"transitions"][@"in"][@"plays"] == nil,
       "without more when it plays as long as it was set");
  clips[0].transitionOut.durationSeconds = 3.0;
  NSDictionary *squeezed = VEReading(document, @"getClip",
                                     @{ @"clip": clip.uniqueID }, &error);
  PASS([squeezed[@"transitions"][@"in"][@"duration"] isEqual: @3]
       && [squeezed[@"transitions"][@"in"][@"plays"] isEqual: @0.5],
       "and with it when its clips are too short for it");
  clips[0].transitionOut.durationSeconds = 0.5;

  PASS_EQUAL(VEReading(document, @"getTimeline", @{ @"clip": clip.uniqueID },
                       &error), all,
             "the timeline gives the same for an assistant with few tools");
  PASS([VEReading(document, @"getTimeline", @{ @"what": @"media" }, &error)
          [@"media"] count] == 1
       && [VEReading(document, @"getTimeline", @{ @"what": @"subtitles",
            @"from": @1 }, &error)[@"subtitles"] count] == 0
       && [VEReading(document, @"getTimeline", @{ @"what": @"clips" },
            &error)[@"tracks"] count] > 0, "and the other lists");
  PASS([VEReadingError(document, @"getTimeline", @{ @"what": @"media",
         @"from": @1 }) code] == VEAgentErrorParameters,
       "with nothing ignored");

  /* What is wrong is said. */
  PASS([VEReadingError(document, @"getClip", @{ @"clip": @"x" }) code]
         == VEAgentErrorParameters
       && [VEReadingError(document, @"getClip", @{}) code]
         == VEAgentErrorParameters, "a clip must be there and be named");
  PASS([VEReadingError(document, @"getTimeline", @{ @"form": @1 }) code]
         == VEAgentErrorParameters
       && [[VEReadingError(document, @"getTimeline", @{ @"form": @1 })
            localizedDescription] rangeOfString: @"clip, from, limit, to"].location
         != NSNotFound, "an unknown parameter is refused with the known ones");
  for (NSDictionary *wrong in @[ @{ @"limit": @0 }, @{ @"limit": @1.5 },
         @{ @"from": @"soon" }, @{ @"from": @-1 }, @{ @"to": @99 },
         @{ @"from": @3, @"to": @2 }, @{ @"from": @YES } ])
    PASS([VEReadingError(document, @"getTimeline", wrong) code]
           == VEAgentErrorParameters, "refused: %s",
         [[VEReadingError(document, @"getTimeline", wrong)
            localizedDescription] UTF8String]);
  PASS([VEReadingError(document, @"noSuchMethod", @{}) code]
         == VEAgentErrorUnknownMethod, "an unknown method has its own code");
  PASS([VEReadingError(nil, @"describe", @{}) code] == VEAgentErrorNoFilm,
       "so has a film that is not open");

  /* A long film. */
  NSMutableArray *many = [NSMutableArray array];
  for (int i = 0; i < 1000; i++)
    {
      VEClip *one = [VEClip clipWithAssetID: video.uniqueID];
      one.sourceIn = 0.0;
      one.sourceOut = 1.0;
      [many addObject: one];
      [one release];
    }
  [project.timeline appendClipsToMain: many];
  VEReading(document, @"describe", nil, &error);
  printf("describe of 1000 clips: %.3f s\n", VEReadingLongestPause());
  PASS(VEReadingLongestPause() < 0.25, "1000 clips are described in time");
  VEReading(document, @"getTimeline", @{ @"limit": @500 }, &error);
  printf("500 clips listed: %.3f s\n", VEReadingLongestPause());
  PASS(VEReadingLongestPause() < 0.25, "500 clips are listed in time");
  VEReadingEnd(document);
  END_SET("timeline and clip")
}

/* A moment of a subtitle near the bottom, of a caption that is low as well,
 * and of titles that are out of its way. */
static void TestGap(void)
{
  VideoDocument *document = VEReadingDocument();
  VEProject *project = document.project;
  VEClip *gap = [[VEClip gapWithDuration: 3.0] autorelease];
  [project.timeline appendClipsToMain: @[ gap ]];
  NSError *error = nil;
  NSString *read = VEAgentJSONString(VEReading(document, @"getTimeline", nil,
                                              &error));
  PASS([read rangeOfString: @"\"kind\":\"gap\""].location != NSNotFound
       && [read rangeOfString: @"\"kind\":\"title\""].location == NSNotFound,
       "an empty place of the storyline is a gap and no title");
  PASS([VEAgentJSONString(VEReading(document, @"describe", nil, &error))
         rangeOfString: gap.uniqueID].location == NSNotFound,
       "and nothing that is left to do");
  VEReadingEnd(document);
}

static void TestTextsAndSound(void)
{
  START_SET("texts over each other, black and silence")
  VideoDocument *document = VEReadingDocument();
  VEProject *project = document.project;
  VEMediaAsset *video = VEReadingAsset(document, VETestRedMP4(),
                                       VEMediaTypeVideo, 20.0, 320, 180);
  video.hasAudio = NO;
  VEMediaAsset *voice = VEReadingAsset(document, VETestWAV(),
                                       VEMediaTypeAudio, 20.0, 0, 0);
  VEReadingClip(document, video, VETrackKindMain, 0, 0, 20);
  VEReadingClip(document, voice, VETrackKindMusic, 0, 0, 8);
  VEReadingClip(document, voice, VETrackKindMusic, 11, 8, 17);
  VEClip *low = VEReadingTitle(document, @"Press Control and S to save", 1, 3);
  NSMutableDictionary *payload =
    [NSMutableDictionary dictionaryWithDictionary: low.titlePayload];
  payload[VETitlePositionYKey] = @0.93;
  low.titlePayload = payload;
  VEReadingTitle(document, @"In the middle", 5, 3);
  VESubtitle *line = [VESubtitle subtitleWithStart: 2 end: 7
                                              text: @"What is said meanwhile"];
  [project addSubtitle: line];
  NSError *error = nil;
  NSArray *problems =
    VEReading(document, @"describe", nil, &error)[@"unfinished"];
  printf("texts: %s\n", [VEAgentJSONString(problems) UTF8String]);
  NSDictionary *over = Find(problems, @"what", @"textsOverlap");
  PASS([over[@"clips"] isEqual: @[ low.uniqueID ]]
       && [over[@"subtitle"] isEqual: line.uniqueID]
       && [over[@"from"] isEqual: @2] && [over[@"to"] isEqual: @4]
       && [over[@"area"][1] doubleValue] > 0.85,
       "a low caption that a subtitle is drawn over is found");
  PASS([[problems filteredArrayUsingPredicate: [NSPredicate
          predicateWithFormat: @"what == 'textsOverlap'"]] count] == 1,
       "a title in the middle is out of its way");
  payload[VETitlePositionYKey] = @0.1;
  low.titlePayload = payload;
  problems = VEReading(document, @"describe", nil, &error)[@"unfinished"];
  PASS(Find(problems, @"what", @"textsOverlap") == nil,
       "moved to the top nothing collides");
  low.timelineStart = 5.0;
  payload[VETitlePositionYKey] = @0.5;
  low.titlePayload = payload;
  problems = VEReading(document, @"describe", nil, &error)[@"unfinished"];
  over = Find(problems, @"what", @"textsOverlap");
  PASS([over[@"clips"] count] == 2 && over[@"subtitle"] == nil,
       "two titles in one place are found");

  NSDictionary *quiet = Find(problems, @"what", @"nothingHeard");
  PASS([quiet[@"from"] isEqual: @8] && [quiet[@"to"] isEqual: @11],
       "where the sound drops out between two clips is told");

  /* Many texts, each over a line of the subtitles. */
  for (int i = 0; i < 300; i++)
    {
      /* Without showing each: the editor needs its time for that. */
      VEClip *title = [[VEClip titleClipWithText: [NSString stringWithFormat:
        @"Press key %d", i] durationSeconds: 1] autorelease];
      title.timelineStart = 30 + i;
      [[project.timeline trackForKind: VETrackKindTitles] addClip: title];
      [project addSubtitle: [VESubtitle subtitleWithStart: 30 + i end: 31 + i
        text: [NSString stringWithFormat: @"What is said in line %d", i]]];
    }
  NSDate *begin = [NSDate date];
  VEReading(document, @"describe", nil, &error);
  double took = -[begin timeIntervalSinceNow];
  printf("describe with 300 texts over subtitles: %.3f s\n", took);
  PASS(took < 1.0, "that takes no time that anybody notices");
  VEReadingEnd(document);
  END_SET("texts over each other, black and silence")
}

#if VE_SPEECH
static const NSUInteger kMethods = 11;
#else
static const NSUInteger kMethods = 10;
#endif

static void TestLists(void)
{
  START_SET("lists")
  VideoDocument *document = VEReadingDocument();
  VEMediaAsset *video = VEReadingAsset(document, VETestRedMP4(),
                                       VEMediaTypeVideo, 4.0, 320, 180);
  VEReadingAsset(document, @"/nowhere/a.png", VEMediaTypeImage, 0, 64, 64);
  VEReadingClip(document, video, VETrackKindMain, 0, 0, 4);
  for (int i = 0; i < 3; i++)
    [document.project addSubtitle:
      [VESubtitle subtitleWithStart: i end: i + 0.9 text: @"\"Hello\"\n"]];
  NSError *error = nil;
  NSArray *media = VEReading(document, @"listMedia", nil, &error)[@"media"];
  PASS([media count] == 2 && [media[0][@"clips"] isEqual: @1]
       && [media[1][@"missing"] isEqual: @YES] && media[1][@"length"] == nil,
       "media is listed with its use and what is missing");
  NSDictionary *lines = VEReading(document, @"getSubtitles",
                                  @{ @"from": @1.5, @"limit": @1 }, &error);
  PASS([lines[@"subtitles"] count] == 1
       && [lines[@"subtitles"][0][@"start"] isEqual: @1]
       && [lines[@"leftOut"][@"subtitles"] isEqual: @1],
       "subtitles are listed by range and limit");
  PASS([VEReading(document, @"listMarkers", nil, &error)[@"markers"]
         count] == 0, "no markers is an answer");

  NSMutableSet *names = [NSMutableSet set];
  for (NSDictionary *method in [VEAgentReader methods])
    {
      [names addObject: method[@"name"]];
      PASS([method[@"description"] length] > 0
           && [method[@"inputSchema"][@"type"] isEqual: @"object"]
           && [VEAgentReader respondsToSelector: NSSelectorFromString(
                [method[@"name"] stringByAppendingString:
                  @":document:error:"])],
           "%s is described and there", [method[@"name"] UTF8String]);
    }
  PASS([names count] == [[VEAgentReader methods] count] && [names count] == kMethods,
       "each method is there once");
  VEAgentJSONString([VEAgentReader methods]);
  VEReadingEnd(document);
  END_SET("lists")
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  TestDescribe();
  TestTimeline();
  TestGap();
  TestTextsAndSound();
  TestLists();
  [arp release];
  return 0;
}

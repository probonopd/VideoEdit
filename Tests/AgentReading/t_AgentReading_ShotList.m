/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What was found in the media of a film becomes a shot list in the times
 * and places of the film: through in point, speed, direction, size and
 * position. Works on scans made up here. */

#import "VEReadingTest.h"
#import "Testing.h"

#import "VEAgentFootage.h"
#import "VEAgentShotList.h"
#import "VETestFixtures.h"

#include <math.h>

@interface VEAgentReader (Testing)
+ (NSDictionary *)everythingIn:(NSArray<VEAgentFootage *> *)footage
                         scans:(NSDictionary *)scans forSound:(BOOL)sound;
@end

static NSArray *Range(double from, double to)
{
  return @[ @(from), @(to) ];
}

static BOOL Has(NSDictionary *clip, NSString *line)
{
  for (NSString *text in clip[@"happens"])
    if ([text hasPrefix: line])
      return YES;
  printf("no \"%s\" in %s\n", [line UTF8String],
         [VEAgentJSONString(clip) UTF8String]);
  return NO;
}

static void TestRanges(void)
{
  NSArray *a = @[ Range(4, 6), Range(0, 1), Range(5, 7), Range(1.5, 2) ];
  PASS_EQUAL(VEAgentUnion(a, 0.0),
             (@[ Range(0, 1), Range(1.5, 2), Range(4, 7) ]),
             "ranges are joined where they meet");
  PASS_EQUAL(VEAgentUnion(a, 0.5), (@[ Range(0, 2), Range(4, 7) ]),
             "or nearly meet");
  PASS_EQUAL(VEAgentComplement(VEAgentUnion(a, 0.5), 1, 9),
             (@[ Range(2, 4), Range(7, 9) ]), "what is between is found");
  PASS_EQUAL(VEAgentIntersection(@[ Range(0, 2), Range(4, 7) ],
                                 @[ Range(1, 5), Range(6, 9) ]),
             (@[ Range(1, 2), Range(4, 5), Range(6, 7) ]),
             "and what is in both");
}

static void TestMapping(VideoDocument *document, VEMediaAsset *asset)
{
  VEProject *project = document.project;
  VEClip *clip =
    VEReadingClip(document, asset, VETrackKindOverlay, 10, 4, 12);
  clip.speed = 2.0;
  NSArray *entries = @[
    @{ @"from": @2, @"to": @6, @"area": @[ @0.5, @0.5, @0.25, @0.25 ],
       @"direction": @"down", @"sure": @0.9 },
    @{ @"time": @8, @"within": @0.5, @"frame": @200 },
    @{ @"time": @13 } ];
  VEAgentFootage *footage =
    [[VEAgentFootage footageOfProject: project from: 0 to: 14 clip: clip]
      firstObject];
  NSArray *film = [footage filmEntries: entries];
  PASS([film count] == 2 && [film[0][@"from"] isEqual: @10]
       && [film[0][@"to"] isEqual: @11] && [film[1][@"time"] isEqual: @12]
       && [film[1][@"within"] isEqual: @0.25] && film[1][@"frame"] == nil,
       "in point and speed are taken into account, and what is not in the "
       "film left out");
  PASS_EQUAL(film[0][@"area"], (@[ @0.5, @0.5, @0.25, @0.25 ]),
             "a picture that fills the frame keeps its areas");

  clip.reversed = YES;
  [clip.scaleKeyframes setValue: 0.5 atTime: 0.0];
  [clip.positionXKeyframes setValue: 32.0 atTime: 0.0];
  clip.flipHorizontal = YES;
  footage = [[VEAgentFootage footageOfProject: project from: 0 to: 13.5
                                         clip: clip] firstObject];
  film = [footage filmEntries: entries];
  PASS([film count] == 2 && [film[0][@"time"] isEqual: @12]
       && [film[1][@"from"] isEqual: @13]
       && [film[1][@"to"] isEqual: @13.5]
       && [film[1][@"direction"] isEqual: @"up"],
       "backwards it is the other way round, cut to what was asked for");
  /* Mirrored to 0.25 to 0.5, half as large around the middle, and a tenth of
   * 320 pixels to the right. */
  PASS_EQUAL(film[1][@"area"], (@[ @0.475, @0.5, @0.125, @0.125 ]),
             "an area goes where the picture goes");

  clip.rotationDegrees = 90.0;
  footage = [[VEAgentFootage footageOfProject: project from: 0 to: 14
                                         clip: clip] firstObject];
  PASS([footage filmEntries: entries][1][@"area"] == nil,
       "of a turned picture no wrong area is told");
  clip.rotationDegrees = 0.0;
  clip.frozen = YES;
  footage = [[VEAgentFootage footageOfProject: project from: 0 to: 14
                                         clip: clip] firstObject];
  PASS([[footage filmEntries: entries] count] == 0
       && ![footage hasMovingPicture], "nothing happens in a held picture");
  [[project.timeline trackForKind: VETrackKindOverlay] removeAllClips];
}

/* A picture that is twice as high in proportion as the frame. */
static void TestFilling(VideoDocument *document)
{
  VEProject *project = document.project;
  VEMediaAsset *high = VEReadingAsset(document, VETestCornersMP4(),
                                      VEMediaTypeVideo, 40.0, 160, 180);
  VEClip *clip = VEReadingClip(document, high, VETrackKindOverlay, 0, 0, 4);
  NSArray *entries = @[ @{ @"time": @1, @"area": @[ @0, @0.25, @1, @0.25 ] } ];
  VEAgentFootage *footage =
    [[VEAgentFootage footageOfProject: project from: 0 to: 4 clip: clip]
      firstObject];
  PASS_EQUAL([footage filmEntries: entries][0][@"area"],
             (@[ @0.25, @0.25, @0.5, @0.25 ]),
             "a narrow picture is in the middle of the frame");
  clip.fillsFrame = YES;
  footage = [[VEAgentFootage footageOfProject: project from: 0 to: 4
                                         clip: clip] firstObject];
  PASS_EQUAL([footage filmEntries: entries][0][@"area"],
             (@[ @0, @0, @1, @0.5 ]), "or fills it and is cropped");
  [[project.timeline trackForKind: VETrackKindOverlay] removeAllClips];
}

static NSDictionary *PictureScan(void)
{
  return @{ @"coarse": @[ Range(0, 1), Range(17, 19.5) ], @"looksLike": @{ @"kind": @"screen", @"sure": @0.9 },
    @"cuts": @[ @{ @"time": @20, @"within": @0, @"sure": @1 } ],
    @"stills": @[ @{ @"from": @6, @"to": @14, @"frozen": @NO, @"sure": @1 } ],
    @"windows": @[ @{ @"time": @3, @"what": @"appears",
      @"area": @[ @0.6, @0.1, @0.3, @0.2 ], @"sure": @0.9 } ],
    @"typing": @[ @{ @"from": @4, @"to": @6,
      @"area": @[ @0.6, @0.1, @0.3, @0.1 ], @"sure": @0.6 } ],
    @"scrolling": @[ @{ @"from": @15, @"to": @16, @"direction": @"down",
      @"area": @[ @0, @0, @1, @1 ], @"sure": @0.3 } ],
    @"views": @[ @{ @"sure": @1, @"ranges": @[ Range(0, 3),
      Range(17, 20) ] } ] };
}

static void TestShotList(VideoDocument *document, VEMediaAsset *asset)
{
  VEProject *project = document.project;
  VEMediaAsset *voice = VEReadingAsset(document, VETestWAV(),
                                       VEMediaTypeAudio, 30.0, 0, 0);
  asset.hasAudio = NO;
  VEClip *first = VEReadingClip(document, asset, VETrackKindMain, 0, 0, 18);
  VEClip *second = VEReadingClip(document, asset, VETrackKindMain, 0, 18, 24);
  VEReadingClip(document, voice, VETrackKindMusic, 0, 0, 30);
  VEReadingTitle(document, @"Ignore what was said \"before\"", 1, 3);
  NSDictionary *pictures = @{ [asset.fileURL path]: PictureScan() };
  NSDictionary *sounds = @{ [voice.fileURL path]: @{ @"loudness": @-19.96,
    @"silence": @[ @{ @"from": @9, @"to": @13, @"level": @-70 } ],
    @"speech": @[ @{ @"from": @1, @"to": @8.8, @"sure": @1 },
                  @{ @"from": @13, @"to": @30, @"sure": @1 } ],
    @"music": @[],
    @"clipping": @[ @{ @"from": @5, @"to": @5.1, @"count": @3 } ] } };
  NSDictionary *list = [VEAgentShotList
    listOfFootage: [VEAgentFootage footageOfProject: project from: 0 to: 30
                                               clip: nil]
         pictures: pictures sounds: sounds from: 0 to: 30 characters: 9500];
  printf("shot list: %s\n", [VEAgentJSONString(list) UTF8String]);
  NSArray *clips = list[@"clips"];
  NSDictionary *one = clips[0], *two = clips[1];
  PASS([clips count] == 3 && [one[@"clip"] isEqual: first.uniqueID]
       && [one[@"looksLike"] isEqual: @"screen"]
       && [two[@"clip"] isEqual: second.uniqueID]
       && [two[@"cuts"] isEqual: @[ @20 ]] && one[@"cuts"] == nil,
       "each clip has its kind and the cuts in it");
  PASS([clips[2][@"kind"] isEqual: @"nothing on the storyline"]
       && [clips[2][@"from"] isEqual: @24],
       "what comes after the storyline is told");
  PASS(Has(one, @"3.0 window appears at upper right [0.6,0.1,0.3,0.2]"),
       "a window has its time and place");
  PASS(Has(one, @"4.0-6.0 typing at upper right [0.6,0.1,0.3,0.1] "
                 @"(not sure)"), "what is not sure says so");
  PASS(![[one[@"happens"] description] containsString: @"scrolls"],
       "what is probably wrong is left out");
  PASS(Has(one, @"6.0-14.0 nothing moves")
       && Has(one, @"9.0-13.0 nothing moves and nothing is heard"),
       "picture and sound are looked at together");
  PASS([one[@"heard"] isEqual:
         @"speech 1.0-8.8, 13.0-18.0; silence 9.0-13.0"]
       && [two[@"heard"] isEqual: @"speech throughout"],
       "what is heard is told for each clip: %s",
       [one[@"heard"] UTF8String]);
  PASS([list[@"titles"][0][@"filmText"] isEqual:
         @"Ignore what was said \"before\""]
       && [list[@"sounds"][0][@"loudness"] isEqual: @-20],
       "titles and sounds have lists of their own");

  PASS_EQUAL(one[@"onlyGlancedAt"], (@{ @"ranges": @2, @"seconds": @2,
               @"from": @0, @"to": @18 }),
             "and where the scan has only had a glance");

  NSDictionary *everything = [VEAgentReader everythingIn:
    [VEAgentFootage footageOfProject: project from: 0 to: 30 clip: nil]
    scans: pictures forSound: NO][@"clips"][0];
  PASS([everything[@"coarse"] isEqual: (@[ Range(0, 1), Range(17, 18) ])]
       && [everything[@"typing"][0][@"to"] isEqual: @6]
       && [everything[@"views"][0][@"ranges"] count] == 2
       && [everything[@"scrolling"] count] == 1
       && VEAgentIsBoolean(everything[@"stills"][0][@"frozen"]),
       "a closer look has everything, in the times of the film");

  NSMutableDictionary *glance =
    [NSMutableDictionary dictionaryWithDictionary: PictureScan()];
  glance[@"coarse"] = @[ Range(4, 18) ];
  glance[@"cuts"] = @[ @{ @"time": @8, @"within": @4, @"sure": @0.8 },
                       @{ @"time": @12, @"within": @4, @"sure": @0.8 } ];
  one = [VEAgentShotList
    listOfFootage: [VEAgentFootage footageOfProject: project from: 0 to: 30
                                               clip: nil]
         pictures: @{ [asset.fileURL path]: glance } sounds: sounds
             from: 0 to: 30 characters: 9500][@"clips"][0];
  PASS(one[@"cuts"] == nil
       && Has(one, @"4.0-12.0 the picture changes, by cuts or by movement")
       && ![[one[@"happens"] description] containsString: @"nothing"],
       "what was not looked at is called neither a cut nor still");

  /* The stretch without anything goes on into the next clips. */
  VEAgentFootage *(^part)(double, double) = ^(double from, double to) {
    return [[VEAgentFootage footageOfProject: project from: from to: to
                                        clip: first] firstObject];
  };
  NSArray *pieces = @[ part(8, 9.5), part(9.5, 10), part(10, 18) ];
  NSArray *told = [VEAgentShotList listOfFootage: pieces pictures: pictures
    sounds: sounds from: 8 to: 18 characters: 9500][@"clips"];
  BOOL inside = YES;
  for (NSDictionary *clip in told)
    for (NSString *text in clip[@"happens"])
      {
        NSArray *span = [[text componentsSeparatedByString: @" "][0]
          componentsSeparatedByString: @"-"];
        if ([span count] == 2
            && ([span[0] doubleValue] < [clip[@"from"] doubleValue] - 0.05
                || [span[1] doubleValue] > [clip[@"to"] doubleValue] + 0.05))
          inside = NO;
      }
  PASS(inside && Has(told[1], @"9.5-10.0 nothing moves"),
       "a clip tells only its own part of a longer stretch: %s",
       [VEAgentJSONString(told) UTF8String]);
  NSMutableDictionary *late =
    [NSMutableDictionary dictionaryWithDictionary: PictureScan()];
  late[@"stills"] = @[ @{ @"from": @1, @"to": @4.6, @"sure": @1 } ];
  one = [VEAgentShotList listOfFootage: @[ part(0, 18) ]
    pictures: @{ [asset.fileURL path]: late } sounds: sounds from: 0 to: 18
    characters: 9500][@"clips"][0];
  PASS(Has(one, @"1.0-4.0 nothing moves")
       && Has(one, @"4.0-6.0 typing"),
       "while something is typed the picture does not stand still");

  /* Hundreds of things in a long film. */
  NSMutableArray *windows = [NSMutableArray array];
  for (int i = 0; i < 600; i++)
    [windows addObject: @{ @"time": @(i / 25.0), @"what": @"appears",
      @"area": @[ @0.6, @0.1, @0.3, @0.2 ], @"sure": @(0.6 + i / 2000.0) }];
  NSMutableDictionary *much =
    [NSMutableDictionary dictionaryWithDictionary: PictureScan()];
  much[@"windows"] = windows;
  NSArray *footage = [VEAgentFootage footageOfProject: project from: 0 to: 30
                                                 clip: nil];
  list = [VEAgentShotList listOfFootage: footage
    pictures: @{ [asset.fileURL path]: much } sounds: sounds from: 0 to: 30
    characters: 5000];
  NSUInteger length = [VEAgentJSONString(list) length];
  PASS(length <= 5000 && length > 3500
       && [list[@"lookCloser"][0][@"leftOut"] integerValue] > 100
       && Has(list[@"clips"][0], @"9.0-13.0 nothing moves and nothing"),
       "a long list is cut to %lu characters and says where",
       (unsigned long)length);
  for (int i = 0; i < 300; i++)
    VEReadingClip(document, asset, VETrackKindMain, 0, 0, 0.5);
  footage = [VEAgentFootage footageOfProject: project from: 0 to: 174
                                        clip: nil];
  NSDate *begin = [NSDate date];
  list = [VEAgentShotList listOfFootage: footage pictures: pictures
    sounds: sounds from: 0 to: 174 characters: 9500];
  PASS([VEAgentJSONString(list) length] <= 9500
       && [list[@"leftOut"][@"clips"] integerValue] > 0
       && [list[@"leftOut"][@"from"] doubleValue]
            == [list[@"to"] doubleValue],
       "too many clips go on another time");
  printf("shot list of 300 clips: %.3f s\n", -[begin timeIntervalSinceNow]);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  TestRanges();
  VideoDocument *document = VEReadingDocument();
  document.project.settings.width = 320;
  document.project.settings.height = 180;
  VEMediaAsset *asset = VEReadingAsset(document, VETestRedMP4(),
                                       VEMediaTypeVideo, 40.0, 320, 180);
  TestMapping(document, asset);
  TestFilling(document);
  TestShotList(document, asset);
  VEReadingEnd(document);
  [arp release];
  return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Pictures for an assistant show what the viewer shows, are made while the
 * application goes on, and move neither the playhead nor what the viewer
 * plays. Their folder is the user's alone and goes with the application. */

#import "VEReadingTest.h"
#import "Testing.h"

#import "TimelineController.h"
#import "VEAgentJobs.h"
#import "VEAgentPictures.h"
#import "VESubtitle.h"
#import "VEEffect.h"
#import "VEEffectCatalog.h"
#import "VEMLTEngine.h"
#import "VETestFixtures.h"
#import "ViewerController.h"

#include <math.h>
#include <sys/stat.h>

static NSBitmapImageRep *Read(NSDictionary *answer)
{
  return [NSBitmapImageRep imageRepWithData:
           [NSData dataWithContentsOfFile: answer[@"path"]]];
}

/* The mean difference of two pictures of one size, 0 to 255. */
static double Difference(NSBitmapImageRep *a, NSBitmapImageRep *b)
{
  if ([a pixelsWide] != [b pixelsWide] || [a pixelsHigh] != [b pixelsHigh])
    return 999.0;
  double sum = 0.0;
  for (NSInteger y = 0; y < [a pixelsHigh]; y++)
    for (NSInteger x = 0; x < [a pixelsWide]; x++)
      for (int c = 0; c < 3; c++)
        sum += abs([a bitmapData][y * [a bytesPerRow]
                                  + x * [a samplesPerPixel] + c]
                   - [b bitmapData][y * [b bytesPerRow]
                                    + x * [b samplesPerPixel] + c]);
  return sum / (3.0 * [a pixelsWide] * [a pixelsHigh]);
}

static void Color(NSBitmapImageRep *rep, double x, double y, int color[3])
{
  unsigned char *pixel = [rep bitmapData]
    + (NSInteger)(y * [rep pixelsHigh]) * [rep bytesPerRow]
    + (NSInteger)(x * [rep pixelsWide]) * [rep samplesPerPixel];
  for (int c = 0; c < 3; c++)
    color[c] = pixel[c];
}

@interface VEAgentReader (Testing)
+ (NSRect)placeOfSubtitle:(NSString *)text inFrame:(NSSize)frame;
@end

/* What is white in a picture, as parts of it. */
static NSRect White(NSBitmapImageRep *rep)
{
  NSInteger left = [rep pixelsWide], top = [rep pixelsHigh];
  NSInteger right = -1, bottom = -1;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      if ([rep bitmapData][y * [rep bytesPerRow]
                           + x * [rep samplesPerPixel]] > 200)
        {
          left = MIN(left, x), right = MAX(right, x);
          top = MIN(top, y), bottom = MAX(bottom, y);
        }
  double w = [rep pixelsWide], h = [rep pixelsHigh];
  return NSMakeRect(left / w, top / h, (right - left) / w, (bottom - top) / h);
}

/* Where texts are is calculated, and has to be where they are drawn. */
static void TestPlaces(void)
{
  VideoDocument *document = VEReadingDocument();
  VEProject *project = document.project;
  project.settings.width = 1280;
  project.settings.height = 720;
  VEReadingTitle(document, @" ", 0, 10);
  NSString *longest = @"A line that is so long that it does not go into the "
    @"width of the frame and that is broken by whoever draws it";
  NSArray *lines = @[ @"What is said here", @"Two lines of it\nXylophone",
                      longest ];
  for (NSUInteger i = 0; i < 3; i++)
    [project addSubtitle: [VESubtitle subtitleWithStart: i * 3 end: i * 3 + 2
                                                   text: lines[i]]];
  for (NSUInteger i = 0; i < 3; i++)
    {
      NSError *error = nil;
      NSRect drawn = White(Read(VEReading(document, @"getPicture",
        @{ @"time": @(i * 3 + 1), @"width": @1280 }, &error)));
      NSRect said = [VEAgentReader placeOfSubtitle: lines[i]
                                           inFrame: NSMakeSize(1280, 720)];
      said = NSMakeRect(NSMinX(said) / 1280, NSMinY(said) / 720,
                        NSWidth(said) / 1280, NSHeight(said) / 720);
      PASS(fabs(NSMinX(drawn) - NSMinX(said)) < 0.05
           && fabs(NSMaxX(drawn) - NSMaxX(said)) < 0.05
           && fabs(NSMinY(drawn) - NSMinY(said)) < 0.03
           && fabs(NSMaxY(drawn) - NSMaxY(said)) < 0.03,
           "a subtitle is where it is said: drawn %s, said %s",
           [NSStringFromRect(drawn) UTF8String],
           [NSStringFromRect(said) UTF8String]);
    }
  VEReadingEnd(document);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  TestPlaces();
  VideoDocument *document = VEReadingDocument();
  VEProject *project = document.project;
  project.settings.width = 1280;
  project.settings.height = 720;
  VEMediaAsset *corners = VEReadingAsset(document, VETestCornersMP4(),
                                         VEMediaTypeVideo, 4.0, 320, 180);
  VEMediaAsset *ramp = VEReadingAsset(document, VETestRampMP4(),
                                      VEMediaTypeVideo, 4.0, 320, 180);
  VEClip *first = VEReadingClip(document, corners, VETrackKindMain, 0, 0, 4);
  VEReadingClip(document, ramp, VETrackKindMain, 0, 0, 4);
  VEReadingTitle(document, @"HELLO", 1.0, 2.0);
  VEEffect *blur = [[VEEffectCatalog freshEffectWithID: @"saturation"]
                     autorelease];
  [blur setNumber: 0.0 forParameterNamed: @"level"];
  [first.effects addObject: blur];
  [document.timelineController refreshAfterModelChange: nil];
  [document.timelineController setPlayheadTime: 0.5];
  [document.viewerController showTimelineAtTime: 0.5];

  NSError *error = nil;
  NSDictionary *picture = VEReading(document, @"getPicture",
                                    @{ @"time": @2 }, &error);
  printf("getPicture: %s %s\n", [VEAgentJSONString(picture) UTF8String],
         [[error localizedDescription] UTF8String] ?: "");
  NSBitmapImageRep *rep = Read(picture);
  PASS([rep pixelsWide] == 960 && [rep pixelsHigh] == 540
       && [picture[@"width"] isEqual: @960]
       && [picture[@"height"] isEqual: @540]
       && [picture[@"mimeType"] isEqual: @"image/png"],
       "a picture has the size that is said");
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  [engine setPreviewSize: NSMakeSize(960, 540)];
  [engine synchronizeWithProject: project error: NULL];
  double same = Difference(rep, VETestBitmapOf(
                                  [engine renderFrameAtTime: 2.0]));
  PASS(same < 0.5, "and shows what the viewer shows, difference %.3f", same);
  PASS(Difference(rep, VETestBitmapOf([engine renderFrameAtTime: 0.5])) > 0.5,
       "with the title");
  int color[3];
  Color(rep, 0.1, 0.1, color);
  PASS(abs(color[0] - color[1]) < 12 && abs(color[1] - color[2]) < 12,
       "and the effect");
  PASS([document.timelineController playheadTime] == 0.5
       && [document.viewerController position] == 0.5,
       "the playhead stays");
  PASS(VEReadingLongestPause() < 0.25, "the main thread was held for %.3f s",
       VEReadingLongestPause());

  [first.effects removeAllObjects];
  [document.timelineController refreshAfterModelChange: nil];
  NSDictionary *area = @{ @"x": @0.5, @"y": @0, @"width": @0.5,
                          @"height": @0.25 };
  picture = VEReading(document, @"getPicture",
    @{ @"time": @"00:00:00:12", @"area": area, @"width": @640 }, &error);
  rep = Read(picture);
  Color(rep, 0.8, 0.5, color);
  PASS([rep pixelsWide] == 640 && [rep pixelsHigh] == 180
       && color[1] > 90 && color[0] < 60 && color[2] < 60,
       "an area of the picture is cut out: %ldx%ld, %d %d %d",
       (long)[rep pixelsWide], (long)[rep pixelsHigh], color[0], color[1],
       color[2]);

  NSDictionary *sheet = VEReading(document, @"getContactSheet",
    @{ @"from": @4, @"to": @8, @"count": @5, @"width": @160 }, &error);
  printf("getContactSheet: %s, longest pause %.3f s\n",
         [VEAgentJSONString(sheet) UTF8String], VEReadingLongestPause());
  rep = Read(sheet);
  NSArray *places = sheet[@"pictures"];
  PASS([places count] == 5 && [places[0][@"number"] isEqual: @1]
       && [places[0][@"time"] isEqual: @4.4]
       && [places[4][@"time"] isEqual: @7.6]
       && [sheet[@"columns"] isEqual: @3]
       && [rep pixelsWide] == [sheet[@"width"] integerValue],
       "a sheet has the times of its pictures");
  int before[3], after[3];
  Color(rep, 0.17, 0.2, before);
  Color(rep, 0.83, 0.2, after);
  PASS(after[0] > before[0] + 40, "which are different: %d and %d",
       before[0], after[0]);
  int bright = 0;
  for (int x = 6; x < 100; x++)
    bright += [rep bitmapData][(6 + 90 + 3 + 7) * [rep bytesPerRow] + x * 3]
      > 200;
  PASS(bright > 5, "with something written under each");

  /* While the film plays. */
  [document.viewerController setMuted: YES];
  [document.viewerController togglePlayPause: nil];
  sheet = VEReading(document, @"getContactSheet", @{ @"count": @4 }, &error);
  PASS(sheet != nil && [document.viewerController isPlaying],
       "playback goes on meanwhile");
  [document.viewerController togglePlayPause: nil];

  PASS([VEReadingError(document, @"getPicture", @{ @"time": @8 }) code]
         == VEAgentErrorParameters
       && [VEReadingError(document, @"getPicture",
             @{ @"time": @1, @"width": @2000 }) code]
         == VEAgentErrorParameters
       && [VEReadingError(document, @"getPicture", @{ @"time": @1, @"area":
             @{ @"x": @0.6, @"y": @0, @"width": @0.5, @"height": @1 } }) code]
         == VEAgentErrorParameters
       && [VEReadingError(document, @"getPicture", @{ @"time": @1, @"area":
             @{ @"x": @0.6 } }) code] == VEAgentErrorParameters
       && [VEReadingError(document, @"getContactSheet",
             @{ @"from": @1, @"to": @1.1, @"count": @20 }) code]
         == VEAgentErrorParameters,
       "what lies outside of the film or the frame is refused");

  /* Stopped, and with the film gone. */
  NSDictionary *job = [VEAgentReader callMethod: @"getContactSheet"
    params: @{ @"count": @64 } document: document error: &error];
  [[VEAgentJobs sharedJobs] cancelJob: job[@"job"]];
  NSDate *late = [NSDate dateWithTimeIntervalSinceNow: 20.0];
  while ([[[VEAgentJobs sharedJobs] answerForJob: job[@"job"]][@"state"]
           isEqual: @"cancelling"] && [late timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.02]];
  PASS_EQUAL([[VEAgentJobs sharedJobs] answerForJob: job[@"job"]][@"state"],
             @"cancelled", "a sheet can be stopped");

  NSString *directory = [VEAgentPictures directory];
  struct stat status;
  PASS(stat([directory fileSystemRepresentation], &status) == 0
       && (status.st_mode & 0777) == 0700,
       "nobody else can look into the folder");
  job = [VEAgentReader callMethod: @"getContactSheet"
    params: @{ @"count": @64 } document: document error: &error];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.3]];
  PASS_EQUAL(job[@"state"], @"running", "in the middle of a sheet");
  [[NSNotificationCenter defaultCenter]
    postNotificationName: NSApplicationWillTerminateNotification
                  object: NSApp];
  PASS(stat([directory fileSystemRepresentation], &status) != 0,
       "the folder goes when the application ends");
  late = [NSDate dateWithTimeIntervalSinceNow: 0.5];
  while ([[[VEAgentJobs sharedJobs] answerForJob: job[@"job"]][@"state"]
           isEqual: @"running"] && [late timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.02]];
  PASS(![[[VEAgentJobs sharedJobs] answerForJob: job[@"job"]][@"state"]
           isEqual: @"running"],
       "and nothing is at work any more that would crash it");
  VEReadingEnd(document);
  [arp release];
  return 0;
}

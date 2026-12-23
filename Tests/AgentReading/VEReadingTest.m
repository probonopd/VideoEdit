/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <time.h>
#import "VEReadingTest.h"

#import "TimelineController.h"
#import "VEAgentJobs.h"
#import "VETestFixtures.h"
#import "VERecoveryStore.h"

#include <unistd.h>

static double longestPause = 0.0;

VideoDocument *VEReadingDocument(void)
{
  VideoDocument *document = [VideoDocument new];
  document.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [VETestFixtureDir() stringByAppendingPathComponent: @"recovery"]]
      autorelease];
  [document makeWindowControllers];
  [document showWindows];
  return document;
}

void VEReadingEnd(VideoDocument *document)
{
  [document close];
  [document release];
  VETestCleanupFixtures();
}

VEMediaAsset *VEReadingAsset(VideoDocument *document, NSString *path,
                             VEMediaType type, double length, int width,
                             int height)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = [path lastPathComponent];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = type;
  asset.durationSeconds = length;
  asset.width = width;
  asset.height = height;
  asset.hasAudio = type != VEMediaTypeImage;
  asset.framesPerSecond = type == VEMediaTypeVideo ? 25.0 : 0.0;
  [document.project addAsset: asset];
  return asset;
}

static VEClip *Place(VideoDocument *document, VEClip *clip, VETrackKind kind,
                     double start)
{
  VETimeline *timeline = document.project.timeline;
  if (kind == VETrackKindMain)
    [timeline appendClipsToMain: @[ clip ]];
  else
    {
      clip.timelineStart = start;
      [[timeline trackForKind: kind] addClip: clip];
    }
  [clip release];
  [document.timelineController refreshAfterModelChange: nil];
  return clip;
}

VEClip *VEReadingClip(VideoDocument *document, VEMediaAsset *asset,
                      VETrackKind kind, double start, double in, double out)
{
  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceIn = in;
  clip.sourceOut = out;
  return Place(document, clip, kind, start);
}

VEClip *VEReadingTitle(VideoDocument *document, NSString *text, double start,
                       double length)
{
  return Place(document,
               [VEClip titleClipWithText: text durationSeconds: length],
               VETrackKindTitles, start);
}

/* How long the main thread worked: other programs may take the processor
 * from it. Work it has waited for on another thread shows on the clock
 * only, and counts when it is far longer than the machine explains. */
typedef struct { double clock, thread; } Moment;

static Moment Now(void)
{
  struct timespec clock, thread;
  clock_gettime(CLOCK_MONOTONIC, &clock);
  clock_gettime(CLOCK_THREAD_CPUTIME_ID, &thread);
  return (Moment){ clock.tv_sec + clock.tv_nsec / 1e9,
                   thread.tv_sec + thread.tv_nsec / 1e9 };
}

static double HeldSince(Moment begin)
{
  Moment now = Now();
  return MAX(now.thread - begin.thread, (now.clock - begin.clock) / 8.0);
}

id VEReading(VideoDocument *document, NSString *method, NSDictionary *params,
             NSError **error)
{
  Moment begin = Now();
  id answer = [VEAgentReader callMethod: method params: params
                               document: document error: error];
  longestPause = HeldSince(begin);
  if (answer == nil)
    return nil;
  VEAgentJSONString(answer);
  NSString *job = [answer isKindOfClass: [NSDictionary class]]
    ? answer[@"job"] : nil;
  if (job == nil)
    return answer;
  while ([answer[@"state"] isEqualToString: @"running"])
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      /* One turn of the run loop, ended by this timer at the latest. */
      [NSTimer scheduledTimerWithTimeInterval: 0.01 target: [NSDate class]
        selector: @selector(date) userInfo: nil repeats: NO];
      begin = Now();
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
      longestPause = MAX(longestPause, HeldSince(begin));
      [pool release];
      answer = [[VEAgentJobs sharedJobs] answerForJob: job];
    }
  VEAgentJSONString(answer);
  if (answer[@"error"] != nil && error != NULL)
    *error = VEAgentError([answer[@"error"][@"code"] integerValue], @"%@",
                          answer[@"error"][@"message"]);
  return answer[@"result"];
}

NSError *VEReadingError(VideoDocument *document, NSString *method,
                        NSDictionary *params)
{
  NSError *error = nil;
  id answer = VEReading(document, method, params, &error);
  return answer == nil ? error : nil;
}

double VEReadingLongestPause(void)
{
  return longestPause;
}

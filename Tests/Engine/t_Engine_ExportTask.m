/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEExportTask end to end: exporting the 4s red/blue graph produces a
 * playable mp4 of matching duration with progress callbacks, and a
 * cancelled long export reports VEMediaEngineErrorCancelled. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "../../Engine/VEMediaEngine.h"
#import "../../Engine/VEExportTask.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEProject.h"
#import "VETestFixtures.h"

static VEProject *makeProject(int redClips)
{
  VEProjectSettings *settings = [VEProjectSettings defaultSettings];
  settings.fps = 25.0;
  settings.width = 640;
  settings.height = 360;

  VEProject *project = [VEProject new];
  project.settings = settings;

  VEMediaAsset *red = [VEMediaAsset new];
  red.name = @"red";
  red.fileURL = [NSURL fileURLWithPath: VETestRedMP4()];
  VEMediaAsset *blue = [VEMediaAsset new];
  blue.name = @"blue";
  blue.fileURL = [NSURL fileURLWithPath: VETestBlueMP4()];
  VEMediaAsset *music = [VEMediaAsset new];
  music.name = @"sine";
  music.fileURL = [NSURL fileURLWithPath: VETestWAV()];
  [project addAsset: red];
  [project addAsset: blue];
  [project addAsset: music];

  NSMutableArray<VEClip *> *clips =
    [NSMutableArray arrayWithCapacity: (NSUInteger) (redClips + 1)];
  VEClip *first = [VEClip clipWithAssetID: red.uniqueID];
  first.sourceIn = 0.0;
  first.sourceOut = 2.0;
  [clips addObject: first];
  for (int i = 0; i < redClips; i++)
    {
      VEClip *c = [VEClip clipWithAssetID:
                              (i % 2 == 0 ? blue.uniqueID : red.uniqueID)];
      c.sourceIn = 0.0;
      c.sourceOut = 2.0;
      [clips addObject: c];
    }
  [project.timeline appendClipsToMain: clips];

  /* Real audio payload on the music track: flat-color video alone cannot
   * reach a 10KB output no matter the requested bitrate. */
  VEClip *musicClip = [VEClip clipWithAssetID: music.uniqueID];
  musicClip.sourceIn = 0.0;
  musicClip.sourceOut = 2.0;
  [[project.timeline trackForKind: VETrackKindMusic] addClip: musicClip];

  return project;
}

/* Pumps the main run loop until the block turns YES or seconds elapse. */
static void pumpUntil(BOOL (^condition)(void), double maxSeconds)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: maxSeconds];
  while (!condition())
    {
      if ([deadline timeIntervalSinceNow] <= 0.0)
        return;
      [[NSRunLoop mainRunLoop]
           runMode: NSDefaultRunLoopMode
          beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
}

static NSString *ffprobeDurationSeconds(NSString *path)
{
  NSString *command =
    [NSString stringWithFormat:
          @"ffprobe -v error -show_entries format=duration "
          @"-of default=noprint_wrappers=1:nokey=1 \"%@\"", path];
  FILE *pipe = popen(command.UTF8String, "r");
  if (!pipe)
    return nil;
  char buf[128] = {0};
  fgets(buf, sizeof(buf), pipe);
  int status = pclose(pipe);
  if (status == -1 || !WIFEXITED(status) || WEXITSTATUS(status) != 0)
    return nil;
  NSString *raw = @(buf);
  return [raw stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *outDir = VETestFixtureDir();

  /* --- successful export of the 4s project --- */
  {
    VEMLTEngine *engine = [VEMLTEngine new];
    NSError *error = nil;
    PASS([engine synchronizeWithProject: makeProject(1) error: &error]
         == YES,
         "%s (%s)", "4s project synchronizes",
         error ? error.localizedDescription.UTF8String : "-");
    NSString *xml = engine.mltXMLString;
    PASS(xml.length > 0, "%s", "graph serializes for export");

    NSString *outPath = [outDir stringByAppendingPathComponent:
                                    @"export-out.mp4"];
    [[NSFileManager defaultManager] removeItemAtPath: outPath error: nil];

    __block NSError *doneError = nil;
    __block BOOL done = NO;
    __block double lastProgress = -1.0;
    __block double lastElapsed = -1.0;

    VEExportTask *task =
      [[VEExportTask alloc] initWithXMLString: xml
                                    outputURL: [NSURL fileURLWithPath: outPath]
                                     settings:
                          @{ VEExportWidthKey: @640,
                             VEExportHeightKey: @360,
                             VEExportFPSKey: @25,
                             VEExportVideoBitrateKey: @"2M",
                             VEExportAudioBitrateKey: @"192k" }];
    task.progressHandler =
      ^(double progress, double elapsed) {
        if (progress > lastProgress)
          lastProgress = progress;
        if (elapsed > lastElapsed)
          lastElapsed = elapsed;
      };
    task.completionHandler =
      ^(NSURL *outputURL, NSError *completionErr) {
        doneError = completionErr;
        done = YES;
      };
    [task start];
    pumpUntil(^{ return done; }, 55.0);

    PASS(done == YES, "%s", "export completion fires within timeout");
    PASS(doneError == nil,
         "%s (%s)", "export completes without error",
         doneError ? doneError.localizedDescription.UTF8String : "-");

    NSDictionary *attrs =
      [[NSFileManager defaultManager]
           attributesOfItemAtPath: outPath error: nil];
    unsigned long long size =
      attrs ? attrs.fileSize : (unsigned long long) 0;
    PASS(size > 10240, "%s (%llu bytes)",
         "output file exists and exceeds 10KB", size);

    NSString *durationText = ffprobeDurationSeconds(outPath);
    PASS(durationText != nil, "%s", "ffprobe reads the output");
    double duration = durationText ? durationText.doubleValue : -1.0;
    PASS(duration > 3.5 && duration < 4.5,
         "%s (got %.3f)", "ffprobe duration is about four seconds",
         duration);

    PASS(lastProgress > 0.9 && lastProgress <= 1.0,
         "%s (last %.2f)", "progress callbacks reach the end",
         lastProgress);
    PASS(lastElapsed > 0.0,
         "%s (%.2f)", "elapsed seconds reported alongside progress",
         lastElapsed);
  }

  /* --- cancel path on a long export --- */
  {
    VEMLTEngine *engine = [VEMLTEngine new];
    NSError *error = nil;
    /* 11 clips x 2s = 22s timeline; far from finished when cancelled. */
    PASS([engine synchronizeWithProject: makeProject(10) error: &error]
         == YES,
         "%s", "long project synchronizes");
    NSString *xml = engine.mltXMLString;
    PASS(xml.length > 0, "%s", "long graph serializes");

    NSString *outPath = [outDir stringByAppendingPathComponent:
                                    @"export-cancelled.mp4"];
    [[NSFileManager defaultManager] removeItemAtPath: outPath error: nil];

    __block NSInteger completions = 0;
    __block NSError *doneError = nil;
    __block BOOL done = NO;

    VEExportTask *task =
      [[VEExportTask alloc] initWithXMLString: xml
                                    outputURL: [NSURL fileURLWithPath: outPath]
                                     settings: @{ }];
    task.completionHandler =
      ^(NSURL *outputURL, NSError *completionErr) {
        completions++;
        doneError = completionErr;
        done = YES;
      };
    [task start];
    pumpUntil(^{ return NO; }, 1.0);   /* let it encode for one second */
    [task cancel];
    pumpUntil(^{ return done; }, 30.0);

    PASS(done == YES, "%s", "cancelled export still completes callback");
    PASS(completions == 1, "%s (%ld)",
         "completion fires exactly once", (long) completions);
    PASS(doneError != nil, "%s", "cancel produces an error");
    PASS(doneError != nil
         && doneError.code == VEMediaEngineErrorCancelled,
         "%s (code %ld)", "cancel error code is VEMediaEngineErrorCancelled",
         doneError ? (long) doneError.code : -1L);
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

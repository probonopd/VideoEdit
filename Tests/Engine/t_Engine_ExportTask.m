/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* VEExportTask end to end: exporting the 4s red/blue graph produces a
 * playable mp4 of matching duration with progress callbacks, a
 * cancelled long export reports VEMediaEngineErrorCancelled, and a launch
 * without melt on PATH still completes once with
 * VEMediaEngineErrorServiceUnavailable. */

#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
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
    {
      fprintf(stderr, "ffprobe was not started: %s\n", strerror(errno));
      return nil;
    }
  char buf[128] = {0};
  while (fgets(buf, sizeof(buf), pipe) == NULL && ferror(pipe)
         && errno == EINTR)
    clearerr(pipe);
  int readError = ferror(pipe) ? errno : 0;
  int status = pclose(pipe);
  /* NSTask collects every child that ends, so the status of this one can be
   * gone (-1); what it printed tells whether it worked. */
  if (buf[0] == '\0'
      || (status != -1 && (!WIFEXITED(status) || WEXITSTATUS(status) != 0)))
    {
      fprintf(stderr, "ffprobe said \"%s\", status 0x%x, read error %d\n",
              buf, status, readError);
      return nil;
    }
  NSString *raw = @(buf);
  return [raw stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* Runs one export to completion. Returns the reported error (nil on
 * success) owned by the current autorelease pool; *completed tells a
 * timeout apart from success. */
static NSError *runExport(NSString *xml, NSString *outPath,
                          NSDictionary *settings, BOOL *completed)
{
  __block NSError *doneError = nil;
  __block BOOL done = NO;

  [[NSFileManager defaultManager] removeItemAtPath: outPath error: nil];
  VEExportTask *task =
    [[VEExportTask alloc] initWithXMLString: xml
                                  outputURL: [NSURL fileURLWithPath: outPath]
                                   settings: settings];
  task.completionHandler =
    ^(NSURL *outputURL, NSError *completionErr) {
      [doneError release];
      doneError = [completionErr retain];
      done = YES;
    };
  [task start];
  pumpUntil(^{ return done; }, 55.0);
  [task release];

  *completed = done;
  return [doneError autorelease];
}

/* Puts a fake melt and nvidia-smi first in PATH so encoder selection is
 * deterministic whatever GPU the host has. The fake melt logs each call
 * and rewrites or rejects hardware encoder arguments per caseBody (a
 * shell case body matched against each argument) before running the
 * real melt. Returns the previous PATH for restoring. */
/* An export must leave alone what others open: it closed its pipes twice, and
 * the second time the number could belong to a project that was being saved.
 * Somebody opens files here all the time while films are exported. */
@interface VEFileOpener : NSObject
{
@public
  int files[600];
  volatile int count;
  volatile BOOL stop;
  volatile BOOL ended;
}
@end

@implementation VEFileOpener
- (void)run
{
  while (!stop && count < 600)
    {
      files[count] = open("/dev/null", O_RDONLY | O_CLOEXEC);
      count++;
      usleep(5000);
    }
  ended = YES;
}
@end

static NSError *exportWhileFilesOpen(NSString *xml, NSString *outPath,
                                     NSDictionary *settings, BOOL *completed)
{
  VEFileOpener *opener = [[VEFileOpener new] autorelease];
  [NSThread detachNewThreadSelector: @selector(run) toTarget: opener
                         withObject: nil];
  NSError *error = runExport(xml, outPath, settings, completed);
  pumpUntil(^{ return NO; }, 0.3);
  opener->stop = YES;
  pumpUntil(^{ return (BOOL)opener->ended; }, 5.0);
  /* A number that comes twice was closed in between by somebody else. */
  int lost = 0;
  NSMutableSet *numbers = [NSMutableSet set];
  for (int i = 0; i < opener->count; i++)
    if ([numbers containsObject: @(opener->files[i])]
        || fcntl(opener->files[i], F_GETFD) == -1)
      lost++;
    else
      [numbers addObject: @(opener->files[i])];
  for (NSNumber *number in numbers)
    close([number intValue]);
  PASS(opener->count > 10 && lost == 0,
       "an export closes no file that others opened (%d of %d lost)", lost,
       opener->count);
  return error;
}

static NSString *installFakeTools(NSString *dir, NSString *realMelt,
                                  NSString *logPath, NSString *caseBody)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *bin = [dir stringByAppendingPathComponent: @"fakebin"];
  [fm removeItemAtPath: bin error: nil];
  [fm createDirectoryAtPath: bin
      withIntermediateDirectories: YES
                       attributes: nil
                            error: nil];
  [fm removeItemAtPath: logPath error: nil];

  NSString *melt =
    [NSString stringWithFormat:
          @"#!/bin/sh\n"
          @"printf '%%s LIBVA_DRIVER_NAME=%%s\\n' \"$*\" "
          @"\"$LIBVA_DRIVER_NAME\" >> '%@'\n"
          @"for a; do\n"
          @"  shift\n"
          @"  case \"$a\" in %@ esac\n"
          @"  set -- \"$@\" \"$a\"\n"
          @"done\n"
          @"exec '%@' \"$@\"\n", logPath, caseBody, realMelt];
  NSDictionary *exec = @{ NSFilePosixPermissions: @0755 };
  [fm createFileAtPath: [bin stringByAppendingPathComponent: @"melt"]
              contents: [melt dataUsingEncoding: NSUTF8StringEncoding]
            attributes: exec];
  [fm createFileAtPath: [bin stringByAppendingPathComponent: @"nvidia-smi"]
              contents: [@"#!/bin/sh\nexit 0\n"
                            dataUsingEncoding: NSUTF8StringEncoding]
            attributes: exec];

  NSString *oldPath = @(getenv("PATH") ?: "");
  setenv("PATH",
         [NSString stringWithFormat: @"%@:%@", bin, oldPath].UTF8String, 1);
  return oldPath;
}

static NSArray<NSString *> *loggedMeltCalls(NSString *logPath)
{
  NSString *log = [NSString stringWithContentsOfFile: logPath
                                            encoding: NSUTF8StringEncoding
                                               error: nil];
  NSMutableArray *calls = [NSMutableArray array];
  for (NSString *line in [log componentsSeparatedByString: @"\n"])
    if (line.length)
      [calls addObject: line];
  return calls;
}

/* The export proper renders the graph file; encoder probes do not. */
static NSString *loggedExportCall(NSArray<NSString *> *calls)
{
  for (NSString *call in [calls reverseObjectEnumerator])
    if ([call rangeOfString: @"graph.xml"].location != NSNotFound)
      return call;
  return nil;
}

static BOOL loggedProbeUsed(NSArray<NSString *> *calls, NSString *encoder)
{
  NSString *arg = [@"vcodec=" stringByAppendingString: encoder];
  for (NSString *call in calls)
    if ([call rangeOfString: @"graph.xml"].location == NSNotFound
        && [call rangeOfString: arg].location != NSNotFound)
      return YES;
  return NO;
}

static BOOL contains(NSString *haystack, NSString *needle)
{
  return haystack && [haystack rangeOfString: needle].location != NSNotFound;
}

@interface VEExportTask (Patience)
+ (void)setPatience:(NSTimeInterval)seconds;
@end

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
                             VEExportVideoBitrateKey: @2000,
                             VEExportAudioBitrateKey: @192 }];
    task.progressHandler =
      ^(double progress, double elapsed) {
        if (progress > lastProgress)
          lastProgress = progress;
        if (elapsed > lastElapsed)
          lastElapsed = elapsed;
      };
    /* The task drops its reference to the error as soon as the handler
     * returns, so the test must own what it inspects afterwards. */
    task.completionHandler =
      ^(NSURL *outputURL, NSError *completionErr) {
        [doneError release];
        doneError = [completionErr retain];
        done = YES;
      };
    [task start];
    pumpUntil(^{ return done; }, 55.0);

    PASS(done == YES, "%s", "export completion fires within timeout");
    PASS(doneError == nil,
         "%s (%s)", "export completes without error",
         doneError ? doneError.localizedDescription.UTF8String : "-");
    [doneError release];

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
        [doneError release];
        doneError = [completionErr retain];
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
    [doneError release];
  }

  /* --- hardware encoder selection --- */
  {
    VEMLTEngine *engine = [VEMLTEngine new];
    NSError *error = nil;
    PASS([engine synchronizeWithProject: makeProject(0) error: &error]
         == YES,
         "%s", "2s project synchronizes");
    NSString *xml = engine.mltXMLString;
    NSString *realMelt = [VEExportTask pathOfExecutable: @"melt"];
    NSString *logPath = [outDir stringByAppendingPathComponent: @"melt.log"];
    NSString *outPath = [outDir stringByAppendingPathComponent:
                                    @"export-gpu.mp4"];
    BOOL libvaPreset = getenv("LIBVA_DRIVER_NAME") != NULL;
    BOOL completed = NO;

    /* Auto with no usable hardware encoder: both hardware probes fail,
     * the export itself runs on the software encoder. */
    NSString *oldPath =
      installFakeTools(outDir, realMelt, logPath,
                       @"vcodec=*_nvenc|vcodec=*_vaapi) exit 1 ;;");
    NSDictionary *autoH264 =
      @{ VEExportWidthKey: @640, VEExportHeightKey: @360,
         VEExportFPSKey: @25, VEExportCodecKey: @(VEExportCodecH264),
         VEExportGpuTypeKey: @(VEExportGpuTypeAuto),
         VEExportVideoBitrateKey: @2000, VEExportAudioBitrateKey: @192 };
    NSError *autoError = runExport(xml, outPath, autoH264, &completed);
    NSArray *calls = loggedMeltCalls(logPath);
    NSString *exportCall = loggedExportCall(calls);
    PASS(completed && autoError == nil,
         "%s (%s)", "auto export without usable hardware succeeds",
         autoError ? autoError.localizedDescription.UTF8String : "-");
    PASS(loggedProbeUsed(calls, @"h264_nvenc"),
         "%s", "auto probes the hardware encoder before using it");
    PASS(contains(exportCall, @"vcodec=libx264"),
         "%s (%s)", "auto falls back to libx264 when no probe succeeds",
         exportCall ? exportCall.UTF8String : "-");
    PASS(!contains(exportCall, @"preset=p4")
         && !contains(exportCall, @"low_power"),
         "%s", "software export carries no hardware encoder options");
    if (!libvaPreset)
      PASS(!contains(exportCall, @"LIBVA_DRIVER_NAME=i"),
           "%s", "melt runs without a forced VA-API driver");
    setenv("PATH", oldPath.UTF8String, 1);

    /* Auto with a working NVENC: the export uses the hardware variant of
     * the requested codec. */
    oldPath =
      installFakeTools(outDir, realMelt, logPath,
                       @"vcodec=*_nvenc) a=vcodec=libx264 ;; "
                       @"preset=p4|vtag=*) continue ;; "
                       @"vcodec=*_vaapi) exit 1 ;;");
    NSMutableDictionary *autoH265 = [[autoH264 mutableCopy] autorelease];
    autoH265[VEExportCodecKey] = @(VEExportCodecH265);
    NSError *hwError = runExport(xml, outPath, autoH265, &completed);
    exportCall = loggedExportCall(loggedMeltCalls(logPath));
    PASS(completed && hwError == nil,
         "%s (%s)", "auto export with a working hardware encoder succeeds",
         hwError ? hwError.localizedDescription.UTF8String : "-");
    PASS(contains(exportCall, @"vcodec=hevc_nvenc"),
         "%s (%s)", "auto picks the hardware encoder of the chosen codec",
         exportCall ? exportCall.UTF8String : "-");
    setenv("PATH", oldPath.UTF8String, 1);

    /* An explicitly chosen hardware encoder that cannot encode these
     * settings is reported instead of crashing melt mid-export. */
    oldPath =
      installFakeTools(outDir, realMelt, logPath,
                       @"vcodec=*_nvenc|vcodec=*_vaapi) exit 1 ;;");
    NSMutableDictionary *vaapi = [[autoH264 mutableCopy] autorelease];
    vaapi[VEExportGpuTypeKey] = @(VEExportGpuTypeVAAPI);
    NSError *vaapiError = runExport(xml, outPath, vaapi, &completed);
    calls = loggedMeltCalls(logPath);
    PASS(completed && vaapiError != nil
         && vaapiError.code == VEMediaEngineErrorServiceUnavailable,
         "%s (code %ld)",
         "unusable explicit VAAPI reports VEMediaEngineErrorServiceUnavailable",
         vaapiError ? (long) vaapiError.code : -1L);
    PASS(contains(vaapiError.localizedDescription, @"h264_vaapi"),
         "%s (%s)", "the error names the rejected encoder",
         vaapiError ? vaapiError.localizedDescription.UTF8String : "-");
    PASS(loggedExportCall(calls) == nil
         && ![[NSFileManager defaultManager] fileExistsAtPath: outPath],
         "%s", "no export runs after the explicit encoder is rejected");
    setenv("PATH", oldPath.UTF8String, 1);

    [engine release];
  }

  /* --- a renderer that wrote nothing and says that all is well --- */
  {
    VEMLTEngine *engine = [VEMLTEngine new];
    [engine synchronizeWithProject: makeProject(0) error: NULL];
    NSString *xml = engine.mltXMLString;
    NSString *realMelt = [VEExportTask pathOfExecutable: @"melt"];
    NSString *logPath = [outDir stringByAppendingPathComponent: @"melt.log"];
    NSString *count = [outDir stringByAppendingPathComponent: @"empty-runs"];
    NSString *outPath = [outDir stringByAppendingPathComponent: @"again.mp4"];
    NSDictionary *settings =
      @{ VEExportWidthKey: @640, VEExportHeightKey: @360,
         VEExportFPSKey: @25, VEExportVideoBitrateKey: @2000 };
    BOOL completed = NO;
    for (NSNumber *empty in @[ @2, @1000 ])
      {
        [[NSFileManager defaultManager] removeItemAtPath: count error: NULL];
        NSString *oldPath = installFakeTools(outDir, realMelt, logPath,
          [NSString stringWithFormat:
            @"avformat:*again.mp4) echo >> '%@'; "
            @"if [ $(wc -l < '%@') -le %@ ]; then : > \"${a#avformat:}\"; "
            @"exit 0; fi ;;", count, count, empty]);
        NSError *error = [empty intValue] == 2
          ? exportWhileFilesOpen(xml, outPath, settings, &completed)
          : runExport(xml, outPath, settings, &completed);
        setenv("PATH", oldPath.UTF8String, 1);
        if ([empty intValue] == 2)
          {
          NSString *length = ffprobeDurationSeconds(outPath);
          PASS(completed && error == nil
               && fabs([length doubleValue] - 2.0) < 0.2,
               "an export that wrote nothing is started again "
               "(completed %d, %s, %s s)", completed,
               error ? error.localizedDescription.UTF8String : "-",
               length.UTF8String ?: "no length");
          }
        else
          {
          PASS(completed && error != nil
               && error.code == VEMediaEngineErrorRenderFailed,
               "and is an error when nothing ever comes (%s)",
               error ? error.localizedDescription.UTF8String : "-");
          }
      }
    [engine release];
  }

  /* --- a renderer that never begins and never ends --- */
  {
    VEMLTEngine *engine = [VEMLTEngine new];
    [engine synchronizeWithProject: makeProject(0) error: NULL];
    NSString *xml = engine.mltXMLString;
    NSString *realMelt = [VEExportTask pathOfExecutable: @"melt"];
    NSString *logPath = [outDir stringByAppendingPathComponent: @"melt.log"];
    NSString *outPath = [outDir stringByAppendingPathComponent: @"hung.mp4"];
    NSString *mark = [outDir stringByAppendingPathComponent: @"hung-"];
    NSDictionary *settings =
      @{ VEExportWidthKey: @640, VEExportHeightKey: @360,
         VEExportFPSKey: @25, VEExportVideoBitrateKey: @2000 };
    BOOL completed = NO;
    [VEExportTask setPatience: 2.0];
    NSString *oldPath = installFakeTools(outDir, realMelt, logPath,
      [NSString stringWithFormat:
        @"avformat:*) k=film; case \"$a\" in *probe) k=probe ;; esac; "
        @"if mkdir '%@'$k 2>/dev/null; then : > \"${a#avformat:}\"; "
        @"exec sleep 600; fi ;;", mark]);
    NSError *error = runExport(xml, outPath, settings, &completed);
    setenv("PATH", oldPath.UTF8String, 1);
    PASS(completed && error == nil
         && fabs([ffprobeDurationSeconds(outPath) doubleValue] - 2.0) < 0.2
         && [loggedMeltCalls(logPath) count] == 4,
         "an export that never begins is started again, and so is the trial "
         "of its encoder (%s, %s s, %lu runs)",
         error ? error.localizedDescription.UTF8String : "-",
         ffprobeDurationSeconds(outPath).UTF8String,
         (unsigned long)[loggedMeltCalls(logPath) count]);

    /* It may be silent for long once it has begun, for example while it
     * moves the index of a large file to the front. */
    oldPath = installFakeTools(outDir, realMelt, logPath,
      @"avformat:*hung.mp4) echo 'Current Frame: 3, percentage: 6' >&2; "
      @"sleep 5 ;;");
    error = runExport(xml, outPath, settings, &completed);
    setenv("PATH", oldPath.UTF8String, 1);
    PASS(completed && error == nil && [loggedMeltCalls(logPath) count] == 2,
         "one that has begun is left alone (%s, %lu runs)",
         error ? error.localizedDescription.UTF8String : "-",
         (unsigned long)[loggedMeltCalls(logPath) count]);

    /* One that takes long to its first frame, but works on it. */
    [VEExportTask setPatience: 4.0];
    oldPath = installFakeTools(outDir, realMelt, logPath,
      @"avformat:*hung.mp4) i=0; while [ $i -lt 12000000 ]; do "
      @"i=$((i+1)); done ;;");
    error = runExport(xml, outPath, settings, &completed);
    setenv("PATH", oldPath.UTF8String, 1);
    PASS(completed && error == nil && [loggedMeltCalls(logPath) count] == 2,
         "and so is one that calculates (%s, %lu runs)",
         error ? error.localizedDescription.UTF8String : "-",
         (unsigned long)[loggedMeltCalls(logPath) count]);

    /* One that always waits long, as for a slow disk, is given the time. */
    [VEExportTask setPatience: 0.2];
    oldPath = installFakeTools(outDir, realMelt, logPath,
      @"avformat:*hung.mp4) sleep 5 ;;");
    error = runExport(xml, outPath, settings, &completed);
    setenv("PATH", oldPath.UTF8String, 1);
    PASS(completed && error == nil
         && fabs([ffprobeDurationSeconds(outPath) doubleValue] - 2.0) < 0.2,
         "one that begins late every time writes the film (%s, %lu runs)",
         error ? error.localizedDescription.UTF8String : "-",
         (unsigned long)[loggedMeltCalls(logPath) count]);
    [VEExportTask setPatience: 15.0];
    [engine release];
  }

  /* --- launch failure when melt is not on PATH --- */
  {
    NSString *outPath = [outDir stringByAppendingPathComponent:
                                    @"export-no-melt.mp4"];
    const char *savedPath = getenv("PATH");
    NSString *restorePath = savedPath ? @(savedPath) : nil;
    /* An empty directory on PATH makes the lookup fail deterministically
     * without touching the real melt installation. */
    NSString *emptyDir = [outDir stringByAppendingPathComponent:
                                     [NSString stringWithFormat:
                                                   @"no-melt-%d", getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath: emptyDir
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: nil];
    setenv("PATH", emptyDir.fileSystemRepresentation, 1);

    __block NSInteger completions = 0;
    __block NSInteger doneCode = 0;
    __block NSString *doneDomain = nil;

    VEExportTask *task =
      [[VEExportTask alloc] initWithXMLString: @"<mlt/>"
                                    outputURL: [NSURL fileURLWithPath: outPath]
                                     settings: @{ }];
    task.completionHandler =
      ^(NSURL *outputURL, NSError *completionErr) {
        completions++;
        doneCode = completionErr ? completionErr.code : 0;
        [doneDomain release];
        doneDomain = [completionErr.domain copy];
      };
    [task start];
    /* Keep pumping after the first delivery so a duplicate would show. */
    pumpUntil(^{ return NO; }, 1.0);

    if (restorePath)
      setenv("PATH", restorePath.UTF8String, 1);
    else
      unsetenv("PATH");
    [[NSFileManager defaultManager] removeItemAtPath: emptyDir error: nil];

    PASS(completions == 1, "%s (%ld)",
         "missing melt still fires completion exactly once",
         (long) completions);
    PASS([doneDomain isEqualToString: VEMediaEngineErrorDomain],
         "%s", "missing melt error is in the media engine domain");
    PASS(doneCode == VEMediaEngineErrorServiceUnavailable,
         "%s (code %ld)",
         "missing melt reports VEMediaEngineErrorServiceUnavailable",
         (long) doneCode);
    PASS(task.isRunning == NO, "%s",
         "failed launch no longer reports running");
    [doneDomain release];
    [task release];
  }

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

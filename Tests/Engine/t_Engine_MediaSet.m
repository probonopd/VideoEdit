/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The media people bring along, each read, shown in the viewer and
 * exported, and compared with what is in the file: phone videos held
 * upright, varying frame rates, 10 bit, HEVC, mono, surround sound, no
 * sound, 44.1 kHz, huge photos, photos with a rotation flag, files that
 * were cut off, and awkward names.
 */

#import <AppKit/AppKit.h>

#import <GNUstepBase/NSString+GNUstepBase.h>
#import "Testing.h"
#import "../../Engine/VEExportTask.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEClip.h"
#import "../../Model/VEMediaAsset.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#import "VEProbeWorker.h"
#import "VEThumbnailer.h"
#import "VEWaveformStore.h"
#import "VETestFixtures.h"
#import "VETestMeasure.h"

enum { kWidth = 320, kHeight = 180 };

static NSString *path(NSString *name)
{
  return [[VETestFixtureDir() stringByAppendingPathComponent: @"media"]
           stringByAppendingPathComponent: name];
}

/* Makes a file with ffmpeg; the arguments are words. */
static void make(NSString *name, NSString *words, NSString *input)
{
  NSMutableArray *arguments = [NSMutableArray arrayWithArray:
    @[ @"ffmpeg", @"-nostdin", @"-v", @"error", @"-y" ]];
  for (NSString *word in [words componentsSeparatedByString: @" "])
    [arguments addObject: [word isEqualToString: @"INPUT"] ? path(input)
                                                           : word];
  [arguments addObject: path(name)];
  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = @"/usr/bin/env";
  task.arguments = arguments;
  [task launch];
  [task waitUntilExit];
  if ([task terminationStatus] != 0)
    {
      fprintf(stderr, "FATAL: ffmpeg failed for %s\n", [name UTF8String]);
      exit(2);
    }
}

/* A JPEG that says how it is to be turned (EXIF orientation). */
static void turnPhoto(NSString *from, NSString *to, int orientation)
{
  unsigned char exif[] = {
    0xff, 0xe1, 0x00, 0x22, 'E', 'x', 'i', 'f', 0, 0,
    'I', 'I', '*', 0, 8, 0, 0, 0, 1, 0,
    0x12, 0x01, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0 };
  exif[28] = (unsigned char)orientation;
  NSMutableData *data = [NSMutableData dataWithContentsOfFile: path(from)];
  [data replaceBytesInRange: NSMakeRange(2, 0) withBytes: exif
                     length: sizeof(exif)];
  [data writeToFile: path(to) atomically: YES];
}

static VEMediaAsset *assetNamed(NSString *name, NSError **error)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path(name)];
  VEProbeWorker *worker = [[VEProbeWorker new] autorelease];
  return [worker probeAsset: asset error: error] ? asset : nil;
}

static VEProject *filmOf(VEMediaAsset *asset, double from, double seconds)
{
  VEProject *project = [[VEProject new] autorelease];
  project.settings = [VEProjectSettings defaultSettings];
  project.settings.fps = 25.0;
  project.settings.width = kWidth;
  project.settings.height = kHeight;
  [project addAsset: asset];
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = from;
  clip.sourceOut = from + seconds;
  [project.timeline appendClipsToMain: @[ clip ]];
  return project;
}

/* The whole picture of the file, upright, in the middle of black. */
static NSData *sourcePicture(NSString *name, double time)
{
  NSString *file = [VETestFixtureDir()
                     stringByAppendingPathComponent: @"source.rgb"];
  NSString *filter = [NSString stringWithFormat:
    @"scale=%d:%d:force_original_aspect_ratio=decrease:flags=area,"
    @"pad=%d:%d:-1:-1", kWidth, kHeight, kWidth, kHeight];
  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = @"/usr/bin/env";
  NSMutableArray *arguments = [NSMutableArray arrayWithArray:
    @[ @"ffmpeg", @"-nostdin", @"-v", @"error", @"-y" ]];
  if (time > 0.0)
    [arguments addObjectsFromArray:
      @[ @"-ss", [NSString stringWithFormat: @"%.3f", time] ]];
  [arguments addObjectsFromArray: @[ @"-i", path(name), @"-frames:v", @"1",
    @"-vf", filter, @"-pix_fmt", @"rgb24", @"-f", @"rawvideo", file ]];
  task.arguments = arguments;
  [task launch];
  [task waitUntilExit];
  return [NSData dataWithContentsOfFile: file];
}

static NSSize thumbnailSize(VEMediaAsset *asset)
{
  VEThumbnailer *thumbnailer = [[VEThumbnailer new] autorelease];
  if (![thumbnailer generateThumbnailForAsset: asset error: NULL])
    return NSZeroSize;
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:
    [NSData dataWithContentsOfFile: asset.thumbnailPath]];
  return NSMakeSize([rep pixelsWide], [rep pixelsHigh]);
}

/* The level of two tones in the sound, one second long. */
static void tones(VETestSound sound, double from, double *low, double *high)
{
  VETestSound part = VETestPartOfSound(sound, from, 0.4);
  *low = VETestLevelOfFrequency(part, 440.0);
  *high = VETestLevelOfFrequency(part, 1000.0);
  VETestFreeSound(part);
}

/* Reads, shows and exports a file. The tone of 440 Hz, and the one of 1000
 * in the centre of surround sound, are expected at these levels. */
static void check(NSString *name, double low, double high)
{
  const char *what = [name UTF8String];
  NSError *error = nil;
  VEMediaAsset *asset = assetNamed(name, &error);
  PASS(asset != nil, "%s can be read (%s)", what,
       error ? [[error localizedDescription] UTF8String] : "-");
  if (asset == nil)
    return;
  BOOL photo = asset.mediaType == VEMediaTypeImage;
  BOOL picture = asset.mediaType != VEMediaTypeAudio;
  PASS(asset.hasAudio == (low > 0.0), "%s: sound is seen where it is", what);
  if (picture)
    {
      NSSize size = thumbnailSize(asset);
      double shape = size.height > 0 ? size.width / size.height : 0.0;
      PASS(fabs(shape - (double)asset.width / asset.height) < 0.02,
           "%s: the thumbnail has the shape of the picture (%.0fx%.0f, "
           "%dx%d)", what, size.width, size.height, asset.width, asset.height);
    }

  VEProject *project = filmOf(asset, photo ? 0.0 : 0.4, 1.2);
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  PASS([engine synchronizeWithProject: project error: &error],
       "%s: goes into the film", what);
  NSString *file = VETestExport(project, @"set.mp4", nil, &error);
  PASS(file != nil, "%s: is exported (%s)", what,
       error ? [[error localizedDescription] UTF8String] : "-");
  if (file == nil)
    return;

  if (picture)
    for (int i = 0; i < 2; i++)
      {
        double time = i ? 0.96 : 0.16;
        NSData *source = sourcePicture(name, photo ? 0.0 : time + 0.39);
        double shown = VETestPictureDifference(source,
          VETestEnginePicture(engine, time + 0.004, kWidth, kHeight));
        double written = VETestPictureDifference(source,
          VETestFilePicture(file, time - 0.01, kWidth, kHeight));
        PASS(shown < 7.0 && written < 8.0,
             "%s: the picture at %.2f s is that of the file (viewer %.1f, "
             "export %.1f)", what, time, shown, written);
      }

  VETestSound heard = VETestEngineSound(engine, 0.0, 1.2, 0);
  VETestSound kept = VETestFileSound(file);
  double a, b, c, d;
  tones(heard, 0.5, &a, &b);
  tones(kept, 0.5, &c, &d);
  PASS(fabs(a - low) < 0.1 * low + 0.002 && fabs(b - high) < 0.1 * high + 0.002,
       "%s: the viewer plays its sound (%.3f and %.3f, not %.3f and %.3f)",
       what, a, b, low, high);
  PASS(fabs(c - low) < 0.1 * low + 0.002 && fabs(d - high) < 0.1 * high + 0.002,
       "%s: and so does the export (%.3f and %.3f)", what, c, d);
  VETestFreeSound(heard);
  VETestFreeSound(kept);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  /* As the application does. */
  GSPathHandling("unix");
  [NSApplication sharedApplication];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath: path(@"") withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  [VEWaveformStore setCacheBaseDirectory: path(@"Cache")];

  NSString *hd = @"-f lavfi -i testsrc2=s=1280x720:r=30:d=2.2 -f lavfi -i "
    @"aevalsrc=0.4*sin(880*PI*t)|0.4*sin(880*PI*t):s=48000:d=2.2 -vf "
    @"scale=out_color_matrix=bt709:out_range=tv,format=yuv420p "
    @"-colorspace bt709 -color_primaries bt709 -color_trc bt709 ";
  double tone = 0.4 / sqrt(2.0);
  make(@"wide.mp4", [hd stringByAppendingString:
    @"-c:v libx264 -preset ultrafast -crf 12 -c:a aac -b:a 192k"], nil);
  check(@"wide.mp4", tone, 0.0);
  make(@"upright.mp4", @"-display_rotation:v:0 90 -i INPUT -c copy",
       @"wide.mp4");
  check(@"upright.mp4", tone, 0.0);
  make(@"other way.mov", @"-display_rotation:v:0 -90 -i INPUT -c copy",
       @"wide.mp4");
  check(@"other way.mov", tone, 0.0);
  make(@"head down.mp4", @"-display_rotation:v:0 180 -i INPUT -c copy",
       @"wide.mp4");
  check(@"head down.mp4", tone, 0.0);
  make(@"varying.mp4", @"-i INPUT -vf select=not(mod(n\\,3))+lt(n\\,24) "
       @"-fps_mode vfr -c:v libx264 -preset ultrafast -crf 12 -c:a copy",
       @"wide.mp4");
  check(@"varying.mp4", tone, 0.0);
  make(@"tenbit.mp4", @"-i INPUT -c:v libx264 -preset ultrafast -crf 12 "
       @"-pix_fmt yuv420p10le -c:a copy", @"wide.mp4");
  check(@"tenbit.mp4", tone, 0.0);
  make(@"hevc.mov", @"-i INPUT -c:v libx265 -preset ultrafast -crf 12 "
       @"-x265-params log-level=none -pix_fmt yuv420p10le -tag:v hvc1 "
       @"-c:a copy", @"wide.mp4");
  check(@"hevc.mov", tone, 0.0);
  make(@"silent.mp4", @"-i INPUT -c copy -an", @"wide.mp4");
  check(@"silent.mp4", 0.0, 0.0);

  /* --- sound --- */
  make(@"mono.mp4", @"-i INPUT -c:v copy -af pan=mono|c0=c0 "
       @"-c:a aac -b:a 192k", @"wide.mp4");
  check(@"mono.mp4", tone, 0.0);
  make(@"mono 44.wav", @"-i INPUT -vn -af pan=mono|c0=c0 -ar 44100",
        @"wide.mp4");
  check(@"mono 44.wav", tone, 0.0);
  make(@"cd.mp3", @"-i INPUT -vn -ar 44100 -b:a 256k", @"wide.mp4");
  check(@"cd.mp3", tone, 0.0);
  /* Speech is in the centre of surround sound, music at the sides. */
  NSString *surround = @"-f lavfi -i aevalsrc=0.2*sin(880*PI*t)|"
    @"0.2*sin(880*PI*t)|0.2*sin(2000*PI*t)|0|0|0:s=48000:c=5.1:d=2.2 ";
  make(@"surround.wav", [surround stringByAppendingString:
    @"-c:a pcm_s16le"], nil);
  check(@"surround.wav", 0.2 / sqrt(2.0), 0.2 / 2.0);
  make(@"surround.mov", [surround stringByAppendingString:
    @"-i INPUT -map 1:v -map 0:a -c:v copy -c:a aac -b:a 384k"], @"wide.mp4");
  check(@"surround.mov", 0.2 / sqrt(2.0), 0.2 / 2.0);

  /* --- photos --- */
  make(@"photo.jpg", @"-f lavfi -i testsrc2=s=1200x900 -frames:v 1 -q:v 2",
       nil);
  turnPhoto(@"photo.jpg", @"photo on its side.jpg", 6);
  check(@"photo on its side.jpg", 0.0, 0.0);
  turnPhoto(@"photo.jpg", @"photo head down.jpg", 3);
  check(@"photo head down.jpg", 0.0, 0.0);
  make(@"huge.jpg", @"-f lavfi -i testsrc2=s=12000x9000 -frames:v 1 -q:v 3",
       nil);
  check(@"huge.jpg", 0.0, 0.0);

  /* --- names --- */
  NSArray *names = @[ @"Größe Übung é.mp4",
    @"100% & <more>; a|b, 'c' \"d\"=e?.mp4", @"-3:20 pm #1 [take].mp4",
    @"A:intro.mp4", @"back\\slash\\.mp4" ];
  for (NSString *name in names)
    {
      VEMediaAsset *named = [[VEMediaAsset new] autorelease];
      named.fileURL = [NSURL fileURLWithPath: path(name)];
      VEMediaAsset *saved =
        [[VEMediaAsset assetWithSerializedRepresentation:
           [named serializedRepresentation]] autorelease];
      PASS([[saved.fileURL path] isEqualToString: path(name)]
           && [[[saved.fileURL path] lastPathComponent] isEqualToString: name],
           "%s keeps its name in a project", [name UTF8String]);
      [fm copyItemAtPath: path(@"wide.mp4") toPath: path(name) error: NULL];
      check(name, tone, 0.0);
    }

  /* --- broken --- */
  make(@"front.mp4", @"-i INPUT -c copy -movflags +faststart", @"wide.mp4");
  NSData *whole = [NSData dataWithContentsOfFile: path(@"front.mp4")];
  [[whole subdataWithRange: NSMakeRange(0, [whole length] / 2)]
    writeToFile: path(@"half.mp4") atomically: YES];
  [[whole subdataWithRange: NSMakeRange(0, 9000)]
    writeToFile: path(@"stub.mp4") atomically: YES];
  PASS(assetNamed(@"stub.mp4", NULL) == nil,
       "a file with nothing but its beginning is refused");
  VEMediaAsset *half = assetNamed(@"half.mp4", NULL);
  PASS(half.durationSeconds >= 0.5 && half.durationSeconds < 2.0,
       "half a file is as long as what is there (%.2f s)",
       half.durationSeconds);

  VETestCleanupFixtures();
  [arp release];
  return 0;
}

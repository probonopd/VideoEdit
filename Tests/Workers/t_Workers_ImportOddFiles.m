/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What people really hand over: upright phone videos and photos, songs
 * with a cover, names with quotes and umlauts, files that were never
 * finished and files that are no media at all. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEImportQueue.h"
#import "VEProbeWorker.h"
#import "VEThumbnailer.h"
#import "VEWaveformStore.h"
#import "VETestFixtures.h"

static NSString *path(NSString *name)
{
  return [[WEFixtureDir() stringByAppendingPathComponent: @"odd"]
           stringByAppendingPathComponent: name];
}

static void ffmpeg(NSArray *arguments, NSString *name)
{
  NSTask *task = [[NSTask new] autorelease];
  task.launchPath = @"/usr/bin/env";
  task.arguments = [[@[ @"ffmpeg", @"-nostdin", @"-v", @"error", @"-y" ]
    arrayByAddingObjectsFromArray: arguments]
      arrayByAddingObject: path(name)];
  [task launch];
  [task waitUntilExit];
  if ([task terminationStatus] != 0)
    {
      fprintf(stderr, "FATAL: ffmpeg failed for %s\n", [name UTF8String]);
      exit(2);
    }
}

static NSArray *words(NSString *text)
{
  return [text componentsSeparatedByString: @" "];
}

/* A JPEG as a phone held upright writes it: the picture on its side and
 * EXIF orientation 6. */
static void writeUprightPhoto(NSString *from, NSString *to)
{
  static const unsigned char exif[] = {
    0xff, 0xe1, 0x00, 0x22, 'E', 'x', 'i', 'f', 0, 0,
    'I', 'I', '*', 0, 8, 0, 0, 0, 1, 0,
    0x12, 0x01, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0 };
  NSMutableData *data = [NSMutableData dataWithContentsOfFile: path(from)];
  [data replaceBytesInRange: NSMakeRange(2, 0)
                  withBytes: exif
                     length: sizeof(exif)];
  [data writeToFile: path(to) atomically: YES];
}

static VEMediaAsset *probed(NSString *name, NSError **error)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.fileURL = [NSURL fileURLWithPath: path(name)];
  VEProbeWorker *worker = [[VEProbeWorker new] autorelease];
  return [worker probeAsset: asset error: error] ? asset : nil;
}

static void spinUntil(BOOL *flag)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (!*flag && [deadline timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  [VEWaveformStore setCacheBaseDirectory:
    [WEFixtureDir() stringByAppendingPathComponent: @"OddCache"]];
  [fm createDirectoryAtPath: path(@"") withIntermediateDirectories: YES
                 attributes: nil error: NULL];

  NSString *turned = @"hochkant \u00c4 'a' \"b\" 100%.mp4";
  ffmpeg(words(@"-f lavfi -i testsrc=s=640x360:r=25:d=2 -c:v libx264 "
               @"-pix_fmt yuv420p"), @"wide.mp4");
  ffmpeg(@[ @"-display_rotation:v:0", @"90", @"-i", path(@"wide.mp4"),
            @"-c", @"copy" ], turned);
  ffmpeg(words(@"-f lavfi -i testsrc=s=400x300 -frames:v 1"), @"photo.jpg");
  writeUprightPhoto(@"photo.jpg", @"photo-upright.jpg");
  ffmpeg(@[ @"-f", @"lavfi", @"-i", @"sine=d=3", @"-i", path(@"photo.jpg"),
            @"-map", @"0", @"-map", @"1", @"-c:v", @"mjpeg",
            @"-disposition:v", @"attached_pic" ], @"song.mp3");
  ffmpeg(words(@"-f lavfi -i testsrc=s=320x240:r=15:d=2 -c:v mjpeg"),
         @"camera.avi");
  ffmpeg(words(@"-f lavfi -i testsrc=s=640x360:r=30:d=2 -vf "
               @"select=not(mod(n\\,3))+lt(n\\,20) -fps_mode vfr "
               @"-c:v libx264 -pix_fmt yuv420p"), @"varying.mp4");
  ffmpeg(words(@"-f lavfi -i testsrc=s=640x360:r=25:d=2 -c:v libx265 "
               @"-x265-params log-level=none -pix_fmt yuv420p10le"),
         @"tenbit.mov");
  ffmpeg(words(@"-f lavfi -i sine=d=2 -ac 6 -c:a ac3"), @"surround.mka");
  ffmpeg(words(@"-f lavfi -i testsrc=s=100x100 -frames:v 1"), @"pic.webp");
  [[NSData data] writeToFile: path(@"empty.mp4") atomically: YES];
  [[[NSData dataWithContentsOfFile: path(@"wide.mp4")]
     subdataWithRange: NSMakeRange(0, 9000)]
    writeToFile: path(@"cut.mp4") atomically: YES];
  [@"Just some words, no film.\n" writeToFile: path(@"notes.mp4")
     atomically: YES encoding: NSUTF8StringEncoding error: NULL];

  /* --- the right way round --- */
  VEMediaAsset *asset = probed(turned, NULL);
  PASS(asset != nil, "an upright video with an awkward name can be read");
  PASS(asset.width == 360 && asset.height == 640,
       "and is taller than wide (%d x %d)", asset.width, asset.height);
  VEThumbnailer *thumbnailer = [[VEThumbnailer new] autorelease];
  PASS([thumbnailer generateThumbnailForAsset: asset error: NULL],
       "it gets a preview picture");
  NSData *png = [NSData dataWithContentsOfFile: asset.thumbnailPath];
  const unsigned char *bytes = [png bytes];
  int width = [png length] > 24 ? bytes[18] << 8 | bytes[19] : 0;
  int height = [png length] > 24 ? bytes[22] << 8 | bytes[23] : 0;
  PASS(height == 320 && width == 180,
       "upright as well (%d x %d)", width, height);

  asset = probed(@"photo-upright.jpg", NULL);
  PASS(asset.mediaType == VEMediaTypeImage && asset.width == 300
       && asset.height == 400,
       "an upright photo is taller than wide (%d x %d)",
       asset.width, asset.height);
  asset = probed(@"photo.jpg", NULL);
  PASS(asset.width == 400 && asset.height == 300, "a wide one stays wide");

  /* --- what it is --- */
  asset = probed(@"song.mp3", NULL);
  PASS(asset.mediaType == VEMediaTypeAudio && asset.hasAudio
       && asset.durationSeconds > 2.9,
       "a song with a cover is sound, not a photo");
  PASS([thumbnailer generateThumbnailForAsset: asset error: NULL],
       "its cover is the preview picture");
  asset = probed(@"camera.avi", NULL);
  PASS(asset.mediaType == VEMediaTypeVideo && asset.durationSeconds > 1.9,
       "a Motion JPEG film is a film, not a photo");
  asset = probed(@"varying.mp4", NULL);
  PASS(asset.framesPerSecond > 15.0 && asset.framesPerSecond < 25.0,
       "a varying frame rate is given as the average (%.2f)",
       asset.framesPerSecond);
  asset = probed(@"tenbit.mov", NULL);
  PASS(asset.mediaType == VEMediaTypeVideo && asset.width == 640,
       "HEVC with ten bits can be read");
  PASS([thumbnailer generateThumbnailForAsset: asset error: NULL],
       "and gets a preview picture");
  asset = probed(@"surround.mka", NULL);
  PASS(asset.audioChannels == 6 && asset.mediaType == VEMediaTypeAudio,
       "surround sound can be read");
  asset = probed(@"pic.webp", NULL);
  PASS(asset.mediaType == VEMediaTypeImage && asset.durationSeconds == 0.0,
       "a WebP picture is a photo");

  /* --- what cannot be used says why --- */
  for (NSString *name in @[ @"empty.mp4", @"cut.mp4", @"notes.mp4" ])
    {
      NSError *error = nil;
      PASS(probed(name, &error) == nil
           && [[error localizedDescription] length] > 0,
           "%s is refused: %s", [name UTF8String],
           [[error localizedDescription] UTF8String]);
    }

  /* --- copied only in part, with the table of contents at the front --- */
  ffmpeg(words(@"-f lavfi -i testsrc=s=640x360:r=25:d=8 -f lavfi -i "
               @"sine=d=8 -c:v libx264 -g 25 -b:v 500k -pix_fmt yuv420p "
               @"-c:a aac -movflags +faststart"), @"front.mp4");
  NSData *front = [NSData dataWithContentsOfFile: path(@"front.mp4")];
  [[front subdataWithRange: NSMakeRange(0, [front length] / 2)]
    writeToFile: path(@"half.mp4") atomically: YES];
  [[front subdataWithRange: NSMakeRange(0, 12500)]
    writeToFile: path(@"stub.mp4") atomically: YES];
  asset = probed(@"front.mp4", NULL);
  PASS(fabs(asset.durationSeconds - 8.0) < 0.1, "a whole file is as long as "
       "it says (%.2f)", asset.durationSeconds);
  asset = probed(@"half.mp4", NULL);
  PASS(asset.durationSeconds > 2.0 && asset.durationSeconds < 6.0,
       "of half a file, what is there can be used (%.2f of 8 s)",
       asset.durationSeconds);
  NSError *stubError = nil;
  PASS(probed(@"stub.mp4", &stubError) == nil,
       "one with nothing but its beginning is refused: %s",
       [[stubError localizedDescription] UTF8String]);
  /* A screen recording in which nothing moves has no pictures at its end,
   * which is not the same. */
  ffmpeg(words(@"-f lavfi -i testsrc=s=640x360:r=25:d=8 -vf select=lt(t\\,1) "
               @"-fps_mode vfr -c:v libx264 -pix_fmt yuv420p"), @"still1.mp4");
  ffmpeg(@[ @"-i", path(@"still1.mp4"), @"-f", @"lavfi", @"-i", @"sine=d=8",
            @"-c:v", @"copy", @"-c:a", @"aac" ], @"still.mp4");
  asset = probed(@"still.mp4", NULL);
  PASS(fabs(asset.durationSeconds - 8.0) < 0.1,
       "a still end is no missing end (%.2f)", asset.durationSeconds);

  /* --- folders --- */
  [@"x" writeToFile: path(@"._wide.mp4") atomically: YES
           encoding: NSUTF8StringEncoding error: NULL];
  [fm copyItemAtPath: path(@"wide.mp4") toPath: path(@"IMG_1.MOV")
               error: NULL];
  NSArray *found = [[VEImportQueue mediaFilesInURLs:
    @[ [NSURL fileURLWithPath: path(@"")] ]]
      valueForKeyPath: @"path.lastPathComponent"];
  PASS([found containsObject: @"IMG_1.MOV"],
       "a folder's files are found whatever the case of their ending");
  PASS(![found containsObject: @"._wide.mp4"],
       "the hidden companions of a memory card are left out");
  PASS([[VEImportQueue importableFileTypes] containsObject: @"MOV"],
       "the open panel lets IMG_1.MOV be chosen");

  /* --- a second import while the first is running --- */
  VEImportQueue *queue = [[VEImportQueue new] autorelease];
  __block BOOL firstDone = NO, secondDone = NO;
  __block NSUInteger first = 0, second = 0;
  __block NSInteger highestTotal = 0;
  NSMutableArray *started = [NSMutableArray array];
  queue.startHandler = ^(NSURL *url, NSInteger number, NSInteger total)
    {
      [started addObject: [NSString stringWithFormat: @"%ld %@",
        (long)number, [[url path] lastPathComponent]]];
      highestTotal = MAX(highestTotal, total);
    };
  [queue importFiles: @[ [NSURL fileURLWithPath: path(@"wide.mp4")],
                         [NSURL fileURLWithPath: path(@"empty.mp4")],
                         [NSURL fileURLWithPath: path(@"photo.jpg")] ]
   completionHandler: ^(NSArray *assets, NSDictionary *errors)
    { first = [assets count] * 10 + [errors count]; firstDone = YES; }];
  [queue importFiles: @[ [NSURL fileURLWithPath: path(@"song.mp3")] ]
   completionHandler: ^(NSArray *assets, NSDictionary *errors)
    { second = [assets count] * 10 + [errors count]; secondDone = YES; }];
  spinUntil(&secondDone);
  PASS(firstDone && first == 21,
       "a broken file does not keep the others out (%lu)",
       (unsigned long)first);
  PASS(second == 10, "files given meanwhile are not lost (%lu)",
       (unsigned long)second);
  PASS([[started lastObject] isEqual: @"4 song.mp3"] && highestTotal == 4,
       "and are counted with the rest (%s of %ld)",
       [[started lastObject] UTF8String], (long)highestTotal);
  PASS(![queue isImporting], "then the queue is idle");

  /* --- stopping --- */
  /* Several files are read at once, and those that were begun are still
   * delivered. How many that are depends on the machine, but none reads this
   * many before the next lines of this test. */
  const NSUInteger many = 200;
  NSMutableArray *photos = [NSMutableArray array];
  for (NSUInteger i = 0; i < many; i++)
    [photos addObject: [NSURL fileURLWithPath: path(@"photo.jpg")]];
  firstDone = secondDone = NO;
  first = second = 999;
  [started removeAllObjects];
  [queue importFiles: photos
   completionHandler: ^(NSArray *assets, NSDictionary *errors)
    { first = [assets count]; firstDone = YES; }];
  [queue importFiles: @[ [NSURL fileURLWithPath: path(@"song.mp3")] ]
   completionHandler: ^(NSArray *assets, NSDictionary *errors)
    { second = [assets count]; secondDone = YES; }];
  [queue stopImporting];
  spinUntil(&firstDone);
  PASS(secondDone && second == 0, "stopping leaves out the files that wait");
  PASS(first < many && first == [started count],
       "and of those being read delivers what was begun (%lu of %lu begun)",
       (unsigned long)first, (unsigned long)[started count]);
  PASS(![queue isImporting], "and the queue is idle again");

  /* --- pictures without a file --- */
  __block NSString *kept = nil;
  __block BOOL dropped = NO;
  [queue importData: [NSData dataWithContentsOfFile: path(@"photo.jpg")]
      withExtension: @"jpg"
  completionHandler: ^(NSArray *assets, NSDictionary *errors)
    {
      kept = [[[[assets firstObject] fileURL] path] copy];
      dropped = YES;
    }];
  spinUntil(&dropped);
  PASS([kept hasPrefix: [VEImportQueue droppedMediaDirectory]]
       && [fm fileExistsAtPath: kept],
       "a picture dropped without a file is kept for the project");

  [fm removeItemAtPath: WEFixtureDir() error: NULL];
  [arp release];
  return 0;
}

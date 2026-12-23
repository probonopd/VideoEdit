/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How much work an import is, counted rather than timed: every start of
 * ffprobe or ffmpeg costs more than most of them then do, so a file may
 * take only the starts it needs; files are usable before their sound has
 * been read; the peaks of the sound are a small file; and the preview
 * picture of a film does not decode half a group of pictures. */

#import <AppKit/AppKit.h>
#import "Testing.h"

#import "VEMediaAsset.h"
#import "VEImportQueue.h"
#import "VEBackgroundTask.h"
#import "VEProbeWorker.h"
#import "VEThumbnailer.h"
#import "VEWaveformStore.h"
#import "VEWaveformCache.h"
#import "NSTask+VELaunch.h"
#import "VETestFixtures.h"
#include "../VETestShell.h"
#include <unistd.h>

/* Loses its file after it was asked for it a number of times: what undoing
 * "Locate Media" does while a thread still reads the file. */
@interface WELosesItsFile : VEMediaAsset
{
@public
  int readsLeft;
}
@end

@implementation WELosesItsFile
- (NSURL *)fileURL
{
  return readsLeft-- > 0 ? [super fileURL] : nil;
}
@end

static void Spin(double seconds, BOOL (^until)(void))
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while (!until() && [deadline timeIntervalSinceNow] > 0.0)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
      [pool release];
    }
}

static void Make(NSString *arguments, NSString *path)
{
  NSString *command = [NSString stringWithFormat:
    @"ffmpeg -nostdin -loglevel error -y %@ '%@'", arguments, path];
  if (VETestShell([command UTF8String]) != 0)
    {
      fprintf(stderr, "FATAL: %s\n", [command UTF8String]);
      exit(2);
    }
}

/* Red, green and blue in the middle of a PNG. */
static void MiddleColor(NSString *path, int *red, int *green, int *blue)
{
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:
    [NSData dataWithContentsOfFile: path]];
  const unsigned char *pixel = [rep bitmapData]
    + ([rep pixelsHigh] / 2) * [rep bytesPerRow]
    + ([rep pixelsWide] / 2) * ([rep bitsPerPixel] / 8);
  *red = rep != nil ? pixel[0] : -1;
  *green = rep != nil ? pixel[1] : -1;
  *blue = rep != nil ? pixel[2] : -1;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *cacheBase =
    [WEFixtureDir() stringByAppendingPathComponent: @"WorkCache"];
  [VEWaveformStore setCacheBaseDirectory: cacheBase];

  /* --- starts of helper programs --- */
  NSArray<NSString *> *paths = @[ WEVideoWithSine(), WECorruptMP4(),
    WESineWAV(), WEPNG(), WESilentVideo() ];
  NSMutableArray<NSURL *> *urls = [NSMutableArray array];
  for (NSString *path in paths)
    [urls addObject: [NSURL fileURLWithPath: path]];

  __block NSArray<VEMediaAsset *> *assets = nil;
  __block NSUInteger startsWhenUsable = 0;
  __block NSUInteger waveformsWhenUsable = 0;
  __block NSUInteger soundNotes = 0;
  __block BOOL soundNotesOnMain = YES;
  VEImportQueue *queue = [VEImportQueue new];
  id observer = [[NSNotificationCenter defaultCenter]
    addObserverForName: VEImportQueueDidReadSoundNotification
                object: queue
                 queue: nil
            usingBlock: ^(NSNotification *note) {
      if (![NSThread isMainThread]
          || ![[note userInfo][VEImportQueueAssetKey]
                 isKindOfClass: [VEMediaAsset class]])
        soundNotesOnMain = NO;
      soundNotes++;
    }];
  NSUInteger before = [NSTask registeredLaunchCount];
  [queue importFiles: urls
   completionHandler: ^(NSArray<VEMediaAsset *> *read,
                        NSDictionary<NSURL *, NSError *> *errors) {
      (void)errors;
      startsWhenUsable = [NSTask registeredLaunchCount] - before;
      for (VEMediaAsset *asset in read)
        if ([[VEWaveformCache sharedCache] waveformDataForAsset: asset])
          waveformsWhenUsable++;
      assets = [read retain];
    }];
  Spin(120.0, ^BOOL { return assets != nil; });

  PASS([assets count] == 4, "four of five files can be used (%lu)",
       (unsigned long)[assets count]);
  BOOL inOrder = [assets count] == 4;
  NSArray<NSString *> *good = @[ paths[0], paths[2], paths[3], paths[4] ];
  for (NSUInteger i = 0; inOrder && i < 4; i++)
    if (![[assets[i].fileURL path] isEqualToString: good[i]])
      inOrder = NO;
  PASS(inOrder, "in the order they were given, though read side by side");
  /* A film: what it is, whether it is whole, its picture. Sound: the
   * first two. A photo: what it is and its picture. What cannot be read
   * says so at the first question. */
  PASS(startsWhenUsable == 3 + 1 + 2 + 2 + 3,
       "they take 11 starts of a helper program until they can be used "
       "(%lu)", (unsigned long)startsWhenUsable);
  PASS(waveformsWhenUsable == 0,
       "nobody waits for the sound to be read (%lu)",
       (unsigned long)waveformsWhenUsable);
  PASS(assets[0].thumbnailPath != nil && assets[2].thumbnailPath != nil
       && assets[3].thumbnailPath != nil,
       "films and the photo have their preview picture by then");
  PASS(assets[1].thumbnailPath == nil,
       "of plain sound no picture is asked for");

  PASS([queue isReadingSound], "the sound is read afterwards");
  Spin(120.0, ^BOOL { return ![queue isReadingSound]; });
  PASS(soundNotes == 3 && soundNotesOnMain,
       "and each of the three with sound is announced on the main thread "
       "(%lu)", (unsigned long)soundNotes);
  PASS([NSTask registeredLaunchCount] - before == 11 + 3,
       "with one more start each (%lu in all)",
       (unsigned long)([NSTask registeredLaunchCount] - before));

  /* --- the peaks --- */
  VEWaveformStore *store = [[VEWaveformStore new] autorelease];
  VEPeaks *peaks = [store peaksOfAssetID: assets[0].uniqueID];
  NSString *peakFile = [store peakFilePathForAssetID: assets[0].uniqueID];
  unsigned long long size =
    [[fm attributesOfItemAtPath: peakFile error: NULL] fileSize];
  PASS(peaks.count >= 290 && peaks.count <= 310 && peaks.rate == 100.0,
       "three seconds of sound are 300 peaks (%lu)",
       (unsigned long)peaks.count);
  PASS(size == 16 + 2 * peaks.count,
       "which take two bytes each in the file (%llu bytes)", size);
  double loudest = 0.0;
  for (NSUInteger i = 0; i < peaks.count; i++)
    loudest = MAX(loudest, [peaks valueAtIndex: i]);
  PASS(loudest > 0.08 && loudest < 0.3, "the tone is in them (%.3f)",
       loudest);
  NSData *cached =
    [[VEWaveformCache sharedCache] waveformDataForAsset: assets[0]];
  PASS([cached isEqualToData: [NSData dataWithContentsOfFile: peakFile]],
       "the cache the views draw from holds the same");

  /* What older versions left in the cache is still read. */
  NSData *old = [NSPropertyListSerialization
    dataWithPropertyList: @{ @"rate": @100,
                             @"peaks": @[ @0.0, @0.5, @1.0, @0.25 ] }
                  format: NSPropertyListXMLFormat_v1_0
                 options: 0
                   error: NULL];
  VEPeaks *converted = [VEPeaks peaksWithData: old];
  PASS(converted.count == 4 && converted.rate == 100.0
       && [converted valueAtIndex: 1] == 0.5
       && [converted valueAtIndex: 2] == 1.0
       && [converted valueAtIndex: 3] == 0.25,
       "peaks of the old kind are understood");
  PASS([VEPeaks peaksWithData: [@"no peaks" dataUsingEncoding:
                                  NSUTF8StringEncoding]] == nil
       && [VEPeaks peaksWithData: nil] == nil,
       "anything else is not");

  PASS([VEWorkGang workerCountForProcessors: 1] == 1
       && [VEWorkGang workerCountForProcessors: 2] == 2
       && [VEWorkGang workerCountForProcessors: 4] == 3
       && [VEWorkGang workerCountForProcessors: 16] == 4,
       "one, two, three and at most four files are read at once");

  /* --- many items, every one exactly once --- */
  {
    NSMutableArray<NSNumber *> *times = [NSMutableArray array];
    for (int i = 0; i < 200; i++)
      [times addObject: @0];
    NSLock *lock = [[NSLock new] autorelease];
    __block BOOL finished = NO;
    __block int finishes = 0;
    VEWorkGang *gang = [[VEWorkGang alloc]
      initWithItemCount: 200
                workers: 4
                   work: ^(NSUInteger index) {
        [lock lock];
        times[index] = @([times[index] intValue] + 1);
        [lock unlock];
      }
                   done: ^{
        finished = [NSThread isMainThread];
        finishes++;
      }];
    [gang start];
    Spin(30.0, ^BOOL { return finished; });
    Spin(0.2, ^BOOL { return NO; });
    BOOL once = YES;
    for (NSNumber *count in times)
      if ([count intValue] != 1)
        once = NO;
    PASS(once && finished && finishes == 1,
         "four threads share 200 things out and do each once");
    [gang release];
  }

  /* --- the preview picture of a film --- */
  {
    /* Red for eight seconds, then blue; keyframes only at 0 and 10 s. The
     * frame in the middle is red, the first keyframe after it blue. */
    NSString *film =
      [WEFixtureDir() stringByAppendingPathComponent: @"redblue.mp4"];
    Make(@"-f lavfi -i color=red:s=320x240:r=25:d=8 -f lavfi "
         @"-i color=blue:s=320x240:r=25:d=4 -filter_complex concat=n=2 "
         @"-c:v libx264 -g 250 -keyint_min 250 -sc_threshold 0 "
         @"-bf 0 -pix_fmt yuv420p", film);
    VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
    asset.fileURL = [NSURL fileURLWithPath: film];
    PASS([[[VEProbeWorker new] autorelease] probeAsset: asset error: NULL]
         && fabs(asset.durationSeconds - 12.0) < 0.2, "a film of 12 s");
    NSUInteger starts = [NSTask registeredLaunchCount];
    PASS([[[VEThumbnailer new] autorelease]
           generateThumbnailForAsset: asset error: NULL],
         "gets its preview picture");
    int red = 0, green = 0, blue = 0;
    MiddleColor(asset.thumbnailPath, &red, &green, &blue);
    PASS(blue > 200 && red < 60,
         "from the first keyframe after the middle, so that nothing "
         "before it is decoded (red %d, blue %d)", red, blue);
    PASS([NSTask registeredLaunchCount] - starts == 1,
         "with one start of ffmpeg");

    /* No keyframe after the middle: the frame in the middle it is. */
    NSString *shortFilm =
      [WEFixtureDir() stringByAppendingPathComponent: @"bluered.mp4"];
    Make(@"-f lavfi -i color=blue:s=320x240:r=25:d=1 -f lavfi "
         @"-i color=red:s=320x240:r=25:d=5 -filter_complex concat=n=2 "
         @"-c:v libx264 -g 250 -keyint_min 250 -sc_threshold 0 "
         @"-bf 0 -pix_fmt yuv420p", shortFilm);
    asset = [[VEMediaAsset new] autorelease];
    asset.fileURL = [NSURL fileURLWithPath: shortFilm];
    [[[VEProbeWorker new] autorelease] probeAsset: asset error: NULL];
    starts = [NSTask registeredLaunchCount];
    PASS([[[VEThumbnailer new] autorelease]
           generateThumbnailForAsset: asset error: NULL],
         "a film with one keyframe gets a picture too");
    MiddleColor(asset.thumbnailPath, &red, &green, &blue);
    PASS(red > 200 && blue < 60,
         "of its middle (red %d, blue %d)", red, blue);
    PASS([NSTask registeredLaunchCount] - starts == 2,
         "which takes a second start");
  }

  /* --- a song with its cover, and one without --- */
  {
    NSString *song =
      [WEFixtureDir() stringByAppendingPathComponent: @"cover.mp3"];
    Make([NSString stringWithFormat: @"-f lavfi -i sine=d=2 -i '%@' "
          @"-map 0 -map 1 -c:v mjpeg -disposition:v attached_pic", WEPNG()],
         song);
    VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
    asset.fileURL = [NSURL fileURLWithPath: song];
    [[[VEProbeWorker new] autorelease] probeAsset: asset error: NULL];
    PASS(asset.mediaType == VEMediaTypeAudio
         && [VEProbeWorker assetHasPicture: asset],
         "a song that carries its cover has a picture to show");
    VEMediaAsset *read = [VEMediaAsset
      assetWithSerializedRepresentation: [asset serializedRepresentation]];
    PASS([VEProbeWorker assetHasPicture: read],
         "which a saved project still knows");
    asset = [[VEMediaAsset new] autorelease];
    asset.fileURL = [NSURL fileURLWithPath: WESineWAV()];
    [[[VEProbeWorker new] autorelease] probeAsset: asset error: NULL];
    PASS(![VEProbeWorker assetHasPicture: asset], "plain sound has none");

    /* A project that is opened asks for no picture of plain sound: it
     * did, with a start of ffmpeg for every sound at every opening. */
    asset.thumbnailPath = nil;
    [[VEWaveformCache sharedCache] clearCache];
    NSUInteger starts = [NSTask registeredLaunchCount];
    __block BOOL prepared = NO;
    [queue prepareAssets: @[ asset ]
              completion: ^(NSArray<VEMediaAsset *> *done) {
                (void)done;
                prepared = YES;
              }];
    Spin(60.0, ^BOOL { return prepared; });
    PASS(prepared && [NSTask registeredLaunchCount] - starts == 1,
         "an opened project reads its sound with one start (%lu)",
         (unsigned long)([NSTask registeredLaunchCount] - starts));
    starts = [NSTask registeredLaunchCount];
    prepared = NO;
    [queue prepareAssets: @[ asset ]
              completion: ^(NSArray<VEMediaAsset *> *done) {
                (void)done;
                prepared = YES;
              }];
    Spin(60.0, ^BOOL { return prepared; });
    PASS(prepared && [NSTask registeredLaunchCount] == starts,
         "and with none the next time");
  }

  /* --- how much room the caches take --- */
  {
    /* Asking read the size of every file in the folder, on the main
     * thread, whenever the inspector showed the project. */
    VEWaveformCache *cache = [VEWaveformCache sharedCache];
    VEFolderSize *size = cache.folderSize;
    __block NSUInteger notes = 0;
    id sizeObserver = [[NSNotificationCenter defaultCenter]
      addObserverForName: VEFolderSizeDidChangeNotification
                  object: size
                   queue: nil
              usingBlock: ^(NSNotification *note) {
        (void)note;
        notes++;
      }];
    VEMediaAsset *one = [[VEMediaAsset new] autorelease];
    one.uniqueID = @"size-one";
    [cache clearCache];
    [cache cacheWaveformData: [NSMutableData dataWithLength: 1000]
                    forAsset: one];
    NSUInteger counts = size.countsDone;
    notes = 0;
    [size bytes];
    Spin(30.0, ^BOOL { return notes > 0; });
    PASS([size bytes] == 1000 && size.countsDone == counts + 1
         && notes == 1,
         "the size of a cache is counted in the background and announced "
         "(%llu bytes)", [size bytes]);
    for (int i = 0; i < 20; i++)
      [size bytes];
    Spin(0.3, ^BOOL { return NO; });
    PASS(size.countsDone == counts + 1,
         "asking again counts nothing while the cache is as it was");
    VEMediaAsset *two = [[VEMediaAsset new] autorelease];
    two.uniqueID = @"size-two";
    [cache cacheWaveformData: [NSMutableData dataWithLength: 500]
                    forAsset: two];
    notes = 0;
    [size bytes];
    Spin(30.0, ^BOOL { return notes > 0; });
    PASS([size bytes] == 1500 && size.countsDone == counts + 2,
         "after a change it is counted once more (%llu bytes)",
         [size bytes]);
    [cache clearCache];
    PASS([size bytes] == 0 && size.countsDone == counts + 2,
         "an emptied cache is known to be empty without counting");
    [[NSNotificationCenter defaultCenter] removeObserver: sizeObserver];
  }

  /* The file may go away between any two looks at it. */
  {
    NSString *film = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-loses-%d.mp4", (int)getpid()]];
    Make(@"-f lavfi -i testsrc2=s=64x36:r=10:d=5 -f lavfi -i sine=d=5 "
         @"-shortest", film);
    int raised = 0;
    for (int reads = 0; reads < 6; reads++)
      {
        WELosesItsFile *asset = [[WELosesItsFile new] autorelease];
        asset.uniqueID = [NSString stringWithFormat: @"loses-%d", reads];
        asset.fileURL = [NSURL fileURLWithPath: film];
        asset.mediaType = VEMediaTypeVideo;
        asset.durationSeconds = 5.0;
        asset.hasAudio = YES;
        NS_DURING
          asset->readsLeft = reads;
          [[[VEThumbnailer new] autorelease]
            generateThumbnailForAsset: asset error: NULL];
          asset->readsLeft = reads;
          [[[VEWaveformStore new] autorelease]
            generatePeaksForAsset: asset error: NULL];
        NS_HANDLER
          raised++;
        NS_ENDHANDLER
      }
    PASS(raised == 0, "a file that goes away while it is read is no "
         "programming error (%d raised)", raised);
    [[NSFileManager defaultManager] removeItemAtPath: film error: NULL];
  }

  [[NSNotificationCenter defaultCenter] removeObserver: observer];
  [queue release];
  WECleanupFixtures();
  [arp release];
  return 0;
}

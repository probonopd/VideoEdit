/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Proxies: which films get one (by what was measured), that they are made
 * one after the other and only while nothing is played, and that a proxy
 * has every picture at the time it has in the film, and the film's sound
 * as it is. Counted are the programs that are started, never the clock.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#include "../VETestShell.h"

#include <sys/time.h>

#import "NSTask+VELaunch.h"
#import "VEDecodeSpeed.h"
#import "VEMediaAsset.h"
#import "VEProxyGenerator.h"
#import "VEProxyManager.h"
#import "VEWaveformStore.h"
#import "VETestFixtures.h"

static NSString *made(NSString *name, NSString *arguments)
{
  NSString *path = [WEFixtureDir() stringByAppendingPathComponent: name];
  NSString *command = [NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y %@ '%@'", arguments, path];
  if (VETestShell([command UTF8String]) != 0)
    [NSException raise: NSGenericException format: @"no fixture %@", name];
  return path;
}

static NSString *said(NSString *command)
{
  FILE *pipe = popen([command UTF8String], "r");
  NSMutableData *data = [NSMutableData data];
  char buffer[4096];
  size_t got;
  while ((got = fread(buffer, 1, sizeof buffer, pipe)) > 0)
    [data appendBytes: buffer length: got];
  pclose(pipe);
  return [[[NSString alloc] initWithData: data
                                encoding: NSUTF8StringEncoding] autorelease];
}

static VEMediaAsset *film(NSString *path, int width, int height,
                          double seconds, NSString *sound)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.uniqueID = [[NSUUID UUID] UUIDString];
  asset.fileURL = [NSURL fileURLWithPath: path];
  asset.mediaType = VEMediaTypeVideo;
  asset.width = width;
  asset.height = height;
  asset.durationSeconds = seconds;
  asset.framesPerSecond = 30.0;
  asset.hasAudio = sound != nil;
  if (sound != nil)
    asset.metadata = @{ @"audio_codec": sound };
  return asset;
}

/* A film that this computer is said to play badly, or well. */
static VEDecodeSpeed *speed(BOOL slow)
{
  VEDecodeSpeed *speed = [[VEDecodeSpeed new] autorelease];
  speed.frames = 24;
  speed.processorSeconds = slow ? 100.0 : 0.001;
  speed.keyframeDistance = 30;
  speed.framesPerSecond = 30.0;
  speed.shorterSide = 720;
  return speed;
}

static BOOL waitUntil(BOOL (^done)(void), double seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while (!done() && [end timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  return done();
}

static void spin(double seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSUInteger partsIn(NSString *folder)
{
  NSUInteger count = 0;
  for (NSString *file in [[NSFileManager defaultManager]
                           contentsOfDirectoryAtPath: folder error: NULL])
    if ([file rangeOfString: @".part"].location != NSNotFound)
      count++;
  return count;
}

static void age(NSString *path, int days)
{
  struct timeval times[2];
  gettimeofday(&times[0], NULL);
  times[0].tv_sec -= days * 24 * 3600;
  times[1] = times[0];
  utimes([path fileSystemRepresentation], times);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *cache = [WEFixtureDir() stringByAppendingPathComponent: @"Cache"];
  [VEWaveformStore setCacheBaseDirectory: cache];
  VEProxyManager *manager = [VEProxyManager sharedManager];
  NSString *folder = manager.proxyCacheDirectory;

  /* The rule, in numbers. */
  PASS(![VEDecodeSpeed playsBadlyAtFramesPerSecond: 30.0
                                  decodedPerSecond: 300.0
                                  keyframeDistance: 30],
       "a film decoded ten times as fast as shown plays well");
  PASS([VEDecodeSpeed playsBadlyAtFramesPerSecond: 30.0
                                 decodedPerSecond: 45.0
                                 keyframeDistance: 15],
       "a film decoded less than twice as fast as shown plays badly");
  PASS([VEDecodeSpeed playsBadlyAtFramesPerSecond: 60.0
                                 decodedPerSecond: 100.0
                                 keyframeDistance: 1],
       "and at 60 pictures a second it takes twice the speed");
  PASS([VEDecodeSpeed playsBadlyAtFramesPerSecond: 30.0
                                 decodedPerSecond: 300.0
                                 keyframeDistance: 250],
       "keyframes 250 pictures apart scrub badly at 300 a second");
  PASS(![VEDecodeSpeed playsBadlyAtFramesPerSecond: 30.0
                                  decodedPerSecond: 2000.0
                                  keyframeDistance: 250],
       "but not at 2000 a second");
  PASS(![VEDecodeSpeed playsBadlyAtFramesPerSecond: 30.0
                                  decodedPerSecond: 300.0
                                  keyframeDistance: 30],
       "nor 30 pictures apart at 300 a second");
  PASS([VEDecodeSpeed decodedPerSecondForFrames: 24 processorSeconds: 1.0
                                     processors: 2] == 48.0
       && [VEDecodeSpeed decodedPerSecondForFrames: 24 processorSeconds: 1.0
                                        processors: 16] == 96.0,
       "two processors decode twice what one does, sixteen four times");

  /* Measuring. */
  NSString *plain = made(@"plain.mp4",
    @"-f lavfi -i testsrc2=s=1280x720:r=30:d=4 -f lavfi -i sine=f=440:d=4 "
    @"-c:v libx264 -preset ultrafast -g 12 -pix_fmt yuv420p -c:a aac");
  NSError *error = nil;
  NSUInteger before = [NSTask registeredLaunchCount];
  VEDecodeSpeed *measured = [VEDecodeSpeed measureFile: plain
                                       durationSeconds: 4.0
                                               started: nil error: &error];
  PASS(measured != nil && measured.frames == 24
       && measured.processorSeconds > 0.0,
       "24 pictures are decoded and their processor time is known "
       "(%d in %.3f s, %.0f a second here)", measured.frames,
       measured.processorSeconds, [measured decodedPerSecond]);
  PASS([NSTask registeredLaunchCount] - before == 2,
       "with two programs (%lu)",
       (unsigned long) ([NSTask registeredLaunchCount] - before));
  PASS(measured.keyframeDistance == 12,
       "the keyframes are 12 pictures apart (%d)", measured.keyframeDistance);
  PASS(fabs(measured.framesPerSecond - 30.0) < 0.01
       && measured.shorterSide == 720 && !measured.hasAlpha
       && [measured canHaveProxy],
       "rate, size and that it has no transparency are known");
  NSString *sparse = made(@"sparse.mp4",
    @"-f lavfi -i testsrc2=s=640x360:r=30:d=12 "
    @"-c:v libx264 -preset ultrafast -g 250 -pix_fmt yuv420p");
  measured = [VEDecodeSpeed measureFile: sparse durationSeconds: 12.0
                                started: nil error: &error];
  PASS(measured.keyframeDistance >= 110,
       "keyframes that are far apart are seen as that (%d)",
       measured.keyframeDistance);
  PASS(![measured canHaveProxy], "a film of 360 lines gets no proxy");
  NSString *clear = made(@"clear.mov",
    @"-f lavfi -i testsrc2=s=1280x720:r=30:d=1,format=rgba "
    @"-c:v qtrle -pix_fmt argb");
  measured = [VEDecodeSpeed measureFile: clear durationSeconds: 1.0
                                started: nil error: &error];
  PASS(measured != nil && measured.hasAlpha && ![measured canHaveProxy],
       "a film with transparency gets none either");
  PASS([VEDecodeSpeed measureFile: WESineWAV() durationSeconds: 2.0
                          started: nil error: &error] == nil
       && error != nil, "sound alone cannot be measured, and that is said");
  measured = [VEDecodeSpeed speedWithPlist: [speed(YES) plist]];
  PASS(measured.frames == 24 && measured.keyframeDistance == 30
       && [measured playsBadly] && ![speed(NO) playsBadly],
       "what was measured can be kept");

  /* A film is measured once, and what is measured is kept. */
  __block NSUInteger changes = 0;
  __block NSUInteger filmChanges = 0;
  [[NSNotificationCenter defaultCenter]
    addObserverForName: VEProxyManagerDidChangeNotification object: nil
    queue: nil usingBlock: ^(NSNotification *note) {
      changes++;
      if ([[note userInfo][VEProxyManagerFilmsChangedKey] boolValue])
        filmChanges++;
    }];
  id owner = [[NSObject new] autorelease];
  VEMediaAsset *asset = film(plain, 1280, 720, 4.0, @"aac");
  PASS([manager stateOfAsset: asset] == VEProxyStateUnknown
       && [manager proxyPathForAsset: asset] == nil,
       "a film nobody has looked at is unknown and has no proxy");
  before = [NSTask registeredLaunchCount];
  [manager setAssets: @[ asset ] making: NO forOwner: owner];
  PASS([manager countToMeasureForOwner: owner] == 1, "it is to be measured");
  PASS(waitUntil(^BOOL { return [manager speedOfAsset: asset] != nil; },
                 60.0), "and is");
  PASS([NSTask registeredLaunchCount] - before == 2
       && [manager countToMeasureForOwner: owner] == 0 && changes > 0,
       "with two programs, and the manager says so");
  [manager reset];
  before = [NSTask registeredLaunchCount];
  [manager setAssets: @[ asset ] making: NO forOwner: owner];
  spin(0.5);
  PASS([manager speedOfAsset: asset] != nil
       && [NSTask registeredLaunchCount] == before,
       "at the next start it is known without measuring");

  VEMediaAsset *small = film(sparse, 640, 360, 12.0, nil);
  before = [NSTask registeredLaunchCount];
  [manager setAssets: @[ small ] making: YES forOwner: owner];
  spin(0.5);
  PASS([manager stateOfAsset: small] == VEProxyStateNotNeeded
       && [NSTask registeredLaunchCount] == before,
       "a small film needs no measuring to get no proxy");

  /* Making. */
  [manager setSpeed: speed(NO) forAsset: asset];
  [manager setAssets: @[ asset ] making: YES forOwner: owner];
  spin(1.0);
  PASS([manager stateOfAsset: asset] == VEProxyStateNotNeeded
       && [manager proxyPathForAsset: asset] == nil
       && [[manager assetsToMakeForOwner: owner] count] == 0,
       "a film that plays well gets no proxy");
  [manager setSpeed: speed(YES) forAsset: asset];
  [manager setAssets: @[ asset ] making: NO forOwner: owner];
  spin(1.0);
  PASS([manager stateOfAsset: asset] == VEProxyStateWanted
       && [manager proxyPathForAsset: asset] == nil,
       "one that plays badly gets none while its project wants none");
  PASS([manager secondsToMakeAssets: @[ asset ]] > 0.0
       && [manager bytesOfProxiesForAssets: @[ asset ]] > 100000,
       "what its proxy would cost is known");
  filmChanges = 0;
  [manager setAssets: @[ asset ] making: YES forOwner: owner];
  PASS([manager stateOfAsset: asset] == VEProxyStateMaking
       && manager.assetInWork == asset
       && [[manager assetsToMakeForOwner: owner] count] == 1,
       "and is in work when it does");
  PASS(waitUntil(^BOOL { return [manager proxyPathForAsset: asset] != nil; },
                 120.0), "the proxy is made");
  NSString *proxy = [manager proxyPathForAsset: asset];
  spin(0.3);
  PASS([manager stateOfAsset: asset] == VEProxyStateReady
       && manager.assetInWork == nil && filmChanges == 1
       && [[manager assetsToMakeForOwner: owner] count] == 0,
       "and the manager says that the films changed, once");
  PASS([[proxy pathExtension] isEqualToString: @"mov"]
       && [proxy hasPrefix: folder] && partsIn(folder) == 0,
       "it lies in the folder of the proxies, and nothing else is left");
  NSString *shape = said([NSString stringWithFormat:
    @"ffprobe -v error -select_streams v:0 -show_entries "
    @"stream=codec_name,width,height,pix_fmt -of csv=p=0 '%@'", proxy]);
  PASS([shape hasPrefix: @"h264,960,540,yuv420p"],
       "it has 540 lines (%s)", [shape UTF8String]);
  NSString *keys = said([NSString stringWithFormat:
    @"ffprobe -v error -select_streams v:0 -show_entries packet=flags "
    @"-of csv=p=0 '%@' | grep -c K", proxy]);
  PASS([keys intValue] == 4, "and a keyframe every second (%d in 4 s)",
       [keys intValue]);
  NSString *sound = @"ffmpeg -nostdin -v error -i '%@' -map 0:a -c copy "
                    @"-f md5 -";
  PASS([said([NSString stringWithFormat: sound, proxy]) isEqualToString:
         said([NSString stringWithFormat: sound, plain])],
       "its sound is that of the film, bit for bit");
  before = [NSTask registeredLaunchCount];
  [manager setAssets: @[ asset ] making: YES forOwner: owner];
  spin(0.5);
  PASS([NSTask registeredLaunchCount] == before,
       "a proxy that is there is not made again");

  /* The original changes. */
  NSString *copy = [WEFixtureDir() stringByAppendingPathComponent: @"c.mp4"];
  [files copyItemAtPath: plain toPath: copy error: NULL];
  VEMediaAsset *changing = film(copy, 1280, 720, 4.0, @"aac");
  [manager setSpeed: speed(YES) forAsset: changing];
  [manager setAssets: @[ changing ] making: YES forOwner: owner];
  PASS(waitUntil(^BOOL {
         return [manager proxyPathForAsset: changing] != nil; }, 120.0),
       "a second film gets its proxy");
  NSString *old = [manager proxyPathForAsset: changing];
  [manager setAssets: @[] making: YES forOwner: owner];
  NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath: copy];
  [handle seekToEndOfFile];
  [handle writeData: [NSData dataWithBytes: "free" length: 4]];
  [handle closeFile];
  PASS([manager proxyPathForAsset: changing] == nil
       && [manager stateOfAsset: changing] == VEProxyStateUnknown,
       "when the film's file changes, its proxy is no longer used");
  age(copy, 2);
  PASS([manager proxyPathForAsset: changing] == nil,
       "nor when only its time changes");

  /* Every picture at its time: a film whose frame rate changes. */
  NSString *uneven = made(@"uneven.mp4",
    @"-f lavfi -i \"testsrc2=s=1280x720:r=30:d=4,"
    @"select='lt(n,30)+not(mod(n,3))'\" -f lavfi -i sine=f=440:d=4 "
    @"-fps_mode vfr -c:v libx264 -preset ultrafast -g 60 -pix_fmt yuv420p "
    @"-c:a aac");
  VEMediaAsset *vfr = film(uneven, 1280, 720, 4.0, @"aac");
  [manager setSpeed: speed(YES) forAsset: vfr];
  [manager setAssets: @[ vfr ] making: YES forOwner: owner];
  PASS(waitUntil(^BOOL { return [manager proxyPathForAsset: vfr] != nil; },
                 120.0), "a film with a changing frame rate gets a proxy");
  NSString *times = @"ffprobe -v error -select_streams v:0 -show_entries "
                    @"packet=pts_time -of csv=p=0 '%@' | sort -n";
  NSString *ofFilm = said([NSString stringWithFormat: times, uneven]);
  NSString *ofProxy = said([NSString stringWithFormat: times,
                                     [manager proxyPathForAsset: vfr]]);
  PASS([[ofFilm componentsSeparatedByString: @"\n"] count] == 61
       && [ofFilm isEqualToString: ofProxy],
       "all its 60 pictures are in the proxy at their own times");

  /* A film that is turned by a note in its file. */
  NSString *upright = [WEFixtureDir()
    stringByAppendingPathComponent: @"upright.mp4"];
  system([[NSString stringWithFormat:
    @"ffmpeg -nostdin -v error -y -display_rotation 90 -i '%@' -c copy '%@'",
    plain, upright] UTF8String]);
  VEMediaAsset *turned = film(upright, 720, 1280, 4.0, @"aac");
  [manager setSpeed: speed(YES) forAsset: turned];
  [manager setAssets: @[ turned ] making: YES forOwner: owner];
  PASS(waitUntil(^BOOL { return [manager proxyPathForAsset: turned] != nil; },
                 120.0), "a film that is turned gets a proxy");
  shape = said([NSString stringWithFormat:
    @"ffprobe -v error -select_streams v:0 -show_entries "
    @"stream=width,height:stream_side_data=rotation -of csv=p=0 '%@'",
    [manager proxyPathForAsset: turned]]);
  PASS([[shape stringByTrimmingCharactersInSet:
          [NSCharacterSet whitespaceAndNewlineCharacterSet]]
         isEqualToString: @"540,960"],
       "which is upright itself, 540 wide (%s)", [shape UTF8String]);

  /* Sound that a QuickTime file cannot hold. */
  NSString *other = made(@"other.mkv",
    @"-f lavfi -i testsrc2=s=1280x720:r=30:d=2 -f lavfi -i sine=f=440:d=2 "
    @"-c:v libx264 -preset ultrafast -pix_fmt yuv420p -c:a libvorbis");
  VEMediaAsset *vorbis = film(other, 1280, 720, 2.0, nil);
  [manager setSpeed: speed(YES) forAsset: vorbis];
  [manager setAssets: @[ vorbis ] making: YES forOwner: owner];
  PASS(waitUntil(^BOOL { return [manager proxyPathForAsset: vorbis] != nil; },
                 120.0)
       && [said([NSString stringWithFormat:
            @"ffprobe -v error -show_entries format=format_name "
            @"-of csv=p=0 '%@'", [manager proxyPathForAsset: vorbis]])
            rangeOfString: @"matroska"].location != NSNotFound,
       "a film with Vorbis sound gets its proxy in a Matroska file");
  PASS([said([NSString stringWithFormat: sound,
                [manager proxyPathForAsset: vorbis]]) isEqualToString:
         said([NSString stringWithFormat: sound, other])],
       "with its sound bit for bit");
  ofFilm = said([NSString stringWithFormat: times, other]);
  ofProxy = said([NSString stringWithFormat: times,
                           [manager proxyPathForAsset: vorbis]]);
  PASS([ofFilm isEqualToString: ofProxy] && [ofFilm length] > 100,
       "and its pictures at their times");

  /* Never while something plays. */
  NSString *longer = made(@"longer.mp4",
    @"-f lavfi -i testsrc2=s=1920x1080:r=30:d=20 "
    @"-c:v libx264 -preset ultrafast -g 60 -pix_fmt yuv420p");
  VEMediaAsset *large = film(longer, 1920, 1080, 20.0, nil);
  [manager setSpeed: speed(YES) forAsset: large];
  __block BOOL playing = YES;
  manager.busyTest = ^BOOL { return playing; };
  before = [NSTask registeredLaunchCount];
  [manager setAssets: @[ large ] making: YES forOwner: owner];
  spin(1.5);
  PASS([NSTask registeredLaunchCount] == before && manager.isHeld
       && [manager stateOfAsset: large] == VEProxyStateWanted,
       "while something plays no proxy is started");
  playing = NO;
  PASS(waitUntil(^BOOL { return manager.fractionInWork > 0.02; }, 60.0)
       && !manager.isHeld,
       "it starts by itself when that is over, and says how far it is");
  playing = YES;
  [manager look];
  spin(0.3);
  double reached = manager.fractionInWork;
  spin(2.0);
  PASS(manager.isHeld && manager.fractionInWork == reached
       && [manager proxyPathForAsset: large] == nil,
       "it stands still when something plays again (at %.0f %%)",
       reached * 100.0);
  playing = NO;
  PASS(waitUntil(^BOOL { return [manager proxyPathForAsset: large] != nil; },
                 180.0), "and is finished afterwards");
  manager.busyTest = nil;

  /* Stopping. */
  [files removeItemAtPath: [manager proxyPathForAsset: large] error: NULL];
  [manager setAssets: @[ large ] making: YES forOwner: owner];
  PASS(waitUntil(^BOOL { return manager.fractionInWork > 0.02; }, 60.0),
       "a proxy is in work again");
  [manager setAssets: nil making: NO forOwner: owner];
  PASS(waitUntil(^BOOL { return manager.assetInWork == nil; }, 20.0)
       && [manager proxyPathForAsset: large] == nil && partsIn(folder) == 0,
       "when its project goes it is given up, and nothing is left of it");

  /* The folder. */
  PASS([files fileExistsAtPath: old],
       "the proxy of the film that changed is still on the disk");
  age(old, 31);
  [manager prune];
  PASS(![files fileExistsAtPath: old] && [files fileExistsAtPath: proxy],
       "what nobody used for a month is removed, the rest stays");
  NSString *half = [folder stringByAppendingPathComponent:
                             @"0123.mov.1.part"];
  [@"half" writeToFile: half atomically: NO encoding: NSASCIIStringEncoding
                 error: NULL];
  [manager prune];
  PASS([files fileExistsAtPath: half],
       "a proxy half written today may be another program's work");
  age(half, 2);
  [manager prune];
  PASS(![files fileExistsAtPath: half], "one of the day before is removed");
  NSString *first = [manager proxyPathForAsset: vfr];
  NSString *second = [manager proxyPathForAsset: turned];
  age(first, 3);
  age(second, 2);
  [manager setAssets: @[ asset ] making: YES forOwner: owner];
  long long all = 0;
  for (NSString *file in [files contentsOfDirectoryAtPath: folder error: NULL])
    if (![file isEqualToString: @"speeds.plist"])
      all += [[files attributesOfItemAtPath:
      [folder stringByAppendingPathComponent: file] error: NULL] fileSize];
  manager.limitBytes = all - 1;
  [manager prune];
  PASS(![files fileExistsAtPath: first] && [files fileExistsAtPath: second]
       && [files fileExistsAtPath: proxy],
       "over the limit the one longest unused goes, and only that");
  manager.limitBytes = 1;
  [manager prune];
  PASS(![files fileExistsAtPath: second] && [files fileExistsAtPath: proxy],
       "but never the proxy of a project that is open");
  [files removeItemAtPath: [manager proxyPathForAsset: vorbis] error: NULL];
  [manager setAssets: @[ asset, vorbis ] making: YES forOwner: owner];
  spin(1.0);
  PASS([manager stateOfAsset: vorbis] == VEProxyStateFailed
       && manager.assetInWork == nil,
       "and no new proxy is made when the limit is reached");
  manager.limitBytes = 20LL * 1024 * 1024 * 1024;
  age(proxy, 3);
  [manager proxyPathForAsset: asset];
  PASS([[[files attributesOfItemAtPath: proxy error: NULL]
          fileModificationDate] timeIntervalSinceNow] > -60.0,
       "a proxy that is used counts as used today");

  [manager makeAgain];
  PASS(waitUntil(^BOOL { return [manager proxyPathForAsset: vorbis] != nil; },
                 120.0), "with room again the proxy is made");
  filmChanges = 0;
  [manager removeAllProxies];
  spin(1.0);
  PASS([manager proxyPathForAsset: asset] == nil
       && [manager proxyPathForAsset: vorbis] == nil && filmChanges >= 1
       && manager.assetInWork == nil
       && [manager stateOfAsset: asset] == VEProxyStateNotNeeded,
       "removing all proxies removes them, and they are not made again "
       "at once");
  [manager makeAgain];
  PASS([manager stateOfAsset: asset] == VEProxyStateMaking,
       "until that is asked for");
  [manager reset];
  spin(0.5);

  WECleanupFixtures();
  [arp release];
  return 0;
}

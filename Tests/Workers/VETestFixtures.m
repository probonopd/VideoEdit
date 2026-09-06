/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETestFixtures.h"

#import <stdlib.h>
#import <sys/wait.h>
#import <unistd.h>

static NSString *fixtureDir = nil;

static BOOL fileExists(NSString *path)
{
  return [[NSFileManager defaultManager] fileExistsAtPath: path];
}

static void dieOnFailedGeneration(NSString *path)
{
  if (!fileExists(path))
    {
      fprintf(stderr, "FATAL: fixture generation failed for %s\n",
              path.UTF8String);
      exit(2);
    }
}

static NSString *generate(NSString *name, NSString *ffmpegArgs)
{
  NSString *dir = WEFixtureDir();
  NSString *path = [dir stringByAppendingPathComponent: name];
  if (fileExists(path))
    return path;
  NSString *command =
    [NSString stringWithFormat:
          @"ffmpeg -nostdin -loglevel error -y %@ \"%@\"",
          ffmpegArgs, path];
  int status = system(command.UTF8String);
  if (status == -1 || !WIFEXITED(status) || WEXITSTATUS(status) != 0)
    {
      fprintf(stderr, "FATAL: ffmpeg failed: %s\n", command.UTF8String);
      exit(2);
    }
  dieOnFailedGeneration(path);
  return path;
}

NSString *WEFixtureDir(void)
{
  if (fixtureDir)
    return fixtureDir;
  fixtureDir =
    [NSString stringWithFormat: @"/tmp/opencode/w%ld", (long) getpid()];
  [[NSFileManager defaultManager]
        createDirectoryAtPath: fixtureDir
      withIntermediateDirectories: YES
                           attributes: nil
                                error: nil];
  if (!fileExists(fixtureDir))
    {
      fprintf(stderr, "FATAL: cannot create fixture dir %s\n",
              fixtureDir.UTF8String);
      exit(2);
    }
  return fixtureDir;
}

NSString *WEVideoWithSine(void)
{
  return generate(@"sine-video.mp4",
                  @"-f lavfi -i color=c=red:s=320x240:r=25 "
                  @"-f lavfi -i sine=frequency=440:sample_rate=44100 "
                  @"-t 3 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "
                  @"-c:a aac -shortest");
}

NSString *WESilentVideo(void)
{
  return generate(@"silent-video.mp4",
                  @"-f lavfi -i color=c=blue:s=320x240:r=25 "
                  @"-f lavfi -i anullsrc=r=44100:cl=stereo "
                  @"-t 2 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "
                  @"-c:a aac -shortest");
}

NSString *WESineWAV(void)
{
  return generate(@"sine.wav",
                  @"-f lavfi -i sine=frequency=440:duration=2");
}

NSString *WESilenceWAV(void)
{
  return generate(@"silence.wav",
                  @"-f lavfi -i anullsrc=r=44100:cl=mono -t 2");
}

NSString *WEPNG(void)
{
  return generate(@"img.png",
                  @"-f lavfi -i color=c=green:s=64x64:d=1 -frames:v 1");
}

NSString *WECorruptMP4(void)
{
  NSString *path =
    [WEFixtureDir() stringByAppendingPathComponent: @"corrupt.mp4"];
  if (fileExists(path))
    return path;
  NSString *command =
    [NSString stringWithFormat:
          @"dd if=/dev/urandom of=\"%@\" bs=1024 count=7 2>/dev/null",
          path];
  int status = system(command.UTF8String);
  if (status == -1 || !WIFEXITED(status) || WEXITSTATUS(status) != 0)
    {
      fprintf(stderr, "FATAL: dd failed for corrupt fixture\n");
      exit(2);
    }
  dieOnFailedGeneration(path);
  return path;
}

void WECleanupFixtures(void)
{
  if (!fixtureDir)
    return;
  [[NSFileManager defaultManager] removeItemAtPath: fixtureDir error: nil];
  fixtureDir = nil;
}

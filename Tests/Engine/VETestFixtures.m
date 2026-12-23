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
  NSString *dir = VETestFixtureDir();
  NSString *path = [dir stringByAppendingPathComponent: name];
  if (fileExists(path))
    return path;
  NSString *command =
    [NSString stringWithFormat:
          @"ffmpeg -nostdin -loglevel error -y %@ \"%@\"",
          ffmpegArgs, path];
  if (!VETestRunShell(command))
    {
      fprintf(stderr, "FATAL: ffmpeg failed: %s\n", command.UTF8String);
      exit(2);
    }
  dieOnFailedGeneration(path);
  return path;
}

NSString *VETestFixtureDir(void)
{
  if (fixtureDir)
    return fixtureDir;
  fixtureDir =
    [NSString stringWithFormat: @"/tmp/opencode/t%ld", (long) getpid()];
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

NSString *VETestRedMP4(void)
{
  /* Silent stereo track included so audio-bearing exports are exercised
   * end to end just like real user footage. */
  return generate(@"red.mp4",
                  @"-f lavfi -i color=c=red:s=320x240:r=25 "
                  @"-f lavfi -i anullsrc=r=44100:cl=stereo "
                  @"-t 2 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "
                  @"-c:a aac -shortest");
}

NSString *VETestRampMP4(void)
{
  return generate(@"ramp.mp4",
                  @"-f lavfi -i color=c=black:s=160x120:r=25 -t 4 "
                  @"-vf \"geq=lum='min(250,T*60)':cb=128:cr=128\" "
                  @"-c:v libx264 -preset ultrafast -pix_fmt yuv420p");
}

NSString *VETestBlueMP4(void)
{
  return generate(@"blue.mp4",
                  @"-f lavfi -i color=c=blue:s=320x240:r=25 "
                  @"-f lavfi -i anullsrc=r=44100:cl=stereo "
                  @"-t 2 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "
                  @"-c:a aac -shortest");
}

NSString *VETestWAV(void)
{
  return generate(@"sine.wav",
                  @"-f lavfi -i sine=frequency=440:duration=2");
}

NSString *VETestToneMP4(void)
{
  return generate(@"tone.mp4",
                  @"-f lavfi -i testsrc2=s=320x180:r=25 "
                  @"-f lavfi -i sine=frequency=440:sample_rate=48000 "
                  @"-t 4 -af volume=2 -ac 2 "
                  @"-c:v libx264 -preset ultrafast -crf 16 -g 5 "
                  @"-vf scale=out_color_matrix=bt709 -pix_fmt yuv420p "
                  @"-colorspace bt709 -c:a pcm_s16le -f mov");
}

NSString *VETestSineWAV(int hertz, double amplitude)
{
  return generate([NSString stringWithFormat: @"sine-%d-%d.wav", hertz,
                            (int)lround(amplitude * 1000.0)],
                  [NSString stringWithFormat:
                    @"-f lavfi -i \"aevalsrc=%f*sin(2*PI*%d*t)"
                    @"|%f*sin(2*PI*%d*t):c=stereo:s=48000:d=4\" "
                    @"-c:a pcm_f32le", amplitude, hertz, amplitude, hertz]);
}

NSString *VETestCornersMP4(void)
{
  return generate(@"corners.mp4",
                  @"-f lavfi -i \"color=red:s=320x180:r=25,"
                  @"drawbox=160:0:160:90:lime:fill,"
                  @"drawbox=0:90:160:90:blue:fill,"
                  @"drawbox=160:90:160:90:yellow:fill\" "
                  @"-f lavfi -i sine=frequency=440:sample_rate=48000 "
                  @"-t 4 -af volume=2 -ac 2 "
                  @"-c:v libx264 -preset ultrafast -crf 10 -g 5 "
                  @"-vf scale=out_color_matrix=bt709 -pix_fmt yuv420p "
                  @"-colorspace bt709 -c:a pcm_s16le -f mov");
}

NSString *VETestGreyMP4(void)
{
  return generate(@"grey.mp4",
                  @"-f lavfi -i color=0x666666:s=320x180:r=25 -t 4 "
                  @"-vf scale=out_color_matrix=bt709 -c:v libx264 "
                  @"-preset ultrafast -crf 10 -g 5 -colorspace bt709 "
                  @"-pix_fmt yuv420p -an");
}

NSString *VETestShapeMP4(int width, int height)
{
  return generate([NSString stringWithFormat: @"white%dx%d.mp4", width, height],
                  [NSString stringWithFormat:
                    @"-f lavfi -i color=white:s=%dx%d:r=25 -t 4 "
                    @"-c:v libx264 -preset ultrafast -crf 10 -g 5 "
                    @"-pix_fmt yuv420p -an", width, height]);
}

NSString *VETestRampsMP4(int width, int height)
{
  return generate([NSString stringWithFormat: @"ramps%dx%d.mp4", width,
                                              height],
                  [NSString stringWithFormat:
                    @"-f lavfi -i \"color=black:s=%dx%d:r=5,format=gbrp,"
                    @"geq=r='255*X/W':g='255*Y/H':b=128\" -t 4 "
                    @"-vf fps=25,scale=out_color_matrix=bt709 -c:v libx264 "
                    @"-crf 12 -pix_fmt yuv420p -colorspace bt709 -f mov",
                    width, height]);
}

NSString *VETestShakyMP4(void)
{
  return generate(@"shaky.mp4",
                  @"-f lavfi -i \"testsrc2=s=400x240:r=25,"
                  @"trim=end_frame=1,loop=99:1,setpts=N/25/TB,"
                  @"crop=320:180:40+8*sin(n*1.3):30+6*cos(n*1.7)\" "
                  @"-t 4 -c:v libx264 -preset ultrafast -crf 10 -g 5 "
                  @"-pix_fmt yuv420p -an");
}

NSString *VETestLoudQuietWAV(void)
{
  return generate(@"loudquiet.wav",
                  @"-f lavfi -i \"aevalsrc=0.5*sin(2*PI*440*t)"
                  @"*if(lt(t\\,1)\\,1\\,0.05):s=48000:d=4\" "
                  @"-ac 2 -c:a pcm_s16le");
}

NSString *VETestBurstWAV(void)
{
  return generate(@"burst.wav",
                  @"-f lavfi -i \"aevalsrc=0.5*(random(0)*2-1)"
                  @"*between(t\\,0.5\\,0.6):s=48000:d=4\" "
                  @"-ac 2 -c:a pcm_s16le");
}

NSString *VETestNoiseWAV(int seed, double delaySeconds)
{
  NSString *name = [NSString stringWithFormat: @"noise-%d-%.3f.wav",
                             seed, delaySeconds];
  NSString *args = [NSString stringWithFormat:
    @"-f lavfi -i anoisesrc=d=6:c=pink:r=16000:a=0.5:seed=%d "
    @"-af adelay=%.0f,atrim=0:6 -ac 1", seed, delaySeconds * 1000.0];
  return generate(name, args);
}

NSString *VETestPNG(void)
{
  return generate(@"img.png",
                  @"-f lavfi -i color=c=green:s=64x64:d=1 -frames:v 1");
}

void VETestCleanupFixtures(void)
{
  if (!fixtureDir)
    return;
  [[NSFileManager defaultManager] removeItemAtPath: fixtureDir error: nil];
  fixtureDir = nil;
}

NSBitmapImageRep *VETestBitmapOf(NSImage *image)
{
  for (NSImageRep *rep in image.representations)
    if ([rep isKindOfClass: [NSBitmapImageRep class]])
      return (NSBitmapImageRep *) rep;
  return nil;
}

double VETestMeanLuminance(NSImage *image)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  if (!rep)
    return -1.0;
  unsigned char *px = rep.bitmapData;
  NSInteger w = rep.pixelsWide;
  NSInteger h = rep.pixelsHigh;
  NSInteger bpr = rep.bytesPerRow;
  NSInteger spp = rep.samplesPerPixel;
  if (!px || w < 1 || h < 1)
    return -1.0;
  double total = 0.0;
  for (NSInteger y = 0; y < h; y++)
    {
      unsigned char *row = px + y * bpr;
      for (NSInteger x = 0; x < w; x++)
        {
          const unsigned char *p = row + x * spp;
          total += 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2];
        }
    }
  return total / (double) (w * h);
}

BOOL VETestHasBrightCenterPixel(NSImage *image)
{
  NSBitmapImageRep *rep = VETestBitmapOf(image);
  if (!rep || !rep.bitmapData)
    return NO;
  NSInteger x0 = rep.pixelsWide / 4;
  NSInteger x1 = x0 + rep.pixelsWide / 2;
  NSInteger y0 = rep.pixelsHigh / 3;
  NSInteger y1 = rep.pixelsHigh - rep.pixelsHigh / 3;
  for (NSInteger y = y0; y < y1; y++)
    for (NSInteger x = x0; x < x1; x++)
      {
        NSColor *c = [rep colorAtX: x y: y];
        if (c && c.redComponent > 0.78 && c.greenComponent > 0.78
            && c.blueComponent > 0.78)
          return YES;
      }
  return NO;
}

BOOL VETestRunShell(NSString *command)
{
  int status = system(command.UTF8String);
  return status != -1 && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

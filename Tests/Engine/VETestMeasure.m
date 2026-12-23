/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETestMeasure.h"
#import "VETestFixtures.h"

#import <math.h>
#import <objc/runtime.h>
#import <stdlib.h>

#include <framework/mlt.h>

#import "../../Engine/VEExportTask.h"
#import "../../Engine/VEMLTEngine.h"
#import "../../Model/VEProject.h"
#import "../../Model/VEProjectSettings.h"
#import "../../Model/VETimeline.h"
#include "../VETestShell.h"

NSString * const VETestTimeoutKey = @"timeout";

static const int kRate = 48000;

/* The engine shows no MLT types, so the test takes the graph out of it. */
static mlt_tractor graphOf(VEMLTEngine *engine)
{
  Ivar ivar = class_getInstanceVariable([VEMLTEngine class], "_tractor");
  if (ivar == NULL)
    {
      fprintf(stderr, "FATAL: the engine has no _tractor any more\n");
      exit(2);
    }
  return *(mlt_tractor *)((char *)engine + ivar_getOffset(ivar));
}

void VETestFreeSound(VETestSound sound)
{
  free(sound.samples);
}

VETestSound VETestEngineSound(VEMLTEngine *engine, double start,
                              double seconds, int channel)
{
  VETestSound sound = { NULL, 0 };
  double duration = [engine duration];   // builds the graph if it is stale
  mlt_tractor tractor = graphOf(engine);
  if (tractor == NULL)
    return sound;
  mlt_producer producer = MLT_TRACTOR_PRODUCER(tractor);
  double fps = mlt_producer_get_length(producer) / duration;
  int first = (int)lround(start * fps);
  int frames = (int)lround(seconds * fps);
  sound.samples = malloc(sizeof(double) * (size_t)((seconds + 1.0) * kRate));

  for (int i = 0; i < frames; i++)
    {
      mlt_producer_seek(producer, first + i);
      mlt_frame frame = NULL;
      if (mlt_service_get_frame(MLT_TRACTOR_SERVICE(tractor), &frame, 0) != 0)
        break;
      mlt_audio_format format = mlt_audio_f32le;
      int frequency = kRate;
      int channels = 2;
      int count = mlt_audio_calculate_frame_samples(fps, frequency, first + i);
      float *audio = NULL;
      mlt_frame_get_audio(frame, (void **)&audio, &format, &frequency,
                          &channels, &count);
      if (audio != NULL && format == mlt_audio_f32le && frequency == kRate)
        for (int s = 0; s < count; s++)
          sound.samples[sound.count++] =
            audio[s * channels + MIN(channel, channels - 1)];
      mlt_frame_close(frame);
    }
  return sound;
}

/* A command's output as data. */
static NSData *outputOf(NSString *command)
{
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  int code = VETestShell([[NSString stringWithFormat: @"(%@\n) > '%@'",
    command, path] UTF8String]);
  NSData *data = code == 0 ? [NSData dataWithContentsOfFile: path] : nil;
  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  return data;
}

VETestSound VETestFileSound(NSString *path)
{
  VETestSound sound = { NULL, 0 };
  NSData *data = outputOf([NSString stringWithFormat:
    @"ffmpeg -nostdin -loglevel error -i \"%@\" -vn -af pan=mono\\|c0=c0 "
    @"-ar %d -f f32le -", path, kRate]);
  const float *samples = [data bytes];
  sound.count = [data length] / sizeof(float);
  sound.samples = malloc(sizeof(double) * (size_t)(sound.count + 1));
  for (NSInteger i = 0; i < sound.count; i++)
    sound.samples[i] = samples[i];
  return sound;
}

VETestSound VETestPartOfSound(VETestSound sound, double start, double seconds)
{
  VETestSound part = { NULL, 0 };
  NSInteger first = MIN((NSInteger)(start * kRate), sound.count);
  part.count = MIN((NSInteger)(seconds * kRate), sound.count - first);
  part.samples = malloc(sizeof(double) * (size_t)(part.count + 1));
  for (NSInteger i = 0; i < part.count; i++)
    part.samples[i] = sound.samples[first + i];
  return part;
}

double VETestLevel(VETestSound sound)
{
  double sum = 0.0;
  for (NSInteger i = 0; i < sound.count; i++)
    sum += sound.samples[i] * sound.samples[i];
  return sound.count > 0 ? sqrt(sum / sound.count) : 0.0;
}

double VETestLevelOfFrequency(VETestSound sound, double hertz)
{
  if (sound.count == 0)
    return 0.0;
  double step = 2.0 * M_PI * hertz / kRate;
  double re = 0.0, im = 0.0;
  for (NSInteger i = 0; i < sound.count; i++)
    {
      /* A window, so a strong tone does not leak into its neighbours. */
      double window = 1.0 - cos(2.0 * M_PI * i / sound.count);
      re += sound.samples[i] * window * cos(step * i);
      im += sound.samples[i] * window * sin(step * i);
    }
  return sqrt(2.0 * (re * re + im * im)) / sound.count;
}

double VETestPitch(VETestSound sound)
{
  double best = 0.0, bestLevel = -1.0;
  VETestSound part = sound;
  part.count = MIN(part.count, kRate / 2);
  for (double hertz = 100.0; hertz <= 2000.0; hertz += 4.0)
    {
      double level = VETestLevelOfFrequency(part, hertz);
      if (level > bestLevel)
        {
          bestLevel = level;
          best = hertz;
        }
    }
  return best;
}

NSString *VETestExport(VEProject *project, NSString *name,
                       NSDictionary *settings, NSError **error)
{
  NSString *path =
    [VETestFixtureDir() stringByAppendingPathComponent: name];
  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];

  NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary: @{
    VEExportWidthKey: @(project.settings.width),
    VEExportHeightKey: @(project.settings.height),
    VEExportFPSKey: @(project.settings.fps),
    VEExportVideoBitrateKey: @4000
  }];
  [all addEntriesFromDictionary: settings ?: @{}];
  NSString *xml =
    [VEMLTEngine exportXMLStringForProject: project
                                     width: [all[VEExportWidthKey] intValue]
                                    height: [all[VEExportHeightKey] intValue]
                                       fps: [all[VEExportFPSKey] doubleValue]
                                     error: error];
  if (xml == nil)
    return nil;

  __block BOOL done = NO;
  __block NSError *failure = nil;
  VEExportTask *task =
    [[VEExportTask alloc] initWithXMLString: xml
                                  outputURL: [NSURL fileURLWithPath: path]
                                   settings: all];
  task.completionHandler = ^(NSURL *url, NSError *e) {
    failure = [e retain];
    done = YES;
  };
  [task start];
  NSNumber *timeout = settings[VETestTimeoutKey] ?: @240;
  NSDate *deadline =
    [NSDate dateWithTimeIntervalSinceNow: [timeout doubleValue]];
  while (!done && [deadline timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
  [task release];
  if (error != NULL && failure != nil)
    *error = [[failure retain] autorelease];
  [failure release];
  return done && failure == nil ? path : nil;
}

NSData *VETestFilePicture(NSString *path, double time, int width, int height)
{
  return outputOf([NSString stringWithFormat:
    @"ffmpeg -nostdin -loglevel error -ss %.3f -i \"%@\" -frames:v 1 "
    @"-vf scale=%d:%d:in_color_matrix=bt709 -pix_fmt rgb24 -f rawvideo -",
    time, path, width, height]);
}

NSData *VETestEnginePicture(VEMLTEngine *engine, double time, int width,
                            int height)
{
  [engine setPreviewSize: NSMakeSize(width, height)];
  NSBitmapImageRep *rep =
    VETestBitmapOf([engine renderFrameAtTime: time]);
  if (rep == nil)
    return nil;
  NSMutableData *data =
    [NSMutableData dataWithLength: (NSUInteger)(width * height * 3)];
  unsigned char *out = [data mutableBytes];
  for (int y = 0; y < height && y < rep.pixelsHigh; y++)
    {
      const unsigned char *row = rep.bitmapData + y * rep.bytesPerRow;
      for (int x = 0; x < width && x < rep.pixelsWide; x++)
        memcpy(out + (y * width + x) * 3, row + x * rep.samplesPerPixel, 3);
    }
  return data;
}

double VETestPictureDifference(NSData *a, NSData *b)
{
  if (a == nil || [a length] != [b length] || [a length] == 0)
    return 255.0;
  const unsigned char *p = [a bytes];
  const unsigned char *q = [b bytes];
  double sum = 0.0;
  for (NSUInteger i = 0; i < [a length]; i++)
    sum += abs((int)p[i] - (int)q[i]);
  return sum / [a length];
}

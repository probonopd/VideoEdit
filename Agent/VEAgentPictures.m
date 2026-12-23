/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentPictures.h"
#import "VEAgentSupport.h"

#import <AppKit/AppKit.h>
#import "VEBackgroundTask.h"
#import "VEMLTEngine.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimecode.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VEClip.h"

#include <errno.h>
#include <math.h>
#include <signal.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __linux__
#include <sys/syscall.h>
#endif

/* More are not kept: they show what is on the user's screen. */
static const NSUInteger kPicturesKept = 40;

static NSString * const kDirectoryPrefix = @"VideoEdit-Pictures-";

/* Digits, a colon and a point, seven rows of five dots each, the leftmost
 * dot in the highest bit. Text cannot be drawn on this thread. */
static const unsigned char kDots[12][7] = {
  { 14, 17, 19, 21, 25, 17, 14 }, { 4, 12, 4, 4, 4, 4, 14 },
  { 14, 17, 1, 2, 4, 8, 31 }, { 31, 2, 4, 2, 1, 17, 14 },
  { 2, 6, 10, 18, 31, 2, 2 }, { 31, 16, 30, 1, 1, 17, 14 },
  { 6, 8, 16, 30, 17, 17, 14 }, { 31, 1, 2, 4, 8, 8, 8 },
  { 14, 17, 17, 14, 17, 17, 14 }, { 14, 17, 17, 15, 1, 2, 12 },
  { 0, 12, 12, 0, 12, 12, 0 }, { 0, 0, 0, 0, 0, 12, 12 }
};
static const int kDotSize = 2;
static const int kCaptionHeight = 7 * 2 + 6;
static const int kMargin = 6;

/* A picture of 8 bit RGB. */
@interface VEAgentCanvas : NSObject
{
@public
  int _width, _height;
  NSMutableData *_pixels;
}
@end

@implementation VEAgentCanvas

+ (instancetype)canvasWithWidth:(int)width height:(int)height
{
  VEAgentCanvas *canvas = [[self new] autorelease];
  canvas->_width = width;
  canvas->_height = height;
  canvas->_pixels =
    [[NSMutableData alloc] initWithLength: (NSUInteger)width * height * 3];
  return canvas;
}

- (void)dealloc
{
  [_pixels release];
  [super dealloc];
}

- (unsigned char *)rowAt:(int)y
{
  return (unsigned char *)[_pixels mutableBytes] + (size_t)y * _width * 3;
}

/* The part of a picture of the engine that begins at left and top. */
- (void)copyPicture:(NSBitmapImageRep *)picture fromX:(int)left y:(int)top
              width:(int)width height:(int)height toX:(int)x y:(int)y
{
  const unsigned char *source = [picture bitmapData];
  NSInteger stride = [picture bytesPerRow];
  NSInteger samples = [picture samplesPerPixel];
  for (int row = 0; row < height; row++)
    {
      const unsigned char *from =
        source + (top + row) * stride + left * samples;
      unsigned char *to = [self rowAt: y + row] + x * 3;
      for (int i = 0; i < width; i++, from += samples, to += 3)
        memcpy (to, from, 3);
    }
}

- (void)writeText:(NSString *)text atX:(int)x y:(int)y
{
  for (NSUInteger i = 0; i < [text length]; i++, x += 6 * kDotSize)
    {
      unichar letter = [text characterAtIndex: i];
      int sign = letter == ':' ? 10 : letter == '.' ? 11
        : letter >= '0' && letter <= '9' ? letter - '0' : -1;
      if (sign < 0 || x + 5 * kDotSize > _width)
        continue;
      for (int row = 0; row < 7 * kDotSize; row++)
        for (int column = 0; column < 5 * kDotSize; column++)
          if (kDots[sign][row / kDotSize] >> (4 - column / kDotSize) & 1)
            memset ([self rowAt: y + row] + (x + column) * 3, 255, 3);
    }
}

- (NSData *)PNG
{
  unsigned char *planes[] = { [_pixels mutableBytes], NULL, NULL, NULL, NULL };
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithBitmapDataPlanes: planes pixelsWide: _width pixelsHigh: _height
               bitsPerSample: 8 samplesPerPixel: 3 hasAlpha: NO isPlanar: NO
              colorSpaceName: NSCalibratedRGBColorSpace
                 bytesPerRow: (NSInteger)_width * 3
                bitsPerPixel: 24] autorelease];
  return [rep representationUsingType: NSPNGFileType properties: @{}];
}

@end

@implementation VEAgentPictures

#pragma mark - Files

static NSString *directory = nil;
static NSMutableArray<NSString *> *files = nil;

/* What an application that did not end in good order has left behind. */
+ (void)removeLeftoversIn:(NSString *)parent
{
  NSFileManager *fm = [NSFileManager defaultManager];
  for (NSString *name in [fm contentsOfDirectoryAtPath: parent error: NULL])
    {
      if (![name hasPrefix: kDirectoryPrefix])
        continue;
      int owner = [[name substringFromIndex: [kDirectoryPrefix length]]
                    intValue];
      if (owner > 0 && kill (owner, 0) != 0 && errno == ESRCH)
        [fm removeItemAtPath: [parent stringByAppendingPathComponent: name]
                       error: NULL];
    }
}

+ (NSString *)directory
{
  @synchronized (self)
    {
      if (directory != nil)
        return [[directory retain] autorelease];
      NSString *parent = NSTemporaryDirectory ();
      [self removeLeftoversIn: parent];
      NSString *pattern = [parent stringByAppendingPathComponent:
        [NSString stringWithFormat: @"%@%d-XXXXXX", kDirectoryPrefix,
                  (int)getpid ()]];
      char path[PATH_MAX];
      if (![pattern getFileSystemRepresentation: path
                                       maxLength: sizeof (path)])
        [NSException raise: NSGenericException
                    format: @"The path %@ is too long", pattern];
      if (mkdtemp (path) == NULL)
        [NSException raise: NSGenericException
                    format: @"The directory %@ cannot be made: %s", pattern,
                            strerror (errno)];
      directory = [[NSString alloc] initWithUTF8String: path];
      files = [NSMutableArray new];
      return directory;
    }
}

+ (void)removeDirectory
{
  @synchronized (self)
    {
      if (directory == nil)
        return;
      [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
      [directory release];
      directory = nil;
      [files release];
      files = nil;
    }
}

+ (NSString *)writeCanvas:(VEAgentCanvas *)canvas named:(NSString *)name
                    error:(NSError **)error
{
  @synchronized (self)
    {
      static unsigned long number = 0;
      NSString *path = [[self directory] stringByAppendingPathComponent:
        [NSString stringWithFormat: @"%@-%lu.png", name, ++number]];
      if (![[canvas PNG] writeToFile: path options: 0 error: error])
        return nil;
      [files addObject: path];
      while ([files count] > kPicturesKept)
        {
          [[NSFileManager defaultManager] removeItemAtPath: files[0]
                                                     error: NULL];
          [files removeObjectAtIndex: 0];
        }
      return path;
    }
}

#pragma mark - The engine

/* Held by who has an engine. */
static NSLock *turn = nil;
static volatile BOOL ends = NO;

+ (void)initialize
{
  if (self != [VEAgentPictures class])
    return;
  turn = [NSLock new];
  [[NSNotificationCenter defaultCenter]
    addObserver: self selector: @selector (applicationEnds)
           name: NSApplicationWillTerminateNotification object: nil];
}

static BOOL isOver (VEBackgroundTask *task)
{
  return ends || [task isCancelled];
}

/* The library behind the engine closes itself with the application, and an
 * engine that is still at work then crashes. It may be waiting for a title
 * that this thread draws, so the run loop goes on; what takes longer than
 * these seconds is not waited for. */
+ (void)applicationEnds
{
  ends = YES;
  NSDate *late = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (![turn tryLock])
    {
      if ([late timeIntervalSinceNow] < 0.0)
        {
          NSLog (@"A picture of the film is still being made at the end");
          break;
        }
      [NSTimer scheduledTimerWithTimeInterval: 0.02 target: [NSDate class]
                                     selector: @selector (date) userInfo: nil
                                      repeats: NO];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
    }
  [self removeDirectory];
}

/* Somebody may be watching the film meanwhile. */
static void StepBack (void)
{
#ifdef __linux__
  /* Here the threads of a program each have a priority of their own, and
   * those that decode take it over from this one. */
  setpriority (PRIO_PROCESS, (id_t)syscall (SYS_gettid), 10);
#endif
}

/* Drawing hundreds of titles and opening files for pictures that do not show
 * them takes longer than the pictures. The storyline stays, as its clips
 * have their places from each other, and so does what ends the film. */
+ (void)removeFrom:(VEProject *)film
         unseenAt:(NSArray<NSNumber *> *)times
{
  double end = film.timeline.totalDuration;
  double frame = 1.0 / film.settings.fps;
  for (VETrack *track in film.timeline.tracks)
    {
      if (track.kind == VETrackKindMain)
        continue;
      for (VEClip *clip in [NSArray arrayWithArray: track.clips])
        {
          BOOL needed = clip.timelineEnd > end - frame;
          for (NSNumber *time in times)
            if ([time doubleValue] > clip.timelineStart - frame
                && [time doubleValue] < clip.timelineEnd + frame)
              needed = YES;
          if (!needed)
            [track removeClip: clip];
        }
    }
}

/* Calls the block with an engine that shows the film at these times, and
 * with no other call at the same moment: one film after the other needs
 * memory once. */
+ (BOOL)withFilm:(NSDictionary *)plist at:(NSArray<NSNumber *> *)times
            size:(NSSize)size
            task:(VEBackgroundTask *)task error:(NSError **)error
             run:(BOOL (^)(VEMLTEngine *engine))run
{
  while (![turn tryLock])
    {
      if (isOver (task))
        return NO;
      usleep (20000);
    }
  StepBack ();
  BOOL done = NO;
  VEProject *film = [VEProject projectWithPlist: plist];
  [self removeFrom: film unseenAt: times];
  VEMLTEngine *engine = [VEMLTEngine new];
  engine.useProxies = NO;
  [engine setPreviewSize: size];
  if (!isOver (task)
      && [engine synchronizeWithProject: film error: error])
    done = run (engine);
  [engine release];
  [film release];
  [turn unlock];
  return done;
}

+ (NSBitmapImageRep *)pictureOfEngine:(VEMLTEngine *)engine
                               atTime:(double)time error:(NSError **)error
{
  NSImage *image = [engine renderFrameAtTime: time];
  NSBitmapImageRep *rep =
    (NSBitmapImageRep *)[[image representations] firstObject];
  if (rep == nil && error != NULL)
    *error = [engine graphError] ?: VEAgentError (VEAgentErrorOperation,
      @"The picture at %.3f seconds could not be made.", time);
  return rep;
}

#pragma mark - Pictures

+ (NSDictionary *)pictureOfFilm:(NSDictionary *)plist
                         atTime:(double)time
                           area:(NSRect)area
                          width:(int)width
                           task:(VEBackgroundTask *)task
                          error:(NSError **)error
{
  __block NSDictionary *answer = nil;
  VEProjectSettings *settings = [VEProjectSettings
    settingsWithSerializedRepresentation: plist[@"settings"]];
  double scale = width / (NSWidth (area) * settings.width);
  NSSize size = NSMakeSize (ceil (settings.width * scale),
                            ceil (settings.height * scale));
  [self withFilm: plist at: @[ @(time) ] size: size task: task error: error
             run: ^BOOL (VEMLTEngine *engine) {
    NSBitmapImageRep *rep = [self pictureOfEngine: engine atTime: time
                                            error: error];
    if (rep == nil)
      return NO;
    int wide = (int)[rep pixelsWide], high = (int)[rep pixelsHigh];
    int left = MIN (wide - 1, (int)lround (NSMinX (area) * wide));
    int top = MIN (high - 1, (int)lround (NSMinY (area) * high));
    int partWide = MAX (1, MIN (wide - left,
                                (int)lround (NSWidth (area) * wide)));
    int partHigh = MAX (1, MIN (high - top,
                                (int)lround (NSHeight (area) * high)));
    VEAgentCanvas *canvas = [VEAgentCanvas canvasWithWidth: partWide
                                                    height: partHigh];
    [canvas copyPicture: rep fromX: left y: top width: partWide
                 height: partHigh toX: 0 y: 0];
    NSString *path = [self writeCanvas: canvas named: @"picture"
                                 error: error];
    if (path == nil)
      return NO;
    answer = [@{ @"path": path, @"mimeType": @"image/png",
      @"width": @(partWide), @"height": @(partHigh),
      @"time": VEAgentRounded (time, 3),
      @"timecode": [VETimecode stringFromSeconds: time fps: settings.fps],
      @"area": @{ @"x": VEAgentRounded (NSMinX (area), 4),
                  @"y": VEAgentRounded (NSMinY (area), 4),
                  @"width": VEAgentRounded (NSWidth (area), 4),
                  @"height": VEAgentRounded (NSHeight (area), 4) } } retain];
    return YES;
  }];
  return [answer autorelease];
}

static NSString *Caption (NSUInteger number, double time)
{
  long tenths = lround (time * 10.0);
  return [NSString stringWithFormat: @"%lu  %ld:%02ld.%ld",
    (unsigned long)number, tenths / 600, tenths / 10 % 60, tenths % 10];
}

+ (NSDictionary *)sheetOfFilm:(NSDictionary *)plist
                      atTimes:(NSArray<NSNumber *> *)times
                        width:(int)width
                         task:(VEBackgroundTask *)task
                     progress:(void (^)(double done))progress
                        error:(NSError **)error
{
  __block NSDictionary *answer = nil;
  VEProjectSettings *settings = [VEProjectSettings
    settingsWithSerializedRepresentation: plist[@"settings"]];
  /* Even numbers, as the engine gives them. */
  int wide = width & ~1;
  int high =
    MAX (16, (int)lround ((double)wide * settings.height / settings.width))
      & ~1;
  int count = (int)[times count];
  int columns = (int)ceil (sqrt (count));
  int rows = (count + columns - 1) / columns;
  int stepX = wide + kMargin, stepY = high + kCaptionHeight + kMargin;
  [self withFilm: plist at: times size: NSMakeSize (wide, high) task: task
           error: error run: ^BOOL (VEMLTEngine *engine) {
    VEAgentCanvas *canvas = [VEAgentCanvas
      canvasWithWidth: columns * stepX + kMargin
               height: rows * stepY + kMargin];
    memset ([canvas->_pixels mutableBytes], 40, [canvas->_pixels length]);
    NSMutableArray *places = [NSMutableArray array];
    for (int i = 0; i < count; i++)
      {
        if (isOver (task))
          return NO;
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        double time = [times[i] doubleValue];
        NSError *problem = nil;
        NSBitmapImageRep *rep = [self pictureOfEngine: engine atTime: time
                                                error: &problem];
        int x = kMargin + i % columns * stepX;
        int y = kMargin + i / columns * stepY;
        if (rep != nil)
          {
            [canvas copyPicture: rep fromX: 0 y: 0
                          width: MIN (wide, (int)[rep pixelsWide])
                         height: MIN (high, (int)[rep pixelsHigh])
                            toX: x y: y];
            [canvas writeText: Caption (i + 1, time) atX: x y: y + high + 3];
            [places addObject: @{ @"number": @(i + 1),
                                  @"time": VEAgentRounded (time, 3) }];
            if (progress != NULL)
              progress ((i + 1.0) / count);
          }
        [problem retain];
        [pool release];
        [problem autorelease];
        if (problem != nil)
          {
            if (error != NULL)
              *error = problem;
            return NO;
          }
      }
    NSString *path = [self writeCanvas: canvas named: @"sheet" error: error];
    if (path == nil)
      return NO;
    answer = [@{ @"path": path, @"mimeType": @"image/png",
      @"width": @(canvas->_width), @"height": @(canvas->_height),
      @"columns": @(columns), @"pictures": places } retain];
    return YES;
  }];
  return [answer autorelease];
}

@end

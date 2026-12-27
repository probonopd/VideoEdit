/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The preview played ten pictures a second whatever the film had. It shows
 * every frame of the film when the engine can deliver them, makes the
 * picture coarser when it cannot, and leaves out frames only then.
 */

#import <AppKit/AppKit.h>
#import <unistd.h>
#import "Testing.h"
#import "VEMediaEngine.h"
#import "ViewerController.h"

@interface ViewerController (PlayheadAccess)
- (void)setPosition:(double)position;
@end

/* An engine whose pictures take a set time: a part that is always the same
 * and a part for every pixel. */
@interface SlowEngine : NSObject <VEMediaEngine>
{
@public
  double fixedSeconds;
  double fullSeconds;
  NSSize size;
  NSSize smallest;
  double volume;
  NSMutableArray<NSNumber *> *frames;
  double soundSeconds;   /* what opening the sound takes */
}
@end

@implementation SlowEngine
- (instancetype)init
{
  self = [super init];
  frames = [NSMutableArray new];
  smallest = NSMakeSize(10000, 10000);
  return self;
}
- (void)dealloc
{
  [frames release];
  [super dealloc];
}
- (BOOL)synchronizeWithProject:(VEProject *)project error:(NSError **)error
{
  (void)project;
  (void)error;
  return YES;
}
- (NSImage *)renderFrameAtTime:(double)seconds
{
  double pixels = size.width * size.height / (640.0 * 360.0);
  usleep((useconds_t)((fixedSeconds + fullSeconds * pixels) * 1e6));
  long frame = lround(floor(seconds * 25.0 + 0.001));
  [frames addObject: @(frame)];
  return [[[NSImage alloc] initWithSize: size] autorelease];
}
- (double)duration { return 60.0; }
- (double)frameRate { return 25.0; }
- (void)setPreviewSize:(NSSize)newSize
{
  size = newSize;
  smallest.width = MIN(smallest.width, size.width);
}
- (NSArray<NSNumber *> *)audioFrequencyBandsAtTime:(double)seconds
{
  (void)seconds;
  return nil;
}
- (NSString *)mltXMLString { return nil; }
- (NSImage *)renderPiPFrameAtTime:(double)seconds
{
  (void)seconds;
  return nil;
}
- (BOOL)startAudioPlaybackAtTime:(double)seconds
{
  (void)seconds;
  usleep((useconds_t)(soundSeconds * 1e6));
  return NO;
}
- (void)setPlaybackVolume:(double)newVolume { volume = newVolume; }
- (void)stopAudioPlayback {}
@end

/* Plays for so long and returns the number of different frames shown. */
static NSUInteger play(SlowEngine *engine, ViewerController *viewer,
                       double seconds)
{
  [viewer showTimelineAtTime: 0.0];
  [engine->frames removeAllObjects];
  engine->smallest = NSMakeSize(10000, 10000);
  [viewer togglePlayPause: nil];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([end timeIntervalSinceNow] > 0.0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: end];
  NSUInteger shown = [[NSSet setWithArray: engine->frames] count];
  [viewer togglePlayPause: nil];
  return shown;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  ViewerController *viewer = [ViewerController new];
  SlowEngine *engine = [SlowEngine new];
  [viewer setEngine: engine];
  NSWindow *window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, 640, 440)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: NO];
  [[viewer view] setFrame: [[window contentView] bounds]];
  [[window contentView] addSubview: [viewer view]];
  [window orderFront: nil];

  engine->fixedSeconds = 0.005;
  NSUInteger shown = play(engine, viewer, 2.0);
  double width = engine->size.width;
  PASS(shown >= 44, "a fast engine shows every frame (%lu of 50)",
       (unsigned long)shown);
  PASS([engine->frames count] <= shown + 2, "and each of them once (%lu)",
       (unsigned long)[engine->frames count]);
  PASS(engine->smallest.width == width, "at full size (%.0f)", width);

  /* 60 ms for a full picture, 15 for one of half the size. */
  engine->fixedSeconds = 0.0;
  engine->fullSeconds = 0.06 * 640.0 * 360.0
    / (engine->size.width * engine->size.height);
  shown = play(engine, viewer, 3.0);
  PASS(engine->smallest.width < width && shown >= 60,
       "a slow one gets a smaller picture before frames are left out "
       "(%.0f of %.0f, %lu of 75)", engine->smallest.width, width,
       (unsigned long)shown);
  PASS(engine->size.width == width,
       "and the picture that stands still is full again (%.0f)",
       engine->size.width);

  /* What takes long is not the size. */
  engine->fixedSeconds = 0.06;
  engine->fullSeconds = 0.0;
  [viewer showTimelineAtTime: 0.0];
  /* Again when the machine had other things to do. */
  shown = 0;
  for (int i = 0; i < 5 && shown < 25; i++)
    shown = play(engine, viewer, 2.0);
  PASS(engine->smallest.width >= floor(width * 0.75) && shown >= 25,
       "a smaller picture that is no faster is given up (%.0f, %lu frames)",
       engine->smallest.width, (unsigned long)shown);

  /* The film begins when its sound is ready, with its first pictures. */
  engine->fixedSeconds = 0.005;
  engine->soundSeconds = 0.4;
  play(engine, viewer, 1.8);
  NSUInteger first = 0;
  while (first < 15 && [engine->frames containsObject: @(first)])
    first++;
  PASS(first == 15, "after Play no picture is left out while files are opened "
       "(%lu of the first 15)", (unsigned long)first);

  /* J, K and L. */
  engine->soundSeconds = 0.0;
  [viewer setPosition: 5.0];
  [engine->frames removeAllObjects];
  [viewer shuttle: -1];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.6]];
  PASS([viewer isPlaying] && [viewer position] < 4.9
       && [viewer position] > 4.0 && [engine->frames count] > 8,
       "J plays backward (%.2f)", [viewer position]);
  [viewer shuttle: 0];
  PASS(![viewer isPlaying], "K stops");
  [viewer setPosition: 0.2];
  [viewer shuttle: -1];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 0.6]];
  PASS(![viewer isPlaying] && [viewer position] == 0.0,
       "it ends where the film begins");
  [viewer shuttle: 1];
  PASS([viewer isPlaying], "L plays");
  [viewer shuttle: 0];

  [viewer shutdown];
  [[viewer view] removeFromSuperview];
  [window close];
  [viewer release];
  [engine release];
  [arp release];
  return 0;
}

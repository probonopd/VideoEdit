/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureSource.h"
#import "NSString+VEOrder.h"
#if VE_UPLOAD
#import "VELiveFeed.h"
#endif
#import "VECaptureTools.h"
#import "VESoundInput.h"
#import "VEXConnection.h"

@implementation VECaptureSource

@synthesize kind = _kind;
@synthesize device = _device;
@synthesize name = _name;
@synthesize frame = _frame;
@synthesize window = _window;

+ (instancetype)sourceWithKind:(VECaptureKind)kind
                        device:(NSString *)device
                          name:(NSString *)name
{
  VECaptureSource *source = [[[self alloc] init] autorelease];
  source->_kind = kind;
  source->_device = [device copy];
  source->_name = [name copy];
  return source;
}

+ (NSString *)display
{
  return [[[NSProcessInfo processInfo] environment]
           objectForKey: @"DISPLAY"];
}

+ (instancetype)sourceWithKind:(VECaptureKind)kind
                         frame:(NSRect)frame
                          name:(NSString *)name
{
  VECaptureSource *source = [self sourceWithKind: kind
                                          device: [self display]
                                            name: name];
  source->_frame = frame;
  return source;
}

- (void)dealloc
{
  [_device release];
  [_name release];
  [super dealloc];
}

- (BOOL)isOnScreen
{
  return _kind == VECaptureKindScreen || _kind == VECaptureKindWindow
    || _kind == VECaptureKindArea;
}

+ (NSArray<VECaptureSource *> *)screenSources
{
  NSMutableArray *sources = [NSMutableArray array];
  VEXConnection *x = [VEXConnection connection];
  if (x == nil || ![[VECaptureTools inputDevices] containsObject: @"x11grab"])
    return sources;
  NSArray<NSDictionary *> *monitors = [x monitors];
  NSUInteger number = 0;
  for (NSDictionary *monitor in monitors)
    {
      NSRect frame = [monitor[@"frame"] rectValue];
      number++;
      NSString *name = [monitors count] == 1 ? _(@"Entire Screen")
        : [NSString stringWithFormat: _(@"Entire Screen %lu (%@, %.0f x %.0f)"),
                    (unsigned long)number, monitor[@"name"],
                    NSWidth(frame), NSHeight(frame)];
      [sources addObject: [self sourceWithKind: VECaptureKindScreen
                                         frame: frame
                                          name: name]];
    }
  [sources addObject: [self sourceWithKind: VECaptureKindWindow
                                     frame: NSZeroRect
                                      name: _(@"Window")]];
  [sources addObject: [self sourceWithKind: VECaptureKindArea
                                     frame: NSZeroRect
                                      name: _(@"Area")]];
  return sources;
}

+ (NSArray<VECaptureSource *> *)cameraSources
{
  NSMutableArray *sources = [NSMutableArray array];
  if (![[VECaptureTools inputDevices] containsObject: @"v4l2"])
    return sources;
  NSArray *entries = [[[NSFileManager defaultManager]
    contentsOfDirectoryAtPath: @"/dev" error: NULL]
    sortedArrayUsingSelector: @selector(ve_compareAsName:)];
  for (NSString *entry in entries)
    {
      if (![entry hasPrefix: @"video"])
        continue;
      /* Linux names the camera behind a device; reading the name does not
       * open the camera. */
      NSString *label = [NSString stringWithContentsOfFile:
        [NSString stringWithFormat: @"/sys/class/video4linux/%@/name", entry]
                                                  encoding: NSUTF8StringEncoding
                                                     error: NULL];
      label = [label stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      NSString *device = [@"/dev" stringByAppendingPathComponent: entry];
      [sources addObject:
        [self sourceWithKind: VECaptureKindCamera
                      device: device
                        name: [label length] > 0
          ? [NSString stringWithFormat: @"%@ (%@)", label, device]
          : [NSString stringWithFormat: _(@"Camera (%@)"), device]]];
    }
  return sources;
}

+ (NSArray<VECaptureSource *> *)availableSources
{
  NSMutableArray *sources = [NSMutableArray array];
  [sources addObjectsFromArray: [self screenSources]];
  [sources addObjectsFromArray: [self cameraSources]];
  [sources addObject: [self sourceWithKind: VECaptureKindAudio
                                    device: @""
                                      name: _(@"Audio Only")]];
  return sources;
}

@end

@implementation VECaptureSetup

@synthesize source = _source;
@synthesize microphone = _microphone;
@synthesize computerSound = _computerSound;
@synthesize showsPointer = _showsPointer;
@synthesize framesPerSecond = _framesPerSecond;
#if VE_UPLOAD
@synthesize feed = _feed;
#endif

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _showsPointer = YES;
      _framesPerSecond = 30;
    }
  return self;
}

- (void)dealloc
{
  [_source release];
  [_microphone release];
  [_computerSound release];
#if VE_UPLOAD
  [_feed release];
#endif
  [super dealloc];
}

@end

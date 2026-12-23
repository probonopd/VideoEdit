/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESoundInput.h"
#import "VECaptureTools.h"

@implementation VESoundInput

@synthesize system = _system;
@synthesize device = _device;
@synthesize name = _name;
@synthesize isDefault = _isDefault;

+ (instancetype)inputWithSystem:(NSString *)system
                         device:(NSString *)device
                           name:(NSString *)name
                      isDefault:(BOOL)isDefault
{
  VESoundInput *input = [[[self alloc] init] autorelease];
  input->_system = [system copy];
  input->_device = [device copy];
  input->_name = [name copy];
  input->_isDefault = isDefault;
  return input;
}

- (void)dealloc
{
  [_system release];
  [_device release];
  [_name release];
  [super dealloc];
}

+ (NSArray<VESoundInput *> *)inputsFromListing:(NSString *)listing
                                        system:(NSString *)system
{
  NSMutableArray<VESoundInput *> *inputs = [NSMutableArray array];
  for (NSString *line in [listing componentsSeparatedByString: @"\n"])
    {
      /* "* headset [USB Headset] (none)" */
      NSRange open = [line rangeOfString: @" ["];
      NSRange close = [line rangeOfString: @"]"
                                  options: NSBackwardsSearch];
      if ([line length] < 4 || open.location == NSNotFound
          || close.location == NSNotFound || open.location < 2
          || close.location < NSMaxRange(open))
        continue;
      NSString *device = [line substringWithRange:
                           NSMakeRange(2, open.location - 2)];
      NSString *name = [line substringWithRange:
        NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open))];
      name = [name stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      [inputs addObject:
        [self inputWithSystem: system
                       device: device
                         name: [name length] > 0 ? name : device
                    isDefault: [line characterAtIndex: 0] == '*']];
    }
  return inputs;
}

+ (NSArray<VESoundInput *> *)listWithOption:(NSString *)option
                                     system:(NSString *)system
{
  return [self inputsFromListing:
                 [VECaptureTools outputOfFFmpegWithArguments:
                                   @[ @"-hide_banner", option, system ]]
                          system: system];
}

+ (NSArray<VESoundInput *> *)microphones
{
  NSSet *systems = [VECaptureTools inputDevices];
  NSMutableArray<VESoundInput *> *found = [NSMutableArray array];
  if ([systems containsObject: @"pulse"])
    for (VESoundInput *input in [self listWithOption: @"-sources"
                                              system: @"pulse"])
      {
        /* A monitor is what a speaker plays. */
        if ([input.device hasSuffix: @".monitor"])
          continue;
        if (input.isDefault)
          [found insertObject: input atIndex: 0];
        else
          [found addObject: input];
      }
  if ([found count] > 0)
    return found;

  if ([systems containsObject: @"alsa"])
    {
      NSArray *all = [self listWithOption: @"-sources" system: @"alsa"];
      /* ALSA lists every way to open a card, most of them for special uses.
       * The one that converts to any format stands for the device. */
      for (NSString *prefix in @[ @"plughw:", @"sysdefault:" ])
        if ([found count] == 0)
          for (VESoundInput *input in all)
            if ([input.device hasPrefix: prefix])
              [found addObject: input];
    }
  if ([found count] > 0)
    return found;

  /* These two cannot be asked for names. */
  NSFileManager *fm = [NSFileManager defaultManager];
  if ([systems containsObject: @"sndio"])
    [found addObject: [self inputWithSystem: @"sndio"
                                     device: @"default"
                                       name: _(@"Default Microphone")
                                  isDefault: YES]];
  else if ([systems containsObject: @"oss"]
           && [fm fileExistsAtPath: @"/dev/dsp"])
    [found addObject: [self inputWithSystem: @"oss"
                                     device: @"/dev/dsp"
                                       name: _(@"Default Microphone")
                                  isDefault: YES]];
  return found;
}

+ (VESoundInput *)computerSound
{
  if (![[VECaptureTools inputDevices] containsObject: @"pulse"])
    return nil;
  VESoundInput *speaker = nil;
  for (VESoundInput *output in [self listWithOption: @"-sinks"
                                             system: @"pulse"])
    if (speaker == nil || output.isDefault)
      speaker = output;
  if (speaker == nil)
    return nil;
  return [self inputWithSystem: @"pulse"
                        device: [speaker.device
                                  stringByAppendingString: @".monitor"]
                          name: speaker.name
                     isDefault: YES];
}

- (NSArray<NSString *> *)inputArguments
{
  /* Small portions, 10 ms: with the size the sound server would choose, the
   * level meter lags behind by up to two seconds. */
  if ([_system isEqualToString: @"pulse"])
    return @[ @"-f", @"pulse", @"-name", @"VideoEdit",
              @"-fragment_size", @"1920", @"-i", _device ];
  return @[ @"-f", _system, @"-i", _device ];
}

@end

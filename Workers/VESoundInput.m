/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESoundInput.h"
#import "VECaptureTools.h"
#import "VEJackLink.h"

static NSString * const kJackMicrophone = @"microphone";
static NSString * const kJackSpeakers = @"speakers";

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

+ (NSArray<VESoundInput *> *)inputsFromPCMTable:(NSString *)table
                                         cards:(NSDictionary *)cards
{
  NSMutableArray<VESoundInput *> *inputs = [NSMutableArray array];
  for (NSString *line in [table componentsSeparatedByString: @"\n"])
    {
      /* "00-06: DMIC (*) :  : playback 1 : capture 1" */
      NSArray<NSString *> *parts = [line componentsSeparatedByString: @": "];
      if ([parts count] < 3
          || [line rangeOfString: @": capture "].location == NSNotFound)
        continue;
      NSArray<NSString *> *numbers =
        [parts[0] componentsSeparatedByString: @"-"];
      if ([numbers count] != 2)
        continue;
      NSNumber *card = @([numbers[0] intValue]);
      NSString *name = [parts[1] stringByReplacingOccurrencesOfString: @"(*)"
                                                           withString: @""];
      name = [name stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceCharacterSet]];
      /* The number of a card changes with the order the devices are plugged
       * in, its id does not. */
      NSString *identity = cards[card] ?: [card stringValue];
      [inputs addObject:
        [self inputWithSystem: @"alsa"
                       device: [NSString stringWithFormat:
                                 @"plughw:CARD=%@,DEV=%d", identity,
                                 [numbers[1] intValue]]
                         name: [NSString stringWithFormat: @"%@ (%@)",
                                         name, identity]
                    isDefault: NO]];
    }
  return inputs;
}

/* From the kernel: "ffmpeg -sources alsa" calls all devices the same and
 * crashes with some ~/.asoundrc files. */
+ (NSArray<VESoundInput *> *)cardInputs
{
  NSString *table =
    [NSString stringWithContentsOfFile: @"/proc/asound/pcm"
                              encoding: NSUTF8StringEncoding error: NULL];
  NSMutableDictionary *cards = [NSMutableDictionary dictionary];
  for (int card = 0; card < 32; card++)
    {
      NSString *identity = [NSString stringWithContentsOfFile:
        [NSString stringWithFormat: @"/proc/asound/card%d/id", card]
                        encoding: NSUTF8StringEncoding error: NULL];
      if (identity != nil)
        cards[@(card)] = [identity stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
  return [self inputsFromPCMTable: table cards: cards];
}

+ (VESoundInput *)defaultMicrophoneWithSystem:(NSString *)system
                                       device:(NSString *)device
{
  return [self inputWithSystem: system device: device
                          name: _(@"Default Microphone") isDefault: YES];
}

+ (NSArray<VESoundInput *> *)microphones
{
  NSSet *systems = [VECaptureTools inputDevices];
  NSMutableArray<VESoundInput *> *found = [NSMutableArray array];
  /* First, because a JACK server keeps the sound card to itself. */
  if ([systems containsObject: @"jack"] && [VEJackLink canRecord])
    [found addObject: [self defaultMicrophoneWithSystem: @"jack"
                                                 device: kJackMicrophone]];

#if defined(__linux__)
  NSArray<VESoundInput *> *cards =
    [systems containsObject: @"alsa"] ? [self cardInputs] : @[];
  /* "default" is what the user chose in the Sound preferences. */
  if ([cards count] > 0 && [found count] == 0)
    [found addObject: [self defaultMicrophoneWithSystem: @"alsa"
                                                 device: @"default"]];
  [found addObjectsFromArray: cards];
#elif defined(__OpenBSD__)
  /* It has no OSS. */
  if ([found count] == 0 && [systems containsObject: @"sndio"])
    [found addObject: [self defaultMicrophoneWithSystem: @"sndio"
                                                 device: @"default"]];
#else
  if ([found count] == 0 && [systems containsObject: @"oss"]
      && [[NSFileManager defaultManager] fileExistsAtPath: @"/dev/dsp"])
    [found addObject: [self defaultMicrophoneWithSystem: @"oss"
                                                 device: @"/dev/dsp"]];
#endif
  return found;
}

+ (VESoundInput *)computerSound
{
  if (![[VECaptureTools inputDevices] containsObject: @"jack"]
      || ![VEJackLink canPlay])
    return nil;
  return [self inputWithSystem: @"jack" device: kJackSpeakers
                          name: _(@"Computer Sound") isDefault: YES];
}

- (NSArray<NSString *> *)inputArguments
{
  if ([_system isEqualToString: @"jack"])
    return [VEJackLink inputArgumentsForRole:
              [_device isEqualToString: kJackSpeakers] ? VEJackSpeakers
                                                       : VEJackMicrophone];
  return @[ @"-f", _system, @"-i", _device ];
}

@end

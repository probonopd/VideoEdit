/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VELiveSettings.h"
#import "VEUploadErrors.h"

static NSString * const kLastGoodKey = @"VELiveLastGoodQuality";
static NSString * const kTooMuchKey = @"VELiveQualityTooMuch";

@implementation VELiveQuality

@synthesize identifier = _identifier;
@synthesize width = _width;
@synthesize height = _height;
@synthesize framesPerSecond = _framesPerSecond;
@synthesize bitrate = _bitrate;

+ (instancetype)qualityWithHeight:(int)height rate:(int)rate megabits:(int)m
{
  VELiveQuality *quality = [[[self alloc] init] autorelease];
  quality->_height = height;
  quality->_width = height * 16 / 9;
  quality->_framesPerSecond = rate;
  quality->_bitrate = m * 1000;
  quality->_identifier =
    [[NSString alloc] initWithFormat: @"%dp%d-%d", height, rate, m];
  return quality;
}

- (void)dealloc
{
  [_identifier release];
  [super dealloc];
}

/* YouTube's table for H.264: 720p 3 at least and 8 recommended, 1080p30
 * 5 and 14, 1080p60 6 and 17 Mbit/s. */
+ (NSArray<VELiveQuality *> *)allQualities
{
  static NSArray *all = nil;
  if (all == nil)
    all = [@[ [self qualityWithHeight: 720 rate: 30 megabits: 4],
              [self qualityWithHeight: 720 rate: 30 megabits: 8],
              [self qualityWithHeight: 1080 rate: 30 megabits: 8],
              [self qualityWithHeight: 1080 rate: 30 megabits: 14],
              [self qualityWithHeight: 1080 rate: 60 megabits: 17] ] retain];
  return all;
}

+ (instancetype)qualityWithID:(NSString *)identifier
{
  for (VELiveQuality *quality in [self allQualities])
    if ([quality.identifier isEqualToString: identifier])
      return quality;
  return nil;
}

/* The heaviest that this machine encodes beside the recording, by the
 * measurements in DESIGN.md: an index into +allQualities. */
+ (NSUInteger)heaviestForProcessors:(NSUInteger)processors rate:(int)rate
{
  if (processors >= 8)
    return rate >= 60 ? 4 : 3;
  if (processors >= 4)
    return 2;
  return 0;
}

+ (NSUInteger)indexOfSuggestionForRate:(int)rate known:(BOOL *)known
{
  NSArray *all = [self allQualities];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSUInteger machine = [self
    heaviestForProcessors: [[NSProcessInfo processInfo] processorCount]
                     rate: rate];
  VELiveQuality *good =
    [self qualityWithID: [defaults stringForKey: kLastGoodKey]];
  VELiveQuality *tooMuch =
    [self qualityWithID: [defaults stringForKey: kTooMuchKey]];
  *known = good != nil || tooMuch != nil;
  /* Nothing is known about the connection: the lightest. */
  NSUInteger index = 0;
  if (good != nil)
    index = [all indexOfObject: good];
  else if (tooMuch != nil && [all indexOfObject: tooMuch] > 0)
    index = [all indexOfObject: tooMuch] - 1;
  if (tooMuch != nil && index >= [all indexOfObject: tooMuch])
    index = [all indexOfObject: tooMuch] > 0
      ? [all indexOfObject: tooMuch] - 1 : 0;
  return MIN(index, machine);
}

+ (instancetype)suggestedQualityForRate:(int)framesPerSecond
{
  BOOL known;
  return [self allQualities][[self indexOfSuggestionForRate: framesPerSecond
                                                      known: &known]];
}

+ (NSString *)reasonForSuggestionAtRate:(int)framesPerSecond
{
  BOOL known;
  NSUInteger index = [self indexOfSuggestionForRate: framesPerSecond
                                              known: &known];
  VELiveQuality *quality = [self allQualities][index];
  NSString *needs = [NSString stringWithFormat: @"%.0f",
                              ceil([quality neededUpload])];
  if (!known)
    return [NSString stringWithFormat:
      UL(@"VideoEdit does not know how fast your connection sends, and it "
         @"does not test it behind your back. So it suggests the lightest "
         @"Bitrate, which needs about %@ Mbit/s of upload speed. After a "
         @"stream it "
         @"tells you whether the connection kept up, and suggests "
         @"accordingly the next time."), needs];
  return [NSString stringWithFormat:
    UL(@"Suggested by how your last streams went and by what this computer "
       @"can encode beside the recording. It needs about %@ Mbit/s of "
       @"upload speed."), needs];
}

+ (void)noteQuality:(VELiveQuality *)quality keptUp:(BOOL)keptUp
{
  if (quality == nil)
    return;
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSArray *all = [self allQualities];
  VELiveQuality *tooMuch =
    [self qualityWithID: [defaults stringForKey: kTooMuchKey]];
  if (keptUp)
    {
      [defaults setObject: quality.identifier forKey: kLastGoodKey];
      if (tooMuch != nil
          && [all indexOfObject: tooMuch] <= [all indexOfObject: quality])
        [defaults removeObjectForKey: kTooMuchKey];
    }
  else
    {
      [defaults setObject: quality.identifier forKey: kTooMuchKey];
      VELiveQuality *good =
        [self qualityWithID: [defaults stringForKey: kLastGoodKey]];
      if (good != nil
          && [all indexOfObject: good] >= [all indexOfObject: quality])
        [defaults removeObjectForKey: kLastGoodKey];
    }
}

- (NSString *)label
{
  return [NSString stringWithFormat: UL(@"%1$dp, %2$d fps, %3$d Mbit/s"),
                   _height, _framesPerSecond, _bitrate / 1000];
}

- (double)neededUpload
{
  return (_bitrate + 128) * 1.2 / 1000.0;
}

- (NSString *)resolutionName
{
  return [NSString stringWithFormat: @"%dp", _height];
}

- (NSString *)frameRateName
{
  return [NSString stringWithFormat: @"%dfps", _framesPerSecond];
}

@end

@implementation VELiveTarget

@synthesize server = _server;
@synthesize key = _key;

+ (instancetype)targetWithServer:(NSString *)server key:(NSString *)key
{
  VELiveTarget *target = [[[self alloc] init] autorelease];
  target->_server = [[server stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]] copy];
  target->_key = [[key stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]] copy];
  return target;
}

- (void)dealloc
{
  [_server release];
  [_key release];
  [super dealloc];
}

/* Never shows the key, wherever an object is printed. */
- (NSString *)description
{
  return [NSString stringWithFormat: @"<VELiveTarget %@>", _server];
}

static NSString *HostOf(NSString *server, NSString *scheme)
{
  NSString *rest = [server substringFromIndex: [scheme length]];
  NSRange slash = [rest rangeOfString: @"/"];
  NSString *host = slash.location == NSNotFound
    ? rest : [rest substringToIndex: slash.location];
  if ([host rangeOfString: @"@"].location != NSNotFound)
    return nil;
  NSRange colon = [host rangeOfString: @":" options: NSBackwardsSearch];
  if (colon.location != NSNotFound)
    host = [host substringToIndex: colon.location];
  return [host length] > 0 ? [host lowercaseString] : nil;
}

+ (NSString *)problemWithServer:(NSString *)server
{
  server = [server stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([server length] == 0)
    return UL(@"The server address is missing. YouTube Studio shows it "
              @"beside the Stream Key as \"Stream URL\".");
  NSCharacterSet *odd = [NSCharacterSet characterSetWithCharactersInString:
    @" \t\r\n\"'\\|[]<>"];
  /* Two addresses in one, as after pasting into a field that was not
   * empty, are caught here as well. */
  NSRange scheme = [server rangeOfString: @"://"];
  if ([server rangeOfCharacterFromSet: odd].location != NSNotFound
      || (scheme.location != NSNotFound
          && [[server substringFromIndex: NSMaxRange(scheme)]
               rangeOfString: @":/"].location != NSNotFound))
    return UL(@"The server address contains characters that no address "
              @"has. Copy it again from YouTube Studio.");
  if ([server hasPrefix: @"rtmps://"])
    return HostOf(server, @"rtmps://") != nil ? nil
      : UL(@"The server address names no server.");
  if ([server hasPrefix: @"rtmp://"])
    {
      NSString *host = HostOf(server, @"rtmp://");
      if ([host isEqualToString: @"127.0.0.1"]
          || [host isEqualToString: @"localhost"])
        return nil;
      return UL(@"This address begins with rtmp://, which sends the Stream "
                @"Key and the stream without encryption. Use the address "
                @"that begins with rtmps:// (YouTube: "
                @"rtmps://a.rtmps.youtube.com:443/live2).");
    }
  return UL(@"A server address begins with rtmps://, such as "
            @"rtmps://a.rtmps.youtube.com:443/live2.");
}

+ (NSString *)problemWithKey:(NSString *)key
{
  key = [key stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([key length] == 0)
    return UL(@"The Stream Key is missing. YouTube Studio shows it under "
              @"Go Live > Stream.");
  NSMutableCharacterSet *allowed =
    [NSMutableCharacterSet alphanumericCharacterSet];
  [allowed addCharactersInString: @"-_.~?=&%+"];
  if ([key rangeOfCharacterFromSet: [allowed invertedSet]].location
      != NSNotFound || [key length] > 200)
    return UL(@"This does not look like a Stream Key: it is one word of "
              @"letters, digits and hyphens. Copy it again from YouTube "
              @"Studio.");
  return nil;
}

- (BOOL)isEncrypted
{
  return [_server hasPrefix: @"rtmps://"];
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEDecodeSpeed.h"

#import "NSTask+VELaunch.h"
#import "VEToolLocator.h"

static const int kFramesMeasured = 24;
static const int kPacketsRead = 300;

static NSError *VESpeedError(NSString *text)
{
  return [NSError errorWithDomain: @"VEDecodeSpeed" code: 1
                         userInfo: @{ NSLocalizedDescriptionKey: text }];
}

/* What a helper program wrote, both outputs, or nil when it failed. */
static NSString *VEOutputOf(NSString *tool, NSArray *arguments, BOOL nice,
                            void (^started)(NSTask *), int *status)
{
  NSString *path = [VEToolLocator pathOfExecutable: tool];
  if (path == nil)
    [NSException raise: NSInternalInconsistencyException
                format: @"%@ is not installed", tool];
  NSString *nicePath = nice ? [VEToolLocator pathOfExecutable: @"nice"] : nil;
  NSTask *task = [[NSTask new] autorelease];
  if (nicePath != nil)
    {
      task.launchPath = nicePath;
      task.arguments = [@[ @"-n", @"19", path ]
        arrayByAddingObjectsFromArray: arguments];
    }
  else
    {
      task.launchPath = path;
      task.arguments = arguments;
    }
  NSPipe *pipe = [NSPipe pipe];
  task.standardOutput = pipe;
  task.standardError = pipe;
  [task launchRegistered];
  if (started != nil)
    started(task);
  NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitForExit];
  if (started != nil)
    started(nil);
  *status = [task terminationStatus];
  return [[[NSString alloc] initWithData: data
                                encoding: NSUTF8StringEncoding] autorelease];
}

/* The number after a word such as "utime=". */
static double VENumberAfter(NSString *text, NSString *word)
{
  NSRange found = [text rangeOfString: word options: NSBackwardsSearch];
  if (found.location == NSNotFound)
    return -1.0;
  return [[text substringFromIndex: NSMaxRange(found)] doubleValue];
}

@implementation VEDecodeSpeed

+ (VEDecodeSpeed *)measureFile:(NSString *)path
                 durationSeconds:(double)duration
                         started:(void (^)(NSTask *task))started
                           error:(NSError **)error
{
  /* Where the keyframes are costs no decoding: the packets say it. */
  double middle = duration > 4.0 ? duration / 2.0 : 0.0;
  int status = 0;
  NSString *listed = VEOutputOf(@"ffprobe", @[
    @"-v", @"error", @"-select_streams", @"v:0",
    @"-read_intervals",
    [NSString stringWithFormat: @"%.3f%%+#%d", middle, kPacketsRead],
    @"-show_entries",
    @"packet=pts_time,flags:stream=pix_fmt,width,height,avg_frame_rate",
    @"-of", @"json", path ], NO, started, &status);
  NSData *json = [listed dataUsingEncoding: NSUTF8StringEncoding];
  NSDictionary *read = status == 0 && json != nil
    ? [NSJSONSerialization JSONObjectWithData: json options: 0 error: NULL]
    : nil;
  NSDictionary *stream = [read[@"streams"] firstObject];
  NSArray *packets = read[@"packets"];
  if (![read isKindOfClass: [NSDictionary class]] || stream == nil
      || [packets count] == 0)
    {
      if (error)
        *error = VESpeedError([NSString stringWithFormat:
          @"%@ has no pictures that can be read.", [path lastPathComponent]]);
      return nil;
    }

  VEDecodeSpeed *speed = [[VEDecodeSpeed new] autorelease];
  NSString *format = stream[@"pix_fmt"] ?: @"";
  /* yuva420p, rgba, bgra, argb, abgr, gbrap, ya8 and their deeper kin. */
  NSString *letters = [format stringByTrimmingCharactersInSet:
    [[NSCharacterSet letterCharacterSet] invertedSet]];
  for (NSString *begin in @[ @"yuva", @"rgba", @"bgra", @"argb", @"abgr",
                             @"gbrap", @"ya", @"ayuv", @"pal" ])
    if ([letters hasPrefix: begin])
      speed.hasAlpha = YES;
  int width = [stream[@"width"] intValue];
  int height = [stream[@"height"] intValue];
  speed.shorterSide = MIN(width, height);
  NSArray *rate = [stream[@"avg_frame_rate"] componentsSeparatedByString: @"/"];
  if ([rate count] == 2 && [rate[1] doubleValue] > 0.0)
    speed.framesPerSecond = [rate[0] doubleValue] / [rate[1] doubleValue];

  /* The longest run from one keyframe to the next. A run that is cut off
   * by the end of what was read counts as far as it got. */
  NSString *firstKey = nil;
  int longest = 0, run = 0;
  BOOL counting = NO;
  for (NSDictionary *packet in packets)
    {
      if ([packet[@"flags"] hasPrefix: @"K"])
        {
          if (firstKey == nil)
            firstKey = packet[@"pts_time"];
          if (counting)
            longest = MAX(longest, run);
          counting = YES;
          run = 0;
        }
      run++;
    }
  longest = MAX(longest, run);
  speed.keyframeDistance = MAX(1, longest);

  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:
    @"-nostdin", @"-hide_banner", @"-nostats", @"-benchmark", nil];
  if (firstKey != nil && [firstKey doubleValue] > 0.0)
    [arguments addObjectsFromArray: @[ @"-ss", firstKey ]];
  [arguments addObjectsFromArray: @[
    @"-i", path, @"-map", @"0:v:0",
    @"-frames:v", [NSString stringWithFormat: @"%d", kFramesMeasured],
    @"-an", @"-sn", @"-dn", @"-f", @"null", @"-" ]];
  NSString *said = VEOutputOf(@"ffmpeg", arguments, YES, started, &status);
  double user = VENumberAfter(said, @"utime=");
  double system = VENumberAfter(said, @"stime=");
  int frames = (int) VENumberAfter(said, @"frame=");
  if (status != 0 || user < 0.0 || system < 0.0 || frames <= 0)
    {
      if (error)
        *error = VESpeedError([NSString stringWithFormat:
          @"The pictures of %@ cannot be decoded.",
          [path lastPathComponent]]);
      return nil;
    }
  speed.frames = frames;
  speed.processorSeconds = user + system;
  return speed;
}

+ (double)decodedPerSecondForFrames:(int)frames
                    processorSeconds:(double)seconds
                          processors:(NSUInteger)processors
{
  /* A decoder spreads its work over the processors, but hardly over more
   * than four. */
  double together = MAX(1.0, MIN(4.0, (double) processors));
  if (seconds <= 0.0)
    return 1e6;
  return frames * together / seconds;
}

- (double)decodedPerSecond
{
  return [VEDecodeSpeed
    decodedPerSecondForFrames: _frames
             processorSeconds: _processorSeconds
                   processors: [[NSProcessInfo processInfo]
                                 activeProcessorCount]];
}

+ (BOOL)playsBadlyAtFramesPerSecond:(double)framesPerSecond
                    decodedPerSecond:(double)decoded
                    keyframeDistance:(int)distance
{
  if (framesPerSecond <= 0.0)
    framesPerSecond = 25.0;
  if (decoded < 2.0 * framesPerSecond)
    return YES;
  /* Measured in the viewer: a step to any place of a film costs two to
   * three times what decoding from one keyframe to the next does, and
   * from half a second on scrubbing is no longer followed by the eye. */
  return distance / decoded > 0.2;
}

- (BOOL)playsBadly
{
  return [VEDecodeSpeed playsBadlyAtFramesPerSecond: _framesPerSecond
                                   decodedPerSecond: [self decodedPerSecond]
                                   keyframeDistance: _keyframeDistance];
}

- (BOOL)canHaveProxy
{
  return !_hasAlpha && _shorterSide > 540;
}

- (NSDictionary *)plist
{
  return @{ @"frames": @(_frames), @"seconds": @(_processorSeconds),
            @"keyframes": @(_keyframeDistance), @"rate": @(_framesPerSecond),
            @"alpha": @(_hasAlpha), @"side": @(_shorterSide) };
}

+ (VEDecodeSpeed *)speedWithPlist:(NSDictionary *)plist
{
  if (![plist isKindOfClass: [NSDictionary class]]
      || plist[@"frames"] == nil || plist[@"seconds"] == nil)
    return nil;
  VEDecodeSpeed *speed = [[VEDecodeSpeed new] autorelease];
  speed.frames = [plist[@"frames"] intValue];
  speed.processorSeconds = [plist[@"seconds"] doubleValue];
  speed.keyframeDistance = [plist[@"keyframes"] intValue];
  speed.framesPerSecond = [plist[@"rate"] doubleValue];
  speed.hasAlpha = [plist[@"alpha"] boolValue];
  speed.shorterSide = [plist[@"side"] intValue];
  return speed;
}

@end

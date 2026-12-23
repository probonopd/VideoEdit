/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VECaptureProcess.h"
#import "VEJackLink.h"
#import "VEToolLocator.h"
#import "NSTask+VELaunch.h"

#include <errno.h>
#include <math.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>

@implementation VECaptureProcess
{
  NSTask *_task;
  NSPipe *_input;
  NSPipe *_output;
  VEJackLink *_link;
  NSLock *_lock;
  double _level;
  double _soundTime;
  int _status;
  BOOL _ended;
  BOOL _asked;
  NSMutableDictionary *_values;
}

@synthesize niceness = _niceness;
@synthesize keepsValues = _keepsValues;
@synthesize orphanPipes = _orphanPipes;

#pragma mark - The level

+ (NSString *)levelFilter
{
  return @"asetnsamples=n=2400:p=0,astats=metadata=1:reset=1,"
    @"ametadata=mode=print:key=lavfi.astats.Overall.Peak_level"
    @":file=pipe\\\\:1:direct=1";
}

+ (double)levelFromLine:(NSString *)line
{
  static NSString * const key = @"lavfi.astats.Overall.Peak_level=";
  if (![line hasPrefix: key])
    return NAN;
  NSString *value = [line substringFromIndex: [key length]];
  if ([value hasSuffix: @"inf"] || [value hasSuffix: @"nan"])
    return -INFINITY;
  return [value doubleValue];
}

#pragma mark - Running

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _lock = [NSLock new];
      _level = -INFINITY;
      _status = -1;
    }
  return self;
}

- (void)dealloc
{
  [_task release];
  [_input release];
  [_output release];
  [_link release];
  [_lock release];
  [_values release];
  [_orphanPipes release];
  [super dealloc];
}

/* The shell in between makes sure that FFmpeg ends when this application
 * does, however it ends: the input is closed then, "cat" comes to its end
 * and FFmpeg gets its "q", which lets it complete the files. */
static NSString * const kWrapper =
  @"(cat; printf q) | { \"$0\" \"$@\"; echo \"exit=$?\"; }";

- (BOOL)launch:(NSArray<NSString *> *)arguments log:(NSString *)log
{
  NSString *ffmpeg = [VEToolLocator pathOfExecutable: @"ffmpeg"];
  if (ffmpeg == nil)
    return NO;
  if (log != nil)
    [[NSFileManager defaultManager] createFileAtPath: log
                                            contents: nil
                                          attributes: nil];
  _task = [NSTask new];
  _input = [[NSPipe pipe] retain];
  _output = [[NSPipe pipe] retain];
  [_task setLaunchPath: @"/bin/sh"];
  NSString *wrapper = _niceness > 0
    ? [kWrapper stringByReplacingOccurrencesOfString: @"{ \"$0\""
         withString: [NSString stringWithFormat: @"{ nice -n %d \"$0\"",
                               _niceness]]
    : kWrapper;
  if ([_orphanPipes count] > 0)
    {
      /* As long as this application lives it reads the pipes, and it says
       * "stop" before it closes the input. Without that word it is gone.
       * Looking for its process does not tell: one that was killed can
       * still be there for a moment. */
      NSMutableString *names = [NSMutableString string];
      for (NSString *path in _orphanPipes)
        [names appendFormat: @" '%@'",
          [path stringByReplacingOccurrencesOfString: @"'"
                                          withString: @"'\\''"]];
      wrapper = [wrapper stringByReplacingOccurrencesOfString:
        @"(cat; printf q)" withString: [NSString stringWithFormat:
        @"(s=; while IFS= read -r l; do [ \"$l\" = stop ] && s=1 && break; "
        @"printf '%%s\\n' \"$l\"; done; printf q; "
        @"[ -n \"$s\" ] || { for f in%@; do "
        @"[ -p \"$f\" ] && timeout 10 cat \"$f\" >/dev/null 2>&1 & done; "
        @"wait; })", names]];
    }
  [_task setArguments: [@[ @"-c", wrapper, ffmpeg ]
                          arrayByAddingObjectsFromArray: arguments]];
  [_task setStandardInput: _input];
  [_task setStandardOutput: _output];
  [_task setStandardError: log != nil
    ? [NSFileHandle fileHandleForWritingAtPath: log]
    : [NSFileHandle fileHandleWithNullDevice]];
  _link = [[VEJackLink linkForArguments: arguments] retain];
  if (_link != nil)
    [_task setEnvironment: [VEJackLink environment]];
  [_task launchRegistered];
  [_link start];
  [NSThread detachNewThreadSelector: @selector(readOutput)
                           toTarget: self
                         withObject: nil];
  return YES;
}

- (void)readOutput
{
  NSFileHandle *output = [_output fileHandleForReading];
  int descriptor = [output fileDescriptor];
  NSMutableData *pending = [NSMutableData data];
  char bytes[4096];
  ssize_t count;
  while ((count = read(descriptor, bytes, sizeof(bytes))) > 0
         || (count < 0 && errno == EINTR))
    {
      if (count < 0)
        continue;
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      [pending appendBytes: bytes length: count];
      const char *start = [pending bytes];
      const char *line = start;
      const char *stop = start + [pending length];
      const char *end;
      while (line < stop
             && (end = memchr(line, '\n', stop - line)) != NULL)
        {
          [self readLine: [[[NSString alloc]
            initWithBytes: line length: end - line
                 encoding: NSUTF8StringEncoding] autorelease]];
          line = end + 1;
        }
      [pending replaceBytesInRange: NSMakeRange(0, line - start)
                         withBytes: NULL length: 0];
      [pool release];
    }
  [_link stop];
  [_lock lock];
  _ended = YES;
  [_lock unlock];
}

- (void)readLine:(NSString *)line
{
  double level = [VECaptureProcess levelFromLine: line];
  BOOL ends = [line hasPrefix: @"exit="];
  NSRange equals = _keepsValues ? [line rangeOfString: @"="]
                                : NSMakeRange(NSNotFound, 0);
  [_lock lock];
  if (equals.location != NSNotFound)
    {
      if (_values == nil)
        _values = [NSMutableDictionary new];
      _values[[line substringToIndex: equals.location]] =
        [line substringFromIndex: NSMaxRange(equals)];
    }
  if (!isnan(level))
    {
      _level = level;
      _soundTime = [[NSDate date] timeIntervalSince1970];
    }
  if (ends)
    {
      _status = [[line substringFromIndex: 5] intValue];
      _ended = YES;
    }
  [_lock unlock];
}

- (NSString *)valueNamed:(NSString *)name
{
  [_lock lock];
  NSString *value = [[_values[name] retain] autorelease];
  [_lock unlock];
  return value;
}

- (BOOL)hasEnded
{
  [_lock lock];
  BOOL ended = _ended;
  [_lock unlock];
  return ended;
}

- (int)status
{
  [_lock lock];
  int status = _status;
  [_lock unlock];
  return status;
}

- (double)level
{
  [_lock lock];
  double level = _level;
  [_lock unlock];
  return level;
}

- (double)soundTime
{
  [_lock lock];
  double time = _soundTime;
  [_lock unlock];
  return time;
}

- (void)send:(NSString *)text
{
  if (_asked || [self hasEnded])
    return;
  @try
    {
      [[_input fileHandleForWriting]
        writeData: [text dataUsingEncoding: NSUTF8StringEncoding]];
    }
  @catch (NSException *exception)
    {
      /* It ended just now. */
    }
}

- (void)askToEnd
{
  if (_asked)
    return;
  if ([_orphanPipes count] > 0)
    [self send: @"stop\n"];
  _asked = YES;
  [[_input fileHandleForWriting] closeFile];
}

- (void)waitForEnd
{
  [self askToEnd];
  /* A device that hangs must not hold the application up for ever. The
   * files are readable however FFmpeg ends. */
  NSDate *patience = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (![self hasEnded] && [patience timeIntervalSinceNow] > 0.0)
    [NSThread sleepForTimeInterval: 0.01];
  if (![self hasEnded])
    [self killNow];
}

- (void)killNow
{
  kill(-[_task processIdentifier], SIGKILL);
  kill([_task processIdentifier], SIGKILL);
  [self askToEnd];
}

@end

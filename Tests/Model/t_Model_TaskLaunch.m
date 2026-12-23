/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A helper program that ended at once could be waited for without end: a
 * run loop in another thread collected it before NSTask had entered it into
 * its list, and nobody was told. An export then hung at the check of the
 * encoder. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NSTask+VELaunch.h"

static volatile BOOL sStop = NO;

/* What a busy application does: other helpers end all the time, and run
 * loops collect them. */
@interface Neighbour : NSObject
@end

@implementation Neighbour
- (void)run
{
  while (!sStop)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSTask *task = [[NSTask new] autorelease];
      [task setLaunchPath: @"/bin/sh"];
      [task setArguments: @[ @"-c", @"exit 0" ]];
      [task launchRegistered];
      NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 5.0];
      while ([task isRunning] && [end timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop]
             runMode: NSDefaultRunLoopMode
          beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.001]];
      [pool release];
    }
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  for (int i = 0; i < 4; i++)
    [NSThread detachNewThreadSelector: @selector(run)
                             toTarget: [[Neighbour new] autorelease]
                           withObject: nil];

  int lost = 0, wrong = 0, count = 0;
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 15.0];
  while ([end timeIntervalSinceNow] > 0 && lost == 0)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSTask *task = [[NSTask new] autorelease];
      [task setLaunchPath: @"/bin/sh"];
      [task setArguments: @[ @"-c", @"exit 3" ]];
      [task launchRegistered];
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 5.0];
      while ([task isRunning] && [limit timeIntervalSinceNow] > 0)
        [NSThread sleepForTimeInterval: 0.001];
      if ([task isRunning])
        lost++;
      else if ([task terminationStatus] != 3)
        wrong++;
      count++;
      [pool release];
    }
  sStop = YES;
  PASS(lost == 0, "every helper that ended is noticed (%d of %d lost)",
       lost, count);
  PASS(wrong == 0, "with its own exit code");

  /* The arguments, the environment, the input and the process itself stay
   * what they are. */
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *input = [NSPipe pipe], *output = [NSPipe pipe];
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: @[ @"-c", @"echo \"$$|$1|$2|$MARK|$(cat)\"", @"name",
                         @"a 'b' \"c\" $HOME", @"" ]];
  [task setEnvironment: @{ @"MARK": @"x y",
                           @"PATH": @"/usr/bin:/bin" }];
  [task setStandardInput: input];
  [task setStandardOutput: output];
  [task launchRegistered];
  [[input fileHandleForWriting] writeData:
    [@"first\nsecond" dataUsingEncoding: NSUTF8StringEncoding]];
  [[input fileHandleForWriting] closeFile];
  NSString *text = [[[NSString alloc]
    initWithData: [[output fileHandleForReading] readDataToEndOfFile]
        encoding: NSUTF8StringEncoding] autorelease];
  [task waitUntilExit];
  NSString *expected = [NSString stringWithFormat:
    @"%d|a 'b' \"c\" $HOME||x y|first\nsecond\n", [task processIdentifier]];
  PASS_EQUAL(text, expected, "nothing else changes for the helper");

  BOOL raised = NO;
  task = [[NSTask new] autorelease];
  [task setLaunchPath: @"/nowhere/ffmpeg"];
  @try { [task launchRegistered]; }
  @catch (NSException *e) { raised = YES; }
  PASS(raised, "a program that is not there raises as before");
  [arp release];
  return 0;
}

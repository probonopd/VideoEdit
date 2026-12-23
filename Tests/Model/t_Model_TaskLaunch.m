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

/* A worker thread that starts a program, waits for it and is over. */
@interface Passenger : NSObject
@end

static volatile int sOver = 0;

@implementation Passenger
- (void)run
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: @[ @"-c", @"exit 0" ]];
  [task launchRegistered];
  while ([task isRunning])
    ;
  [pool release];
  __sync_fetch_and_add(&sOver, 1);
}
@end

/* The main thread can be the one that notices the end of a program. When the
 * thread that started it was over by then, an exception came out of its run
 * loop, which stops an application with a "Critical error". */
static void testThreadsThatEnd(void)
{
  int raised = 0, count = 0;
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 12.0];
  while ([end timeIntervalSinceNow] > 0 && raised == 0)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      int before = sOver;
      for (int i = 0; i < 4; i++, count++)
        [NSThread detachNewThreadSelector: @selector(run)
                                 toTarget: [[Passenger new] autorelease]
                               withObject: nil];
      while (sOver < before + 4)
        @try
          {
            [[NSRunLoop currentRunLoop]
                 runMode: NSDefaultRunLoopMode
              beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.0005]];
          }
        @catch (NSException *exception)
          {
            raised++;
          }
      [pool release];
    }
  PASS(raised == 0, "the end of a program disturbs nobody when the thread "
       "that started it is over (%d exceptions, %d programs)", raised, count);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  testThreadsThatEnd();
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

  /* melt mixed the wrong sounds together where 1.5 is written 1,5. The
   * letters stay those of the user, or files with an umlaut are lost. */
  for (NSString *name in @[ @"LANG", @"LC_NUMERIC", @"LC_ALL" ])
    {
      NSTask *locale = [[NSTask new] autorelease];
      NSPipe *said = [NSPipe pipe];
      [locale setLaunchPath: @"/usr/bin/env"];
      NSMutableDictionary *environment = [NSMutableDictionary
        dictionaryWithDictionary: [[NSProcessInfo processInfo] environment]];
      [environment removeObjectsForKeys:
        @[ @"LANG", @"LC_ALL", @"LC_NUMERIC", @"LC_CTYPE" ]];
      environment[name] = @"de_DE.UTF-8";
      [locale setEnvironment: environment];
      [locale setStandardOutput: said];
      [locale launchRegistered];
      NSString *lines = [[[NSString alloc]
        initWithData: [[said fileHandleForReading] readDataToEndOfFile]
            encoding: NSUTF8StringEncoding] autorelease];
      [locale waitUntilExit];
      NSArray *all = [lines componentsSeparatedByString: @"\n"];
      BOOL letters = [name isEqualToString: @"LC_NUMERIC"]
        || [all containsObject: @"LANG=de_DE.UTF-8"]
        || [all containsObject: @"LC_CTYPE=de_DE.UTF-8"];
      PASS([all containsObject: @"LC_NUMERIC=C"]
           && [lines rangeOfString: @"LC_ALL"].length == 0 && letters,
           "numbers have a point in a helper started with %s",
           [name UTF8String]);
    }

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

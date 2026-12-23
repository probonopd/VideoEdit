/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Files of a folder and the sources of a recording are listed the way a
 * file manager lists names: numbers by their value, and by the rules of
 * the user's language. The released GNUstep has no method for it, so VideoEdit has its
 * own, and nothing may ask the library for the missing one. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NSString+VEOrder.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  /* Capitals stand beside small letters only where the user has a
   * language; a test runs without one, so there are none here. */
  NSArray *names = @[ @"take 10.mp4", @"take 2.mp4", @"take 1.mp4",
                      @"beach.mp4", @"zoo.mp4", @"apple.mp4" ];
  NSArray *sorted = [names sortedArrayUsingSelector:
                             @selector(ve_compareAsName:)];
  NSArray *wanted = @[ @"apple.mp4", @"beach.mp4", @"take 1.mp4",
                       @"take 2.mp4", @"take 10.mp4", @"zoo.mp4" ];
  PASS_EQUAL(sorted, wanted, "names are in the order of a file manager");
  PASS([@"a" ve_compareAsName: @"a"] == NSOrderedSame
       && [@"a" ve_compareAsName: @"b"] == NSOrderedAscending
       && [@"b" ve_compareAsName: @"a"] == NSOrderedDescending,
       "and the three answers are the usual ones");
  PASS([@"film" ve_compareAsName: @"Film"] != NSOrderedSame,
       "names that differ only in capitals still have one order");

  /* The sources must not go back to the method that is missing. */
  NSFileManager *files = [NSFileManager defaultManager];
  NSUInteger looked = 0;
  for (NSString *layer in @[ @"Model", @"Commands", @"Engine", @"Workers",
                             @"Views", @"Controllers", @"Panels", @"Agent",
                             @"Transcript", @"Upload", @"Voice", @"Speech" ])
    {
      NSString *folder = [@"../.." stringByAppendingPathComponent: layer];
      for (NSString *name in [files contentsOfDirectoryAtPath: folder
                                                        error: NULL])
        {
          if (![[name pathExtension] isEqualToString: @"m"])
            continue;
          NSString *text = [NSString stringWithContentsOfFile:
            [folder stringByAppendingPathComponent: name]
            encoding: NSUTF8StringEncoding error: NULL];
          looked++;
          if ([text rangeOfString: @"localizedStandardCompare"].location
              != NSNotFound)
            PASS(NO, "%s asks GNUstep for localizedStandardCompare:, which "
                 "its release 1.31 does not have", [name UTF8String]);
        }
    }
  PASS(looked > 100, "the sources were looked at (%lu files)",
       (unsigned long)looked);
  [arp release];
  return 0;
}

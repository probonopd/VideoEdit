/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The helper programs VideoEdit runs live in different places on Linux
 * and on the BSDs, so they are looked up on PATH rather than assumed at
 * a fixed place, and a program that is not there is reported instead of
 * being launched into a crash. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "VEToolLocator.h"
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  NSString *shell = [VEToolLocator pathOfExecutable: @"sh"];
  PASS(shell != nil
       && [[NSFileManager defaultManager] isExecutableFileAtPath: shell],
       "a program on PATH is found (%s)", shell ? [shell UTF8String] : "-");

  PASS([VEToolLocator pathOfExecutable: @"ve-no-such-program"] == nil,
       "a program that is not there is not invented");
  PASS([VEToolLocator pathOfExecutable: @""] == nil,
       "and neither is one without a name");

  /* Where PATH points is where it looks. */
  NSString *directory = [NSTemporaryDirectory()
    stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-tools-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: directory
                            withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  NSString *fake = [directory stringByAppendingPathComponent: @"ve-fake-tool"];
  [@"#!/bin/sh\n" writeToFile: fake atomically: YES
                     encoding: NSUTF8StringEncoding error: NULL];
  [[NSFileManager defaultManager] setAttributes: @{ NSFilePosixPermissions: @0755 }
                                   ofItemAtPath: fake error: NULL];

  NSString *oldPath = @(getenv("PATH") ?: "");
  setenv("PATH", [directory UTF8String], 1);
  PASS_EQUAL([VEToolLocator pathOfExecutable: @"ve-fake-tool"], fake,
             "the search follows PATH");
  setenv("PATH", [oldPath UTF8String], 1);

  [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
  [arp release];
  return 0;
}

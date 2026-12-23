/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SpeechTestSupport.h"

#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

NSString *TestFolder(void)
{
  static NSString *folder = nil;
  if (folder == nil)
    {
      char name[] = "/tmp/speech-test.XXXXXX";
      folder = [@(mkdtemp(name)) retain];
    }
  return folder;
}

NSString *TestPath(NSString *name)
{
  return [TestFolder() stringByAppendingPathComponent: name];
}

void RemoveTestFolder(void)
{
  [[NSFileManager defaultManager] removeItemAtPath: TestFolder() error: NULL];
}

NSString *EngineFolder(void)
{
  return [[[[NSFileManager defaultManager] currentDirectoryPath]
            stringByDeletingLastPathComponent]
           stringByAppendingPathComponent: @"SpeechEngine"];
}

BOOL WaitUntil(BOOL (^done)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  while (!done() && [end timeIntervalSinceNow] > 0.0)
    {
      @autoreleasepool
        {
          [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
            beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        }
    }
  return done();
}

void WaitSeconds(double seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  WaitUntil(^{ return (BOOL)([end timeIntervalSinceNow] <= 0.0); });
}

NSString *OutputOf(NSArray<NSString *> *arguments)
{
  int input, output, status = 1;
  NSMutableArray *words = [NSMutableArray arrayWithObject: @"env"];
  [words addObjectsFromArray: arguments];
  [words removeObjectAtIndex: 0];
  pid_t process = SRStartProgram(@"/usr/bin/env", words, &input, &output);
  if (process < 0)
    return nil;
  close(input);
  NSFileHandle *handle = [[[NSFileHandle alloc] initWithFileDescriptor: output
    closeOnDealloc: YES] autorelease];
  NSData *data = [handle readDataToEndOfFile];
  waitpid(process, &status, 0);
  return status != 0 ? nil : [[[NSString alloc] initWithData: data
    encoding: NSUTF8StringEncoding] autorelease];
}

@implementation Listener

- (id)init
{
  self = [super init];
  segments = [NSMutableArray new];
  progress = [NSMutableArray new];
  return self;
}

- (void)dealloc
{
  [segments release];
  [progress release];
  [language release];
  [error release];
  [onSegment release];
  [onProgress release];
  [super dealloc];
}

- (NSString *)text
{
  return [[segments valueForKey: @"text"] componentsJoinedByString: @" "];
}

- (void)recognizer:(SRRecognizer *)recognizer
  didRecognizeSegment:(SRSegment *)segment
{
  [segments addObject: segment];
  if (onSegment != nil)
    onSegment(recognizer);
}

- (void)recognizer:(SRRecognizer *)recognizer
      didAdvanceTo:(double)done of:(double)all
{
  (void)recognizer;
  [progress addObject: @(done)];
  total = all;
}

- (void)recognizer:(SRRecognizer *)recognizer
  didDetectLanguage:(NSString *)code confidence:(double)confidence
{
  (void)recognizer; (void)confidence;
  ASSIGN(language, code);
}

- (void)recognizerDidFinish:(SRRecognizer *)recognizer
                      error:(NSError *)problem
{
  (void)recognizer;
  ASSIGN(error, problem);
  ends++;
}

- (void)download:(SRDownload *)download
    didAdvanceTo:(unsigned long long)bytes of:(unsigned long long)all
{
  [progress addObject: @(bytes)];
  total = all;
  if (onProgress != nil)
    onProgress(download);
}

- (void)downloadDidFinish:(SRDownload *)download error:(NSError *)problem
{
  (void)download;
  ASSIGN(error, problem);
  ends++;
}

@end

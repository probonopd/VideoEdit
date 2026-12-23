/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * speech-write: writes down what is said in a file.
 *
 *   speech-write [option value ...] file
 *
 *   -model identifier      preset: the recommended one
 *   -language code         preset: found out from the sound
 *   -threads number
 *   -start s -length s     only this part
 *   -vocabulary words
 *   -words YES             one line for every word
 *   -folder path           where the models are, if not where applications
 *                          have them
 *   -models YES            only lists the models
 *   -download identifier   fetches a model, about 80 MB for base-q8_0
 */

#import "SpeechRecognition.h"

#include <stdio.h>

@interface Writer : NSObject <SRRecognizerDelegate, SRDownloadDelegate>
{
@public
  BOOL _isDone, _words;
  NSError *_error;
}
@end

@implementation Writer

- (void)recognizer:(SRRecognizer *)recognizer
  didRecognizeSegment:(SRSegment *)segment
{
  (void)recognizer;
  printf("%8.2f %8.2f  %s\n", segment.start, segment.end,
         [segment.text UTF8String]);
  if (_words)
    for (SRWord *word in segment.words)
      printf("    %8.2f %8.2f %.2f  %s\n", word.start, word.end,
             word.confidence, [word.text UTF8String]);
  fflush(stdout);
}

- (void)recognizer:(SRRecognizer *)recognizer
  didDetectLanguage:(NSString *)code confidence:(double)confidence
{
  (void)recognizer;
  fprintf(stderr, "language: %s (%.0f %%)\n", [code UTF8String],
          confidence * 100.0);
}

- (void)recognizerDidFinish:(SRRecognizer *)recognizer
                      error:(NSError *)error
{
  (void)recognizer;
  _error = [error retain];
  _isDone = YES;
}

- (void)download:(SRDownload *)download
    didAdvanceTo:(unsigned long long)bytes of:(unsigned long long)total
{
  (void)download;
  fprintf(stderr, "\r%llu of %llu", bytes, total);
}

- (void)downloadDidFinish:(SRDownload *)download error:(NSError *)error
{
  (void)download;
  fprintf(stderr, "\n");
  _error = [error retain];
  _isDone = YES;
}

- (void)dealloc
{
  [_error release];
  [super dealloc];
}

@end

int main(int argc, const char **argv)
{
  @autoreleasepool
    {
      NSUserDefaults *options = [NSUserDefaults standardUserDefaults];
      Writer *writer = [[Writer new] autorelease];
      writer->_words = [options boolForKey: @"words"];
      [SRRecognizer setEngineFolder:
        [[[[NSBundle mainBundle] executablePath]
           stringByDeletingLastPathComponent]
          stringByAppendingPathComponent: @"../../SpeechEngine"]];

      if ([options stringForKey: @"folder"] != nil)
        [SRModel setOwnFolder: [options stringForKey: @"folder"]];

      if ([options boolForKey: @"models"])
        {
          for (SRModel *model in [SRModel allModels])
            printf("%-22s %6llu MB  %s%s\n", [model.identifier UTF8String],
                   model.size / 1000000, model.isInstalled ? "installed" : "",
                   [model isEqual: [SRModel recommendedModel]]
                     ? " recommended" : "");
          return 0;
        }

      NSString *name = [options stringForKey: @"download"];
      id work = nil;
      NSError *error = nil;
      if (name != nil)
        work = [[SRModel modelWithIdentifier: name]
                 downloadWithDelegate: writer];
      else if (argc > 1)
        {
          name = [options stringForKey: @"model"];
          SRModel *model = name != nil ? [SRModel modelWithIdentifier: name]
            : [SRModel recommendedModel];
          SRRecognizer *recognizer =
            [[[SRRecognizer alloc] initWithModel: model] autorelease];
          recognizer.language = [options stringForKey: @"language"];
          recognizer.threads = (int)[options integerForKey: @"threads"];
          recognizer.delegate = writer;
          if ([options stringForKey: @"vocabulary"] != nil)
            recognizer.vocabulary =
              @[ [options stringForKey: @"vocabulary"] ];
          double length = [options doubleForKey: @"length"];
          if (length > 0.0)
            recognizer.ranges =
              @[ @[ @([options doubleForKey: @"start"]), @(length) ] ];
          if ([recognizer startWithFile: @(argv[argc - 1]) error: &error])
            work = recognizer;
        }
      while (work != nil && !writer->_isDone)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
          beforeDate: [NSDate distantFuture]];
      if (error == nil)
        error = writer->_error;
      if (work == nil || error != nil)
        {
          fprintf(stderr, "speech-write: %s %s\n",
                  [[error localizedDescription] UTF8String] ?: "no such model",
                  [[error userInfo][SRErrorDetailKey] UTF8String] ?: "");
          return 1;
        }
    }
  return 0;
}

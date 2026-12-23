/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SRPrivate.h"

#define PASS_EQUAL_TO(a, b, text) \
  do { id _a = (a), _b = (b); BOOL _same = _a == _b || [_a isEqual: _b]; \
       if (!_same) NSLog(@"%@ is not %@", _a, _b); PASS(_same, text); } while (0)

/* A folder of this test, removed at its end. */
NSString *TestFolder(void);
NSString *TestPath(NSString *name);
void RemoveTestFolder(void);

/* The helper that was built. */
NSString *EngineFolder(void);

/* Runs the run loop until it is so, at most a minute. */
BOOL WaitUntil(BOOL (^done)(void));
void WaitSeconds(double seconds);

/* Runs a program to its end; its standard output, nil when it failed. */
NSString *OutputOf(NSArray<NSString *> *arguments);

/* Keeps what a recognizer or a download says. */
@interface Listener : NSObject <SRRecognizerDelegate, SRDownloadDelegate>
{
@public
  NSMutableArray<SRSegment *> *segments;
  NSMutableArray<NSNumber *> *progress;
  NSString *language;
  double total;
  int ends;
  NSError *error;
  void (^onSegment)(SRRecognizer *);
  void (^onProgress)(SRDownload *);
}
- (NSString *)text;
@end

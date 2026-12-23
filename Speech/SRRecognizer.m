/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SRPrivate.h"

#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static NSString * const kProtocol = @"1";
static NSString *gEngineFolder = nil;

/* The recognition takes no more than about 200 words in advance. */
static const NSUInteger kLongestVocabulary = 600;

/* One run of the helper program. It lives until that has ended. The
 * recognizer is not retained and only used on the owner's thread. */
@interface SRHelper : NSObject
{
@public
  SRRecognizer *_recognizer;
@private
  NSThread *_owner;
  NSData *_job;
  NSLock *_lock;
  pid_t _process;               /* 0 when it has ended, under the lock */
  int _input, _output;
  /* On the reading thread */
  NSString *_language, *_text;
  double _start, _end;
  NSMutableArray *_words;
  NSError *_error;
  BOOL _isDone;
}
- (instancetype)initWithRecognizer:(SRRecognizer *)recognizer
                               job:(NSData *)job;
- (BOOL)start:(NSError **)error;
/* To the program and all it has started. */
- (void)send:(int)number;
@end

@interface SRRecognizer ()
- (void)helper:(SRHelper *)helper didRecognizeSegment:(SRSegment *)segment;
- (void)helper:(SRHelper *)helper didAdvance:(NSArray *)seconds;
- (void)helper:(SRHelper *)helper didDetect:(NSArray *)language;
- (void)helper:(SRHelper *)helper didEndWithError:(NSError *)error;
@end

static NSString *SRHelperPath(void)
{
  return [[SRRecognizer engineFolder]
           stringByAppendingPathComponent: @"speech-helper"];
}

static NSError *SRNotAvailable(NSString *detail)
{
  return SRMakeError(SRErrorNotAvailable,
    @"Speech recognition does not work on this computer.", detail);
}

static void SRWaitFor(pid_t process)
{
  /* The base library also collects processes; then there is none left. */
  while (waitpid(process, NULL, 0) < 0 && errno == EINTR)
    ;
}

@implementation SRHelper

- (instancetype)initWithRecognizer:(SRRecognizer *)recognizer
                               job:(NSData *)job
{
  self = [super init];
  if (self != nil)
    {
      _recognizer = recognizer;
      _job = [job retain];
      _owner = [[NSThread currentThread] retain];
      _lock = [NSLock new];
      _input = _output = -1;
    }
  return self;
}

- (void)dealloc
{
  [_owner release];
  [_job release];
  [_lock release];
  [_language release];
  [_text release];
  [_words release];
  [_error release];
  [super dealloc];
}

- (BOOL)start:(NSError **)error
{
  _process = SRStartProgram(SRHelperPath(), @[], &_input, &_output);
  if (_process < 0)
    {
      if (error != NULL)
        *error = SRNotAvailable([NSString stringWithFormat: @"%@: %s",
                                   SRHelperPath(), strerror(errno)]);
      return NO;
    }
  [NSThread detachNewThreadSelector: @selector(run) toTarget: self
                         withObject: nil];
  return YES;
}

- (void)send:(int)number
{
  [_lock lock];
  if (_process > 0)
    kill(-_process, number);
  [_lock unlock];
}

#pragma mark On the thread of the owner

- (void)tellSegment:(SRSegment *)segment
{
  [_recognizer helper: self didRecognizeSegment: segment];
}

- (void)tellProgress:(NSArray *)seconds
{
  [_recognizer helper: self didAdvance: seconds];
}

- (void)tellLanguage:(NSArray *)language
{
  [_recognizer helper: self didDetect: language];
}

- (void)tellEnd:(NSArray *)error
{
  [_recognizer helper: self didEndWithError: [error lastObject]];
}

#pragma mark On its own thread

- (void)tell:(SEL)selector with:(id)object
{
  [self performSelector: selector onThread: _owner withObject: object
          waitUntilDone: NO modes: SRRunLoopModes()];
}

- (void)failWithDetail:(NSString *)detail
{
  if (_error == nil)
    _error = [SRMakeError(SRErrorFailed,
      @"The speech recognition ended unexpectedly.", detail) retain];
}

- (NSError *)errorOfKind:(NSString *)kind message:(NSString *)message
{
  if ([kind isEqualToString: @"unreadable"])
    return SRMakeError(SRErrorUnreadableSound,
      @"The sound of the file could not be read.", message);
  if ([kind isEqualToString: @"nomodel"])
    return SRMakeError(SRErrorNoModel,
      @"The speech model could not be read.", message);
  if ([kind isEqualToString: @"notavailable"])
    return SRNotAvailable(message);
  return SRMakeError(SRErrorFailed,
    @"The speech recognition ended unexpectedly.", message);
}

- (void)readLine:(NSString *)line
{
  NSArray<NSString *> *fields = SRFieldsFromLine(line);
  NSString *name = fields[0];
  NSUInteger count = [fields count];
  double start, end;
  if ([name isEqualToString: @"word"] && count == 5 && _words != nil
      && SRSecondsFromText(fields[1], &start)
      && SRSecondsFromText(fields[2], &end))
    {
      double confidence = 0.0;
      SRSecondsFromText(fields[3], &confidence);
      SRWord *word = [[SRWord alloc]
        initWithText: [fields[4] stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]]
               start: start end: end confidence: confidence];
      [_words addObject: word];
      [word release];
    }
  else if ([name isEqualToString: @"segment"] && count == 5
           && SRSecondsFromText(fields[1], &_start)
           && SRSecondsFromText(fields[2], &_end))
    {
      ASSIGN(_language, fields[3]);
      ASSIGN(_text, [fields[4] stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]]);
      ASSIGN(_words, [NSMutableArray array]);
    }
  else if ([name isEqualToString: @"end"] && _words != nil)
    {
      SRSegment *segment = [[SRSegment alloc] initWithText: _text
        start: _start end: _end language: _language words: _words];
      [self tell: @selector(tellSegment:) with: segment];
      [segment release];
      DESTROY(_words);
    }
  else if ([name isEqualToString: @"progress"] && count == 3
           && SRSecondsFromText(fields[1], &start)
           && SRSecondsFromText(fields[2], &end))
    [self tell: @selector(tellProgress:) with: @[ @(start), @(end) ]];
  else if ([name isEqualToString: @"language"] && count == 3
           && SRSecondsFromText(fields[2], &start))
    [self tell: @selector(tellLanguage:) with: @[ fields[1], @(start) ]];
  else if ([name isEqualToString: @"hello"] && count >= 2)
    {
      if (![fields[1] isEqualToString: kProtocol])
        [self failWithDetail: line];
    }
  else if ([name isEqualToString: @"done"])
    _isDone = YES;
  else if ([name isEqualToString: @"error"] && count == 3)
    {
      if (_error == nil)
        _error = [[self errorOfKind: fields[1] message: fields[2]] retain];
    }
  else
    [self failWithDetail: line];
}

- (void)run
{
  @autoreleasepool
    {
      /* When the program has died there is nobody to write to. That is
       * noticed below. */
      sigset_t set;
      sigemptyset(&set);
      sigaddset(&set, SIGPIPE);
      pthread_sigmask(SIG_BLOCK, &set, NULL);

      const char *bytes = [_job bytes];
      size_t left = [_job length];
      while (left > 0)
        {
          ssize_t n = write(_input, bytes, left);
          if (n < 0 && errno == EINTR)
            continue;
          if (n <= 0)
            break;
          bytes += n;
          left -= n;
        }

      NSMutableData *waiting = [NSMutableData data];
      char buffer[8192];
      ssize_t count;
      while ((count = read(_output, buffer, sizeof buffer)) != 0)
        {
          if (count < 0 && errno == EINTR)
            continue;
          if (count < 0)
            break;
          [waiting appendBytes: buffer length: count];
          @autoreleasepool
            {
              const char *text = [waiting bytes];
              size_t length = [waiting length], begin = 0;
              const char *end;
              while ((end = memchr(text + begin, '\n', length - begin)))
                {
                  NSString *line = [[NSString alloc]
                    initWithBytes: text + begin length: end - text - begin
                         encoding: NSUTF8StringEncoding];
                  if (line != nil)
                    [self readLine: line];
                  else
                    [self failWithDetail: @"A line that is no UTF-8"];
                  [line release];
                  begin = end - text + 1;
                }
              [waiting replaceBytesInRange: NSMakeRange(0, begin)
                                 withBytes: NULL length: 0];
            }
        }

      /* Its number may belong to another process from here on. */
      [_lock lock];
      pid_t process = _process;
      _process = 0;
      [_lock unlock];
      close(_input);
      close(_output);
      SRWaitFor(process);
      if (!_isDone)
        [self failWithDetail: nil];
      [self tell: @selector(tellEnd:) with: _error != nil ? @[ _error ]
                                              : @[]];
    }
}

@end

@implementation SRRecognizer

@synthesize language = _language, vocabulary = _vocabulary;
@synthesize ranges = _ranges, threads = _threads;
@synthesize inBackground = _inBackground, delegate = _delegate;
@synthesize isPaused = _isPaused;

#pragma mark What there is

+ (NSString *)engineFolder
{
  @synchronized ([SRRecognizer class])
    {
      if (gEngineFolder != nil)
        return [[gEngineFolder retain] autorelease];
    }
  return [[[NSBundle mainBundle] resourcePath]
           stringByAppendingPathComponent: @"SpeechEngine"];
}

+ (void)setEngineFolder:(NSString *)path
{
  @synchronized ([SRRecognizer class])
    {
      [gEngineFolder autorelease];
      gEngineFolder = [path copy];
    }
}

/* The helper says hello only after it has found a library that this
 * processor can work with. */
+ (BOOL)tryHelper
{
  int input, output;
  pid_t process = SRStartProgram(SRHelperPath(), @[ @"--check" ], &input,
                                 &output);
  if (process < 0)
    return NO;
  close(input);
  char answer[7] = "";
  size_t have = 0;
  while (have < 6)
    {
      ssize_t n = read(output, answer + have, 6 - have);
      if (n < 0 && errno == EINTR)
        continue;
      if (n <= 0)
        break;
      have += n;
    }
  close(output);
  SRWaitFor(process);
  return strcmp(answer, "hello\t") == 0;
}

+ (BOOL)isAvailable
{
  static NSString *asked = nil;
  static BOOL answer = NO;
  @synchronized ([SRRecognizer class])
    {
      NSString *folder = [self engineFolder];
      if (![folder isEqualToString: asked])
        {
          answer = [self tryHelper];
          ASSIGNCOPY(asked, folder);
        }
      return answer;
    }
}

+ (NSArray<NSString *> *)languages
{
  return [@"en zh de es fr it pt nl ja ko ru ar tr pl uk ro hu sv da no fi "
    @"el cs sk bg hr sr sl lt lv et ca gl he hi ur fa th vi id ms tl bn ta "
    @"te mr" componentsSeparatedByString: @" "];
}

+ (NSArray<NSString *> *)systemVocabulary
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id text = nil;
  for (NSString *domain in @[ @"Whisper",
                              @"io.github.gershwin-desktop.Whisper" ])
    if (text == nil)
      text = [defaults persistentDomainForName: domain][@"VocabularyPrompt"];
  if (![text isKindOfClass: [NSString class]])
    return @[];
  text = [text stringByTrimmingCharactersInSet:
                 [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [text length] > 0 ? @[ text ] : @[];
}

#pragma mark One of them

- (instancetype)initWithModel:(SRModel *)model
{
  self = [super init];
  if (self != nil)
    {
      _model = [model retain];
      _inBackground = YES;
    }
  return self;
}

- (void)dropHelper
{
  SRHelper *helper = _helper;
  _helper = nil;
  if (helper != nil)
    {
      helper->_recognizer = nil;
      [helper send: SIGKILL];
      [helper release];
    }
}

- (void)dealloc
{
  [self dropHelper];
  [_model release];
  [_language release];
  [_vocabulary release];
  [_ranges release];
  [super dealloc];
}

- (BOOL)isRunning
{
  return _helper != nil || _isEnding;
}

/* Half of the processors, as half of them often are only the second side of
 * the same one, and more than four hardly help. */
- (int)threadsToUse
{
  if (_threads > 0)
    return _threads;
  NSUInteger half = ([[NSProcessInfo processInfo] activeProcessorCount] + 1)
    / 2;
  return (int)MAX(1, MIN(4, half));
}

- (NSData *)jobForFile:(NSString *)path model:(NSString *)model
{
  NSMutableArray *lines = [NSMutableArray array];
  void (^add)(NSArray *) = ^(NSArray *fields) {
    [lines addObject: SRLineFromFields(fields)];
  };
  add(@[ @"model", model ]);
  add(@[ @"file", path ]);
  add(@[ @"threads", [NSString stringWithFormat: @"%d",
                               [self threadsToUse]] ]);
  add(@[ @"priority", _inBackground ? @"background" : @"normal" ]);
  if ([_language length] > 0)
    add(@[ @"language", _language ]);

  NSMutableString *words = [NSMutableString string];
  for (NSString *word in [_vocabulary count] > 0
         ? [_vocabulary arrayByAddingObjectsFromArray:
                          [SRRecognizer systemVocabulary]]
         : [SRRecognizer systemVocabulary])
    {
      if ([words length] + [word length] > kLongestVocabulary)
        break;
      if ([word length] > 0)
        [words appendFormat: [words length] > 0 ? @", %@" : @"%@", word];
    }
  if ([words length] > 0)
    add(@[ @"vocabulary", words ]);

  for (NSArray<NSNumber *> *range in _ranges)
    {
      double start = MAX(0.0, [range[0] doubleValue]);
      double length = [range[1] doubleValue];
      if (length >= 0.001)
        add(@[ @"range", SRTextFromSeconds(start),
               SRTextFromSeconds(length) ]);
    }
  add(@[ @"go" ]);
  return [[[lines componentsJoinedByString: @"\n"]
            stringByAppendingString: @"\n"]
           dataUsingEncoding: NSUTF8StringEncoding];
}

- (BOOL)startWithFile:(NSString *)path error:(NSError **)error
{
  if (self.isRunning)
    [NSException raise: NSInternalInconsistencyException
                format: @"This recognizer is still at work"];
  NSError *problem = nil;
  NSString *model = _model.path;
  if (model == nil)
    problem = SRMakeError(SRErrorNoModel,
      @"The speech model is not installed.", _model.identifier);
  else if (![[NSFileManager defaultManager] isReadableFileAtPath: path])
    problem = SRMakeError(SRErrorUnreadableSound,
      @"The sound of the file could not be read.", path);
  else if (_ranges != nil && [_ranges count] == 0)
    {
      [self endSoonWithError: nil];
      return YES;
    }
  else
    {
      SRHelper *helper = [[SRHelper alloc] initWithRecognizer: self
        job: [self jobForFile: path model: model]];
      if ([helper start: &problem])
        {
          _helper = helper;
          _isPaused = NO;
          return YES;
        }
      [helper release];
    }
  if (error != NULL)
    *error = problem;
  return NO;
}

- (void)pause
{
  if (_helper != nil && !_isPaused)
    {
      _isPaused = YES;
      [_helper send: SIGSTOP];
    }
}

- (void)resume
{
  if (_helper != nil && _isPaused)
    {
      _isPaused = NO;
      [_helper send: SIGCONT];
    }
}

/* This keeps the recognizer until it has been said. */
- (void)endSoonWithError:(NSError *)error
{
  _isEnding = YES;
  [self performSelector: @selector(endWithError:)
               onThread: [NSThread currentThread]
             withObject: error != nil ? @[ error ] : @[]
          waitUntilDone: NO modes: SRRunLoopModes()];
}

- (void)cancel
{
  if (_helper == nil)
    return;
  [self dropHelper];
  _isPaused = NO;
  [self endSoonWithError: SRMakeError(SRErrorCancelled,
    @"The speech recognition was cancelled.", nil)];
}

- (void)tellEnd:(NSError *)error
{
  if ([_delegate respondsToSelector: @selector(recognizerDidFinish:error:)])
    [_delegate recognizerDidFinish: self error: error];
}

- (void)endWithError:(NSArray *)error
{
  _isEnding = NO;
  [self tellEnd: [error lastObject]];
}

#pragma mark What the helper says

/* The delegate may release the recognizer in each of these. */

- (void)helper:(SRHelper *)helper didRecognizeSegment:(SRSegment *)segment
{
  (void)helper;
  [[self retain] autorelease];
  if ([_delegate respondsToSelector:
                   @selector(recognizer:didRecognizeSegment:)])
    [_delegate recognizer: self didRecognizeSegment: segment];
}

- (void)helper:(SRHelper *)helper didAdvance:(NSArray *)seconds
{
  (void)helper;
  [[self retain] autorelease];
  if ([_delegate respondsToSelector: @selector(recognizer:didAdvanceTo:of:)])
    [_delegate recognizer: self didAdvanceTo: [seconds[0] doubleValue]
                       of: [seconds[1] doubleValue]];
}

- (void)helper:(SRHelper *)helper didDetect:(NSArray *)language
{
  (void)helper;
  [[self retain] autorelease];
  if ([_delegate respondsToSelector:
                   @selector(recognizer:didDetectLanguage:confidence:)])
    [_delegate recognizer: self didDetectLanguage: language[0]
               confidence: [language[1] doubleValue]];
}

- (void)helper:(SRHelper *)helper didEndWithError:(NSError *)error
{
  [[self retain] autorelease];
  helper->_recognizer = nil;
  [_helper autorelease];
  _helper = nil;
  _isPaused = NO;
  [self tellEnd: error];
}

@end

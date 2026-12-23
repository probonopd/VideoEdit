/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VETestSpeech.h"

@interface VETestRecognizer ()
@property (nonatomic, retain) NSString *path;
@property (nonatomic, retain) NSString *modelID;
@property (nonatomic, retain) NSString *language;
@property (nonatomic, retain) NSArray *ranges;
@property (nonatomic, retain) NSArray *vocabulary;
@property (nonatomic, assign) BOOL isPaused;
@property (nonatomic, assign) BOOL isCancelled;
@property (nonatomic, assign) id<VESpeechRecognizerDelegate> delegate;
@end

@implementation VETestRecognizer

- (void)dealloc
{
  [_path release];
  [_modelID release];
  [_language release];
  [_ranges release];
  [_vocabulary release];
  [super dealloc];
}

- (BOOL)recognizeFile:(NSString *)path
               ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
             language:(NSString *)language
           vocabulary:(NSArray<NSString *> *)vocabulary
             delegate:(id<VESpeechRecognizerDelegate>)delegate
                error:(NSError **)error
{
  (void)error;
  self.path = path;
  self.ranges = ranges;
  self.language = language;
  self.vocabulary = vocabulary;
  self.delegate = delegate;
  return YES;
}

- (void)pause
{
  self.isPaused = YES;
}

- (void)resume
{
  self.isPaused = NO;
}

- (void)cancel
{
  self.isCancelled = YES;
  self.delegate = nil;
}

- (void)say:(NSString *)text at:(double)start
{
  [_delegate speechRecognizer: self
            didRecognizeWords: [VETestSpeechService wordsOf: text at: start]
                     language: @"en"];
}

- (void)reach:(double)part
{
  [_delegate speechRecognizer: self didReach: part];
}

- (void)endWithError:(NSError *)error
{
  [_delegate speechRecognizer: self didEndWithError: error];
}

@end

@interface VETestDownload : NSObject <VESpeechDownload>
{
@public
  VETestSpeechService *_service;
  NSString *_modelID;
  id<VESpeechDownloadDelegate> _delegate;
}
@end

@implementation VETestDownload
- (void)cancel
{
  _delegate = nil;
}
- (void)finish
{
  if (_delegate == nil)
    return;
  [_delegate speechDownload: self didReach: 0.5];
  if (!_service.refusesDownloads)
    _service.installed = _modelID;
  [_delegate speechDownload: self didEndWithError: !_service.refusesDownloads
    ? nil : [NSError errorWithDomain: @"Test" code: 1 userInfo:
               @{ NSLocalizedDescriptionKey: @"There is no network." }]];
}
@end

@implementation VETestSpeechService

@synthesize recognizers = _recognizers;
@synthesize downloads = _downloads;

+ (NSArray<VESpokenWord *> *)wordsOf:(NSString *)text at:(double)start
{
  NSMutableArray<VESpokenWord *> *words = [NSMutableArray array];
  for (NSString *part in [text componentsSeparatedByString: @" "])
    {
      if ([part hasPrefix: @"/"])
        {
          start += [part length];
          continue;
        }
      /* A question mark in front: the recognizer is not sure. */
      BOOL unsure = [part hasPrefix: @"?"];
      [words addObject: [VESpokenWord
        wordWithText: unsure ? [part substringFromIndex: 1] : part
               start: start end: start + 0.35
          confidence: unsure ? 0.3 : 0.95]];
      start += 0.4;
    }
  return words;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _available = YES;
      _installed = [@"small" copy];
      _recognizers = [NSMutableArray new];
      _downloads = [NSMutableArray new];
    }
  return self;
}

- (void)dealloc
{
  [_installed release];
  [_recognizers release];
  [_downloads release];
  [super dealloc];
}

- (BOOL)isAvailable
{
  return _available;
}

- (NSArray<VESpeechModel *> *)models
{
  NSArray<VESpeechModel *> *models = @[
    [VESpeechModel modelWithIdentifier: @"tiny.en" name: @"Tiny (English)"
      size: 78000000 installed: [_installed isEqualToString: @"tiny.en"]
      englishOnly: YES],
    [VESpeechModel modelWithIdentifier: @"tiny" name: @"Tiny"
      size: 78000000 installed: [_installed isEqualToString: @"tiny"]
      englishOnly: NO],
    [VESpeechModel modelWithIdentifier: @"small" name: @"Small"
      size: 488000000 installed: [_installed isEqualToString: @"small"]
      englishOnly: NO] ];
  for (VESpeechModel *model in models)
    {
      model.canBeRemoved = model.isInstalled;
      model.isShared = model.isInstalled && _shared;
    }
  return models;
}

- (BOOL)removeModelWithID:(NSString *)modelID error:(NSError **)error
{
  (void)error;
  if ([modelID isEqualToString: _installed])
    self.installed = nil;
  return YES;
}

- (NSString *)recommendedModelID
{
  return @"small";
}

- (NSArray<NSString *> *)languages
{
  return @[ @"en", @"de", @"fr" ];
}

- (id<VESpeechRecognizer>)recognizerWithModelID:(NSString *)modelID
{
  VETestRecognizer *recognizer = [[VETestRecognizer new] autorelease];
  recognizer.modelID = modelID;
  [_recognizers addObject: recognizer];
  return recognizer;
}

- (VETestRecognizer *)last
{
  return [_recognizers lastObject];
}

- (id<VESpeechDownload>)downloadModelWithID:(NSString *)modelID
  delegate:(id<VESpeechDownloadDelegate>)delegate
{
  [_downloads addObject: modelID];
  VETestDownload *download = [[VETestDownload new] autorelease];
  download->_service = self;
  download->_modelID = [modelID copy];
  download->_delegate = delegate;
  [download performSelector: @selector(finish) withObject: nil
                 afterDelay: 0.05
                    inModes: @[ NSDefaultRunLoopMode,
                                @"NSModalPanelRunLoopMode" ]];
  return download;
}

@end

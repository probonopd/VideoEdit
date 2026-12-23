/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechFramework.h"

#import "VESpeech.h"

/* What VideoEdit uses of the framework. Declared here, because it may be
 * missing when VideoEdit is built as well as when it runs. */
@interface NSObject (SpeechRecognitionFramework)
/* SRModel */
+ (NSArray *)allModels;
+ (id)modelWithIdentifier:(NSString *)identifier;
+ (id)recommendedModel;
- (NSString *)identifier;
- (BOOL)isInstalled;
- (BOOL)isEnglishOnly;
- (id)downloadWithDelegate:(id)delegate;
/* SRRecognizer */
+ (BOOL)isAvailable;
+ (NSArray *)languages;
- (id)initWithModel:(id)model;
- (void)setLanguage:(NSString *)language;
- (void)setVocabulary:(NSArray *)vocabulary;
- (void)setRanges:(NSArray *)ranges;
- (BOOL)startWithFile:(NSString *)path error:(NSError **)error;
/* SRSegment */
- (NSArray *)words;
- (NSString *)language;
@end

/* Of the same names as those of the framework, so that the compiler knows
 * their types. */
@protocol VESRModelSize
- (unsigned long long)size;
@end
@protocol VESRWord
- (NSString *)text;
- (double)start;
- (double)end;
- (double)confidence;
@end

static NSString * const kFrameworkName = @"SpeechRecognition.framework";

#pragma mark - A recognizer

@interface VEFrameworkRecognizer : NSObject <VESpeechRecognizer>
{
@public
  id _model;
  id _recognizer;
  id<VESpeechRecognizerDelegate> _delegate;
}
@end

@implementation VEFrameworkRecognizer

- (void)dealloc
{
  [self cancel];
  [_recognizer release];
  [_model release];
  [super dealloc];
}

- (BOOL)recognizeFile:(NSString *)path
               ranges:(NSArray<NSArray<NSNumber *> *> *)ranges
             language:(NSString *)language
           vocabulary:(NSArray<NSString *> *)vocabulary
             delegate:(id<VESpeechRecognizerDelegate>)delegate
                error:(NSError **)error
{
  NSMutableArray *lengths = [NSMutableArray array];
  for (NSArray<NSNumber *> *range in ranges)
    [lengths addObject: @[ range[0],
      @([range[1] doubleValue] - [range[0] doubleValue]) ]];
  _recognizer = [[NSClassFromString(@"SRRecognizer") alloc]
                  initWithModel: _model];
  [_recognizer setLanguage: language];
  [_recognizer setVocabulary: vocabulary];
  [_recognizer setRanges: lengths];
  [_recognizer performSelector: @selector(setDelegate:) withObject: self];
  _delegate = delegate;
  return [_recognizer startWithFile: path error: error];
}

- (void)pause
{
  [_recognizer performSelector: @selector(pause)];
}

- (void)resume
{
  [_recognizer performSelector: @selector(resume)];
}

- (void)cancel
{
  _delegate = nil;
  [_recognizer performSelector: @selector(setDelegate:) withObject: nil];
  [_recognizer performSelector: @selector(cancel)];
}

#pragma mark - Delegate of the framework's recognizer

- (void)recognizer:(id)recognizer didRecognizeSegment:(id)segment
{
  (void)recognizer;
  NSMutableArray<VESpokenWord *> *words = [NSMutableArray array];
  for (id<VESRWord> word in [segment words])
    [words addObject: [VESpokenWord wordWithText: [word text]
                                           start: [word start]
                                             end: [word end]
                                      confidence: [word confidence]]];
  [_delegate speechRecognizer: self didRecognizeWords: words
                     language: [segment language]];
}

- (void)recognizer:(id)recognizer didAdvanceTo:(double)done of:(double)all
{
  (void)recognizer;
  if (all > 0.0)
    [_delegate speechRecognizer: self didReach: done / all];
}

- (void)recognizerDidFinish:(id)recognizer error:(NSError *)error
{
  (void)recognizer;
  [_delegate speechRecognizer: self didEndWithError: error];
}

@end

#pragma mark - A download

@interface VEFrameworkDownload : NSObject <VESpeechDownload>
{
@public
  id _download;
  id<VESpeechDownloadDelegate> _delegate;
}
@end

@implementation VEFrameworkDownload

- (void)dealloc
{
  [_download release];
  [super dealloc];
}

- (void)cancel
{
  _delegate = nil;
  [_download performSelector: @selector(cancel)];
}

- (void)download:(id)download didAdvanceTo:(double)done of:(double)all
{
  (void)download;
  if (all > 0.0)
    [_delegate speechDownload: self didReach: done / all];
}

- (void)downloadDidFinish:(id)download error:(NSError *)error
{
  (void)download;
  [[self retain] autorelease];
  [_delegate speechDownload: self didEndWithError: error];
}

@end

#pragma mark - The framework

@implementation VESpeechFramework
{
  BOOL _loaded;
  /* Asked for often, and each time the framework looks into a folder. */
  NSArray<VESpeechModel *> *_models;
  NSDate *_modelsRead;
}

- (void)dealloc
{
  [_models release];
  [_modelsRead release];
  [super dealloc];
}

/* It can be installed while VideoEdit runs. */
- (BOOL)load
{
  if (_loaded)
    return YES;
  for (NSString *library in NSSearchPathForDirectoriesInDomains(
         NSLibraryDirectory, NSAllDomainsMask, YES))
    {
      NSString *path = [[library
        stringByAppendingPathComponent: @"Frameworks"]
          stringByAppendingPathComponent: kFrameworkName];
      BOOL isFolder = NO;
      if (![[NSFileManager defaultManager] fileExistsAtPath: path
                                                isDirectory: &isFolder]
          || !isFolder)
        continue;
      if ([[NSBundle bundleWithPath: path] load]
          && NSClassFromString(@"SRRecognizer") != Nil
          && NSClassFromString(@"SRModel") != Nil)
        {
          _loaded = YES;
          return YES;
        }
      NSLog(@"%@ cannot be used.", path);
    }
  return NO;
}

- (BOOL)isAvailable
{
  return [self load] && [NSClassFromString(@"SRRecognizer") isAvailable];
}

- (NSArray<VESpeechModel *> *)models
{
  if (![self load])
    return @[];
  if (_models != nil && -[_modelsRead timeIntervalSinceNow] < 1.0)
    return _models;
  NSMutableArray<VESpeechModel *> *models = [NSMutableArray array];
  for (id model in [NSClassFromString(@"SRModel") allModels])
    [models addObject:
      [VESpeechModel modelWithIdentifier: [model identifier]
                                    name: [model valueForKey: @"name"]
                                    size: [(id<VESRModelSize>)model size]
                               installed: [model isInstalled]
                             englishOnly: [model isEnglishOnly]]];
  ASSIGN(_models, models);
  ASSIGN(_modelsRead, [NSDate date]);
  return _models;
}

- (NSString *)recommendedModelID
{
  return [self load]
    ? [[NSClassFromString(@"SRModel") recommendedModel] identifier] : nil;
}

- (NSArray<NSString *> *)languages
{
  return [self load] ? [NSClassFromString(@"SRRecognizer") languages] : @[];
}

- (id<VESpeechRecognizer>)recognizerWithModelID:(NSString *)modelID
{
  VEFrameworkRecognizer *recognizer =
    [[VEFrameworkRecognizer new] autorelease];
  recognizer->_model =
    [[NSClassFromString(@"SRModel") modelWithIdentifier: modelID] retain];
  return recognizer;
}

- (id<VESpeechDownload>)downloadModelWithID:(NSString *)modelID
  delegate:(id<VESpeechDownloadDelegate>)delegate
{
  VEFrameworkDownload *download = [[VEFrameworkDownload new] autorelease];
  download->_delegate = delegate;
  DESTROY(_models);
  id model = [NSClassFromString(@"SRModel") modelWithIdentifier: modelID];
  download->_download =
    [[model downloadWithDelegate: download] retain];
  return download;
}

@end

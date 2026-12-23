/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechEngine.h"

#import "VESpeech.h"

#import "SpeechRecognition.h"
#import "VETranscriptTexts.h"

/* The recognizer says its errors in English; what the user reads is in the
 * table of the transcript. */
#define SAID(key) if ([text isEqualToString: key]) return TL(key)

static NSString *Translated(NSString *text)
{
  SAID(@"The speech model could not be downloaded.");
  SAID(@"There is not enough space for the speech model.");
  SAID(@"The speech model is already being downloaded.");
  SAID(@"The speech model arrived damaged. Please download it again.");
  SAID(@"The speech model belongs to the system or to another application.");
  SAID(@"The speech model could not be removed.");
  SAID(@"Speech recognition does not work on this computer.");
  SAID(@"The speech recognition ended unexpectedly.");
  SAID(@"The sound of the file could not be read.");
  SAID(@"The speech model could not be read.");
  SAID(@"The speech model is not installed.");
  return text;
}

static NSError *TranslatedError(NSError *error)
{
  if (error == nil)
    return nil;
  NSMutableDictionary *info =
    [NSMutableDictionary dictionaryWithDictionary: [error userInfo]];
  info[NSLocalizedDescriptionKey] =
    Translated([error localizedDescription]);
  return [NSError errorWithDomain: [error domain] code: [error code]
                         userInfo: info];
}

#pragma mark - A recognizer

@interface VEEngineRecognizer : NSObject <VESpeechRecognizer,
                                          SRRecognizerDelegate>
{
@public
  SRModel *_model;
  SRRecognizer *_recognizer;
  id<VESpeechRecognizerDelegate> _delegate;
}
@end

@implementation VEEngineRecognizer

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
  _recognizer = [[SRRecognizer alloc] initWithModel: _model];
  _recognizer.language = language;
  _recognizer.vocabulary = vocabulary;
  _recognizer.ranges = lengths;
  _recognizer.delegate = self;
  _delegate = delegate;
  NSError *problem = nil;
  if ([_recognizer startWithFile: path error: &problem])
    return YES;
  if (error != NULL)
    *error = TranslatedError(problem);
  return NO;
}

- (void)pause
{
  [_recognizer pause];
}

- (void)resume
{
  [_recognizer resume];
}

- (void)cancel
{
  _delegate = nil;
  _recognizer.delegate = nil;
  [_recognizer cancel];
}

- (void)recognizer:(SRRecognizer *)recognizer
  didRecognizeSegment:(SRSegment *)segment
{
  (void)recognizer;
  NSMutableArray<VESpokenWord *> *words = [NSMutableArray array];
  for (SRWord *word in segment.words)
    [words addObject: [VESpokenWord wordWithText: word.text
                                           start: word.start
                                             end: word.end
                                      confidence: word.confidence]];
  [_delegate speechRecognizer: self didRecognizeWords: words
                     language: segment.language];
}

- (void)recognizer:(SRRecognizer *)recognizer
      didAdvanceTo:(double)done of:(double)all
{
  (void)recognizer;
  if (all > 0.0)
    [_delegate speechRecognizer: self didReach: done / all];
}

- (void)recognizerDidFinish:(SRRecognizer *)recognizer error:(NSError *)error
{
  (void)recognizer;
  [_delegate speechRecognizer: self didEndWithError: TranslatedError(error)];
}

@end

#pragma mark - A download

@interface VEEngineDownload : NSObject <VESpeechDownload, SRDownloadDelegate>
{
@public
  SRDownload *_download;
  id<VESpeechDownloadDelegate> _delegate;
}
@end

@implementation VEEngineDownload

- (void)dealloc
{
  _download.delegate = nil;
  [_download cancel];
  [_download release];
  [super dealloc];
}

- (void)cancel
{
  _delegate = nil;
  _download.delegate = nil;
  [_download cancel];
}

- (void)download:(SRDownload *)download
    didAdvanceTo:(unsigned long long)done of:(unsigned long long)all
{
  (void)download;
  if (all > 0)
    [_delegate speechDownload: self didReach: (double)done / (double)all];
}

- (void)downloadDidFinish:(SRDownload *)download error:(NSError *)error
{
  (void)download;
  [[self retain] autorelease];
  [_delegate speechDownload: self didEndWithError: TranslatedError(error)];
}

@end

#pragma mark - The recognizer of VideoEdit

@implementation VESpeechEngine
{
  /* Asked for often, and each time it is looked for files. */
  NSArray<VESpeechModel *> *_models;
  NSDate *_modelsRead;
}

- (void)dealloc
{
  [_models release];
  [_modelsRead release];
  [super dealloc];
}

- (BOOL)isAvailable
{
  return [SRRecognizer isAvailable];
}

- (NSArray<VESpeechModel *> *)models
{
  if (_models != nil && -[_modelsRead timeIntervalSinceNow] < 1.0)
    return _models;
  NSMutableArray<VESpeechModel *> *models = [NSMutableArray array];
  for (SRModel *model in [SRModel allModels])
    {
      VESpeechModel *known =
        [VESpeechModel modelWithIdentifier: model.identifier name: model.name
                                      size: model.size
                                 installed: model.isInstalled
                               englishOnly: model.isEnglishOnly];
      known.isShared = model.isSharedWithWhisper;
      known.canBeRemoved = model.canBeRemoved;
      [models addObject: known];
    }
  ASSIGN(_models, models);
  ASSIGN(_modelsRead, [NSDate date]);
  return _models;
}

- (NSString *)recommendedModelID
{
  return [SRModel recommendedModel].identifier;
}

- (NSArray<NSString *> *)languages
{
  return [SRRecognizer languages];
}

- (id<VESpeechRecognizer>)recognizerWithModelID:(NSString *)modelID
{
  VEEngineRecognizer *recognizer = [[VEEngineRecognizer new] autorelease];
  recognizer->_model = [[SRModel modelWithIdentifier: modelID] retain];
  return recognizer;
}

- (BOOL)removeModelWithID:(NSString *)modelID error:(NSError **)error
{
  NSError *problem = nil;
  DESTROY(_models);
  if ([[SRModel modelWithIdentifier: modelID] remove: &problem])
    return YES;
  if (error != NULL)
    *error = TranslatedError(problem);
  return NO;
}

- (id<VESpeechDownload>)downloadModelWithID:(NSString *)modelID
  delegate:(id<VESpeechDownloadDelegate>)delegate
{
  VEEngineDownload *download = [[VEEngineDownload new] autorelease];
  download->_delegate = delegate;
  DESTROY(_models);
  download->_download =
    [[[SRModel modelWithIdentifier: modelID] downloadWithDelegate: download]
      retain];
  return download;
}

@end

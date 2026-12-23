/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESpeechQueue.h"

#import "VEBackgroundTask.h"
#import "VEPreferences+Speech.h"
#import "VESoundLevels.h"
#import "VESpeech.h"
#import "VESpeechEngine.h"
#import "VESpeechRecognizer.h"
#import "VESpeechStore.h"

NSString * const VESpeechQueueDidChangeNotification =
  @"VESpeechQueueDidChangeNotification";

static const NSTimeInterval kLookEvery = 0.5;
/* What a crash can cost at most. */
static const NSTimeInterval kSaveEvery = 5.0;
/* In a part that is this silent nobody has said anything: the recognizer has
 * made the word up. In dB. */
static const double kSilent = -65.0;

@interface VESpeechJob : NSObject
{
@public
  NSString *_path;
  double _length;
  NSArray<NSString *> *_vocabulary;
  /* Not retained; by address. */
  NSMutableSet<NSValue *> *_owners;
}
- (NSString *)path;
@end

@implementation VESpeechJob
- (NSString *)path
{
  return _path;
}
- (void)dealloc
{
  [_path release];
  [_vocabulary release];
  [_owners release];
  [super dealloc];
}
@end

@interface VESpeechQueue () <VESpeechRecognizerDelegate>
@end

@implementation VESpeechQueue
{
  id<VESpeechService> _service;
  BOOL (^_isBusy)(void);
  NSMutableArray<VESpeechJob *> *_waiting;
  VESpeechJob *_current;
  /* One of both works for the current one. */
  VEBackgroundTask *_listener;
  id<VESpeechRecognizer> _recognizer;
  BOOL _paused;
  double _progress;
  NSMutableDictionary<NSString *, NSError *> *_errors;
  NSTimer *_timer;

  /* Of the current one. */
  NSString *_modelID;
  NSString *_language;
  VESpeech *_speech;
  BOOL _again;
  VESoundLevels *_levels;
  NSArray<NSArray<NSNumber *> *> *_ranges;
  /* The range that is being recognized, and how far. */
  NSUInteger _range;
  double _reached;
  NSDate *_saved;
}

@synthesize isBusy = _isBusy;

+ (instancetype)sharedQueue
{
  static VESpeechQueue *queue = nil;
  if (queue == nil)
    queue = [self new];
  return queue;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _waiting = [NSMutableArray new];
      _errors = [NSMutableDictionary new];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(applicationWillTerminate:)
               name: @"NSApplicationWillTerminateNotification"
             object: nil];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_timer invalidate];
  [self stopCurrent];
  [_service release];
  [_isBusy release];
  [_waiting release];
  [_errors release];
  [super dealloc];
}

- (id<VESpeechService>)service
{
  if (_service == nil)
    _service = [VESpeechEngine new];
  return _service;
}

- (void)setService:(id<VESpeechService>)service
{
  ASSIGN(_service, service);
  [self lookAgain];
}

- (void)didChangeFile:(NSString *)path
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VESpeechQueueDidChangeNotification object: self
                userInfo: @{ @"files": path != nil ? @[ path ] : @[] }];
}

#pragma mark - The model

- (VESpeechModel *)modelWithID:(NSString *)modelID
{
  if (modelID != nil)
    for (VESpeechModel *model in [self.service models])
      if ([model.identifier isEqualToString: modelID])
        return model;
  return nil;
}

/* A model for English writes down nonsense in any other language. */
- (BOOL)canUse:(VESpeechModel *)model
{
  return model.isInstalled && (!model.isEnglishOnly
    || [[VEPreferences sharedPreferences].speechLanguage
         isEqualToString: @"en"]);
}

- (NSString *)modelID
{
  if (![self.service isAvailable])
    return nil;
  for (NSString *modelID in @[
         [VEPreferences sharedPreferences].speechModelID ?: @"",
         [self.service recommendedModelID] ?: @"" ])
    if ([self canUse: [self modelWithID: modelID]])
      return modelID;
  VESpeechModel *largest = nil;
  for (VESpeechModel *model in [self.service models])
    if ([self canUse: model] && (largest == nil || model.size > largest.size))
      largest = model;
  return largest.identifier;
}

- (NSString *)modelIDToFetch
{
  if ([self modelID] != nil || ![self.service isAvailable])
    return nil;
  VESpeechModel *chosen =
    [self modelWithID: [VEPreferences sharedPreferences].speechModelID];
  return chosen.identifier ?: [self.service recommendedModelID];
}

#pragma mark - Asking

- (VESpeechJob *)jobForFile:(NSString *)path
{
  if ([[_current path] isEqualToString: path])
    return _current;
  for (VESpeechJob *job in _waiting)
    if ([job->_path isEqualToString: path])
      return job;
  return nil;
}

- (VESpeech *)knownOfFile:(NSString *)path
{
  return [[VESpeechStore sharedStore]
    speechOfFile: path model: [self modelID]
        language: [VEPreferences sharedPreferences].speechLanguage];
}

- (void)recognizeFile:(NSString *)path length:(double)seconds
           vocabulary:(NSArray<NSString *> *)vocabulary forOwner:(id)owner
{
  if (path == nil || seconds <= 0.0
      || ([self knownOfFile: path].isComplete
          && ![[VESpeechStore sharedStore] isWantedAgain: path]))
    return;
  [_errors removeObjectForKey: path];
  [[VESpeechStore sharedStore] setWanted: YES file: path];
  VESpeechJob *job = [self jobForFile: path];
  if (job == nil)
    {
      job = [[VESpeechJob new] autorelease];
      job->_path = [path copy];
      job->_length = seconds;
      job->_owners = [NSMutableSet new];
      [_waiting addObject: job];
    }
  ASSIGN(job->_vocabulary, vocabulary);
  [job->_owners addObject: [NSValue valueWithNonretainedObject: owner]];
  [self work];
  [self didChangeFile: path];
}

- (void)recognizeFileAgain:(NSString *)path length:(double)seconds
                vocabulary:(NSArray<NSString *> *)vocabulary
                  forOwner:(id)owner
{
  if (path == nil || [self jobForFile: path] != nil)
    return;
  VESpeechStore *store = [VESpeechStore sharedStore];
  [store forgetNewSpeechOfFile: path];
  [store setWantedAgain: YES file: path];
  [self recognizeFile: path length: seconds vocabulary: vocabulary
             forOwner: owner];
}

- (void)resumeFile:(NSString *)path length:(double)seconds
        vocabulary:(NSArray<NSString *> *)vocabulary forOwner:(id)owner
{
  if ([[VESpeechStore sharedStore] isWanted: path])
    [self recognizeFile: path length: seconds vocabulary: vocabulary
               forOwner: owner];
}

- (void)removeOwner:(id)owner
{
  NSValue *key = [NSValue valueWithNonretainedObject: owner];
  for (VESpeechJob *job in [[_waiting copy] autorelease])
    {
      [job->_owners removeObject: key];
      if ([job->_owners count] == 0)
        [_waiting removeObject: job];
    }
  if (_current != nil)
    {
      [_current->_owners removeObject: key];
      if ([_current->_owners count] == 0)
        {
          [self stopCurrent];
          [self work];
        }
    }
}

- (void)cancelFile:(NSString *)path
{
  VESpeechJob *job = [[[self jobForFile: path] retain] autorelease];
  [[VESpeechStore sharedStore] setWanted: NO file: path];
  [[VESpeechStore sharedStore] setWantedAgain: NO file: path];
  [_errors removeObjectForKey: path];
  if (job == nil)
    return;
  if (job == _current)
    [self stopCurrent];
  else
    [_waiting removeObject: job];
  [[VESpeechStore sharedStore] forgetNewSpeechOfFile: path];
  [self work];
  [self didChangeFile: path];
}

- (void)lookAgain
{
  /* With another model or language it begins with that. */
  if (_current != nil && !([_modelID isEqualToString: [self modelID]]
        && [_language ?: @"" isEqualToString:
             [VEPreferences sharedPreferences].speechLanguage ?: @""]))
    {
      VESpeechJob *job = [[_current retain] autorelease];
      [self stopCurrent];
      [_waiting insertObject: job atIndex: 0];
    }
  [self work];
  [self didChangeFile: nil];
}

- (VESpeechState)stateOfFile:(NSString *)path
{
  VESpeechJob *job = [self jobForFile: path];
  if (job == nil)
    return _errors[path] != nil ? VESpeechStateFailed
      : [self knownOfFile: path].isComplete ? VESpeechStateComplete
      : VESpeechStateNone;
  if (![self.service isAvailable])
    return VESpeechStateNoService;
  if (job == _current)
    return _paused ? VESpeechStatePaused : VESpeechStateRunning;
  if ([self modelID] == nil)
    return VESpeechStateNoModel;
  return _current == nil ? VESpeechStatePaused : VESpeechStateWaiting;
}

- (double)progressOfFile:(NSString *)path
{
  return [[_current path] isEqualToString: path] ? _progress : 0.0;
}

- (NSError *)errorOfFile:(NSString *)path
{
  return path != nil ? _errors[path] : nil;
}

#pragma mark - Working

/* Goes on, stands still or begins with the next one, whatever is right
 * now. */
- (void)work
{
  if (_current == nil && [_waiting count] == 0)
    {
      [_timer invalidate];
      _timer = nil;
      return;
    }
  if (_timer == nil)
    {
      _timer = [NSTimer timerWithTimeInterval: kLookEvery target: self
        selector: @selector(look:) userInfo: nil repeats: YES];
      /* The common modes are none in GNUstep. The names of those of the
       * AppKit, because this knows nothing of it. */
      for (NSString *mode in @[ NSDefaultRunLoopMode,
                                @"NSModalPanelRunLoopMode",
                                @"NSEventTrackingRunLoopMode" ])
        [[NSRunLoop currentRunLoop] addTimer: _timer forMode: mode];
    }
  BOOL busy = _isBusy != nil && _isBusy();
  if (_current != nil)
    {
      if (busy == _paused)
        return;
      if (_recognizer == nil)
        {
          /* Reading the sound again takes a few seconds, so that is simply
           * given up. */
          if (busy)
            {
              VESpeechJob *job = [[_current retain] autorelease];
              [self stopCurrent];
              [_waiting insertObject: job atIndex: 0];
              [self didChangeFile: job->_path];
            }
          return;
        }
      _paused = busy;
      if (busy)
        [_recognizer pause];
      else
        [_recognizer resume];
      [self didChangeFile: [_current path]];
      return;
    }
  if (busy || [self modelID] == nil)
    return;
  _current = [_waiting[0] retain];
  [_waiting removeObjectAtIndex: 0];
  [self beginCurrent];
}

- (void)look:(NSTimer *)timer
{
  (void)timer;
  [self work];
}

- (void)beginCurrent
{
  VESpeechStore *store = [VESpeechStore sharedStore];
  ASSIGNCOPY(_modelID, [self modelID]);
  ASSIGNCOPY(_language, [VEPreferences sharedPreferences].speechLanguage);
  _again = [store isWantedAgain: [_current path]];
  VESpeech *begun = _again
    ? [store newSpeechOfFile: [_current path] model: _modelID
                    language: _language]
    : [store ownSpeechOfFile: [_current path] model: _modelID
                    language: _language];
  ASSIGN(_speech, begun ?: [[VESpeech new] autorelease]);
  _paused = NO;
  _progress = 0.0;
  ASSIGN(_levels, [store levelsOfFile: [_current path]]);
  if (_levels != nil)
    {
      [self recognizeCurrent];
      return;
    }

  NSString *path = [[[_current path] copy] autorelease];
  __block NSError *problem = nil;
  _listener = [[VEBackgroundTask taskWithWorkBlock: ^(VEBackgroundTask *task) {
    NSError *error = nil;
    task.result = [VESoundLevels levelsOfFile: path task: task error: &error];
    problem = [error retain];
  }] retain];
  __block VESpeechQueue *queue = self;
  _listener.completionHandler = ^(VEBackgroundTask *task) {
    [problem autorelease];
    [queue listener: task didEndWithError: problem];
  };
  [_listener start];
}

- (void)listener:(VEBackgroundTask *)task didEndWithError:(NSError *)error
{
  if (task != _listener)
    return;
  [_listener autorelease];
  _listener = nil;
  if (task.result == nil)
    {
      [self endCurrentWithError: error];
      return;
    }
  ASSIGN(_levels, task.result);
  [[VESpeechStore sharedStore] setLevels: _levels ofFile: [_current path]];
  [self recognizeCurrent];
}

- (void)recognizeCurrent
{
  ASSIGN(_ranges, [_speech missingInLength: _current->_length]);
  _range = 0;
  if ([_ranges count] == 0)
    {
      [self endCurrentWithError: nil];
      return;
    }
  _reached = [_ranges[0][0] doubleValue];
  ASSIGN(_saved, [NSDate date]);
  _recognizer = [[self.service recognizerWithModelID: _modelID] retain];
  NSError *error = nil;
  if (![_recognizer recognizeFile: [_current path] ranges: _ranges
                         language: _language
                       vocabulary: _current->_vocabulary delegate: self
                            error: &error])
    {
      [self endCurrentWithError: error];
      return;
    }
  [self didChangeFile: [_current path]];
}

- (BOOL)save:(NSError **)error
{
  ASSIGN(_saved, [NSDate date]);
  VESpeechStore *store = [VESpeechStore sharedStore];
  if (!_again)
    return [store setSpeech: _speech ofFile: [_current path] model: _modelID
                   language: _language error: error];
  return _speech.isComplete
    ? [store useNewSpeech: _speech ofFile: [_current path] model: _modelID
                 language: _language error: error]
    : [store setNewSpeech: _speech ofFile: [_current path] model: _modelID
                 language: _language error: error];
}

/* Leaves the current one as it is; nothing is told about it any more. */
- (void)stopCurrent
{
  if (_current == nil)
    return;
  [_listener cancel];
  [_listener autorelease];
  _listener = nil;
  if (_recognizer != nil)
    [self save: NULL];
  [_recognizer cancel];
  /* It may be the one that is telling us something right now. */
  [_recognizer autorelease];
  _recognizer = nil;
  [_current autorelease];
  _current = nil;
  _paused = NO;
  DESTROY(_speech);
  DESTROY(_levels);
  DESTROY(_ranges);
  DESTROY(_saved);
  DESTROY(_modelID);
  DESTROY(_language);
}

- (void)endCurrentWithError:(NSError *)error
{
  NSString *path = [[[_current path] retain] autorelease];
  if (error == nil)
    {
      ASSIGN(_speech, [_speech completeSpeech]);
      if ([self save: &error])
        [[VESpeechStore sharedStore] setWantedAgain: NO file: path];
    }
  if (error != nil)
    {
      NSLog(@"Speech recognition: %@: %@", path, error);
      _errors[path] = error;
    }
  [[VESpeechStore sharedStore] setWanted: NO file: path];
  [self stopCurrent];
  [self work];
  [self didChangeFile: path];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
  (void)notification;
  [_timer invalidate];
  _timer = nil;
  [_waiting removeAllObjects];
  [self stopCurrent];
}

#pragma mark - VESpeechRecognizerDelegate

- (NSArray<VESpokenWord *> *)wordsThatWereSaid:(NSArray<VESpokenWord *> *)words
{
  NSMutableArray<VESpokenWord *> *said = [NSMutableArray array];
  for (VESpokenWord *word in words)
    if ([[VESpokenWord plainText: word.text] length] > 0
        && [_levels highestLevelFrom: word.start - 0.2 to: word.end + 0.2]
             > kSilent)
      [said addObject: word];
  return said;
}

- (void)speechRecognizer:(id)recognizer
       didRecognizeWords:(NSArray<VESpokenWord *> *)words
                language:(NSString *)language
{
  if (recognizer != _recognizer || [words count] == 0)
    return;
  double end = [[words lastObject] end];
  /* The ranges before the one that these words are in have been heard to
   * their end. */
  while (_range + 1 < [_ranges count]
         && [[words firstObject] start] >= [_ranges[_range + 1][0] doubleValue]
              - 0.05)
    {
      ASSIGN(_speech, [_speech speechByAddingWords: @[] language: nil
        from: _reached to: [_ranges[_range][1] doubleValue]]);
      _range++;
      _reached = [_ranges[_range][0] doubleValue];
    }
  end = MIN(end, [_ranges[_range][1] doubleValue]);
  if (end <= _reached)
    end = _reached;
  ASSIGN(_speech, [_speech
    speechByAddingWords: [self wordsThatWereSaid: words] language: language
                   from: _reached to: end]);
  _reached = end;
  if (-[_saved timeIntervalSinceNow] >= kSaveEvery)
    [self save: NULL];
  else if (!_again)
    [[VESpeechStore sharedStore] keepInMemory: _speech ofFile: [_current path]
                                        model: _modelID language: _language];
  [self didChangeFile: [_current path]];
}

- (void)speechRecognizer:(id)recognizer didReach:(double)part
{
  if (recognizer != _recognizer)
    return;
  _progress = MIN(MAX(part, 0.0), 1.0);
  [self didChangeFile: [_current path]];
}

- (void)speechRecognizer:(id)recognizer didEndWithError:(NSError *)error
{
  if (recognizer == _recognizer)
    [self endCurrentWithError: error];
}

@end

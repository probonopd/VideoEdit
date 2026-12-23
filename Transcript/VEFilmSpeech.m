/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEFilmSpeech.h"

#import "VECapturePanel.h"
#import "VECommandStack.h"
#import "VEFilmExport.h"
#import "VEMediaAsset.h"
#import "VEPreferences+Speech.h"
#import "VEProject.h"
#import "VEProject+Speech.h"
#import "VESpeech.h"
#import "VESpeechQueue.h"
#import "VESpeechStore.h"
#import "VETranscript.h"
#import "VideoDocument.h"
#import "ViewerController.h"

#import <AppKit/AppKit.h>

NSString * const VETranscriptDidChangeNotification =
  @"VETranscriptDidChangeNotification";
NSString * const VEFilmSpeechDidChangeNotification =
  @"VEFilmSpeechDidChangeNotification";

@implementation VEFilmSpeech
{
  VideoDocument *_document;   // not retained
  VETranscript *_transcript;
  /* What it was made of, by the ID of the media. */
  NSDictionary<NSString *, VESpeech *> *_known;
}

+ (void)initialize
{
  if (self == [VEFilmSpeech class])
    [VEPreferences resetSpeechAsWell];
}

+ (BOOL)isComputerBusy
{
  if ([VEFilmExport isAnyRunning] || [[VECapturePanel sharedPanel] isRecording])
    return YES;
  for (id document in
         [[NSDocumentController sharedDocumentController] documents])
    if ([document isKindOfClass: [VideoDocument class]]
        && [[document viewerController] isPlaying])
      return YES;
  return NO;
}

- (instancetype)initWithDocument:(VideoDocument *)document
{
  self = [super init];
  if (self != nil)
    {
      _document = document;
      VESpeechQueue *queue = [VESpeechQueue sharedQueue];
      if (queue.isBusy == nil)
        queue.isBusy = ^BOOL { return [VEFilmSpeech isComputerBusy]; };
      NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
      [center addObserver: self
                 selector: @selector(commandStackDidChange:)
                     name: VECommandStackDidChangeNotification
                   object: document.commandStack];
      [center addObserver: self selector: @selector(queueDidChange:)
                     name: VESpeechQueueDidChangeNotification object: nil];
    }
  return self;
}

- (void)dealloc
{
  [self stop];
  [_transcript release];
  [_known release];
  [super dealloc];
}

- (void)stop
{
  if (_document == nil)
    return;
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  _document = nil;
  [[VESpeechQueue sharedQueue] removeOwner: self];
}

- (NSString *)pathOfAsset:(VEMediaAsset *)asset
{
  return asset.hasAudio && asset.mediaType != VEMediaTypeImage
    ? [asset.fileURL path] : nil;
}

- (void)update
{
  if (_document == nil)
    return;
  for (VEMediaAsset *asset in _document.project.assets)
    {
      NSString *path = [self pathOfAsset: asset];
      if (path != nil)
        [[VESpeechQueue sharedQueue]
          resumeFile: path length: asset.durationSeconds
          vocabulary: [_document.project correctedWords] forOwner: self];
    }
  [self transcriptIsOld];
}

#pragma mark - The transcript

/* Made when it is asked for, which it is not as long as nobody looks. The
 * notification comes once for all changes of a moment. */
- (void)transcriptIsOld
{
  DESTROY(_transcript);
  [NSObject cancelPreviousPerformRequestsWithTarget: self
    selector: @selector(tellAboutTranscript) object: nil];
  [self performSelector: @selector(tellAboutTranscript) withObject: nil
             afterDelay: 0.0
                inModes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                            NSEventTrackingRunLoopMode ]];
}

- (void)tellAboutTranscript
{
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VETranscriptDidChangeNotification
                  object: _document];
}

- (VESpeech *)speechOfAsset:(VEMediaAsset *)asset
{
  NSString *path = [self pathOfAsset: asset];
  return path == nil ? nil : [[VESpeechStore sharedStore]
    speechOfFile: path model: [[VESpeechQueue sharedQueue] modelID]
        language: [VEPreferences sharedPreferences].speechLanguage];
}

- (BOOL)isText:(NSString *)text saidInAsset:(VEMediaAsset *)asset
{
  NSArray<VESpokenWord *> *words = [self speechOfAsset: asset].words;
  if ([words count] == 0)
    return NO;
  NSDictionary<NSString *, NSString *> *corrections =
    _document.project.spokenCorrections[asset.uniqueID];
  if ([corrections count] > 0)
    {
      NSDictionary<NSString *, NSArray<NSString *> *> *placed =
        [VETranscript corrections: corrections
                         inSpeech: [self speechOfAsset: asset]];
      NSMutableArray<VESpokenWord *> *corrected = [NSMutableArray array];
      for (VESpokenWord *word in words)
        {
          NSString *right = placed[[word key]][1];
          [corrected addObject: right == nil ? word
            : [VESpokenWord wordWithText: right start: word.start
                                     end: word.end confidence: 1.0]];
        }
      words = corrected;
    }
  return [VETranscript words: words containText: text];
}

- (NSDictionary<NSString *, VESpeech *> *)knownSpeech
{
  /* So that it can be seen where words will come. Always the same one, for
   * what is the same is not made again. */
  static VESpeech *nothing = nil;
  if (nothing == nil)
    nothing = [VESpeech new];
  NSMutableDictionary<NSString *, VESpeech *> *known =
    [NSMutableDictionary dictionary];
  NSArray<VEMediaAsset *> *atWork = [self assetsAtWork];
  for (VEClip *clip in [_document.project clipsHeard])
    {
      if (known[clip.assetID] != nil)
        continue;
      VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
      VESpeech *speech = [self speechOfAsset: asset];
      if (speech == nil && [atWork containsObject: asset])
        speech = nothing;
      if (speech != nil)
        known[clip.assetID] = speech;
    }
  return known;
}

- (VETranscript *)transcript
{
  if (_document == nil)
    return nil;
  if (_transcript == nil)
    {
      ASSIGN(_known, [self knownSpeech]);
      _transcript = [[VETranscript alloc] initWithProject: _document.project
                                                   speech: _known];
    }
  return _transcript;
}

- (NSArray<VEMediaAsset *> *)assetsNotKnown
{
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  for (VEClip *clip in [_document.project clipsHeard])
    {
      VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
      if (asset != nil && ![assets containsObject: asset]
          && ![self speechOfAsset: asset].isComplete)
        [assets addObject: asset];
    }
  return assets;
}

- (void)commandStackDidChange:(NSNotification *)notification
{
  (void)notification;
  [self transcriptIsOld];
}

- (void)queueDidChange:(NSNotification *)notification
{
  NSArray<NSString *> *files = [notification userInfo][@"files"];
  BOOL ours = [files count] == 0;
  for (VEMediaAsset *asset in _document.project.assets)
    if ([files containsObject: [asset.fileURL path] ?: @""])
      ours = YES;
  if (!ours)
    return;
  /* Most of the time only the progress is another one. */
  if (_transcript == nil || ![[self knownSpeech] isEqual: _known])
    [self transcriptIsOld];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: VEFilmSpeechDidChangeNotification
                  object: _document];
}

#pragma mark - Recognizing

- (void)recordingDidArrive:(VEMediaAsset *)voice
{
  if (voice != nil && [VEPreferences sharedPreferences].recognizesRecordings)
    [self recognizeAssets: @[ voice ]];
}

- (void)recognizeAssets:(NSArray<VEMediaAsset *> *)assets
{
  for (VEMediaAsset *asset in assets)
    {
      NSString *path = [self pathOfAsset: asset];
      if (path != nil)
        [[VESpeechQueue sharedQueue]
          recognizeFile: path length: asset.durationSeconds
             vocabulary: [_document.project correctedWords] forOwner: self];
    }
}

- (void)recognizeAssetsAgain:(NSArray<VEMediaAsset *> *)assets
{
  for (VEMediaAsset *asset in assets)
    {
      NSString *path = [self pathOfAsset: asset];
      if (path != nil)
        [[VESpeechQueue sharedQueue]
          recognizeFileAgain: path length: asset.durationSeconds
                  vocabulary: [_document.project correctedWords]
                    forOwner: self];
    }
}

- (void)cancel
{
  for (VEMediaAsset *asset in [self assetsAtWork])
    [[VESpeechQueue sharedQueue] cancelFile: [asset.fileURL path]];
}

- (NSArray<VEMediaAsset *> *)assetsToRecognize
{
  NSMutableDictionary<NSString *, NSNumber *> *lengths =
    [NSMutableDictionary dictionary];
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  for (VEClip *clip in [_document.project clipsHeard])
    {
      VEMediaAsset *asset = [_document.project assetWithID: clip.assetID];
      if (![assets containsObject: asset])
        [assets addObject: asset];
      lengths[clip.assetID] = @([lengths[clip.assetID] doubleValue]
                                + clip.timelineDuration);
    }
  VESpeechQueue *queue = [VESpeechQueue sharedQueue];
  for (VEMediaAsset *asset in [[assets copy] autorelease])
    {
      VESpeechState state = [queue stateOfFile: [asset.fileURL path]];
      if (state != VESpeechStateNone && state != VESpeechStateFailed)
        [assets removeObject: asset];
    }
  [assets sortUsingComparator: ^NSComparisonResult(VEMediaAsset *a,
                                                   VEMediaAsset *b) {
    return [lengths[b.uniqueID] compare: lengths[a.uniqueID]];
  }];
  return assets;
}

- (NSArray<VEMediaAsset *> *)assetsInState:(BOOL (^)(VESpeechState))fits
{
  NSMutableArray<VEMediaAsset *> *assets = [NSMutableArray array];
  for (VEMediaAsset *asset in _document.project.assets)
    {
      NSString *path = [self pathOfAsset: asset];
      if (path != nil
          && fits([[VESpeechQueue sharedQueue] stateOfFile: path]))
        [assets addObject: asset];
    }
  return assets;
}

- (NSArray<VEMediaAsset *> *)assetsAtWork
{
  return [self assetsInState: ^BOOL(VESpeechState state) {
    return state != VESpeechStateNone && state != VESpeechStateComplete
      && state != VESpeechStateFailed;
  }];
}

- (NSArray<VEMediaAsset *> *)failedAssets
{
  return [self assetsInState: ^BOOL(VESpeechState state) {
    return state == VESpeechStateFailed;
  }];
}

@end

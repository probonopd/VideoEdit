/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MediaLibraryController+Recording.h"

#import "TimelineController.h"
#import "TimelineController+Recording.h"
#import "VEAddRecordingCommand.h"
#import "VEAssetCommands.h"
#import "VECaptureSession.h"
#import "VEClip+Keystrokes.h"
#import "VEEffect.h"
#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VEFilmSpeech.h"
#endif
#import "VEEffectCatalog.h"
#import "VEEditingCommands.h"
#import "VEImportQueue.h"
#import "VEInputEvents.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VESetProjectValueCommand.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VEVoiceCache.h"
#import "VideoDocument.h"
#import "ViewerController.h"

@interface MediaLibraryController (RecordingAccess)
- (void)prepareToShowProgress;
- (void)handleImportCompletion:(NSArray<VEMediaAsset *> *)assets
                        errors:(NSDictionary<NSURL *, NSError *> *)errors;
@end

@implementation MediaLibraryController (Recording)

- (void)importRecording:(VERecording *)recording atTime:(double)time
{
  if (_document == nil)
    return;
  NSMutableArray<NSURL *> *files = [NSMutableArray array];
  for (NSString *path in [recording mediaPaths])
    [files addObject: [NSURL fileURLWithPath: path]];
  [self prepareToShowProgress];
  [_importQueue importFiles: files
      completionHandler: ^(NSArray<VEMediaAsset *> *assets,
                          NSDictionary<NSURL *, NSError *> *errors)
    {
      if ([assets count] == 0 || _document == nil)
        {
          [self handleImportCompletion: assets errors: errors];
          return;
        }
      [self addAssets: assets ofRecording: recording atTime: time];
      [self handleImportCompletion: @[] errors: errors];
    }];
}

- (NSArray<VECommand *> *)commandsForFormatOf:(VEMediaAsset *)picture
{
  VEProject *project = _document.project;
  if (picture.width <= 0 || picture.height <= 0
      || [[project.timeline allClips] count] > 0)
    return @[];
  NSMutableArray<VECommand *> *commands = [NSMutableArray array];
  NSDictionary *values = @{ @"settings.width": @(picture.width),
                            @"settings.height": @(picture.height),
                            @"settings.fps": @(picture.framesPerSecond) };
  for (NSString *keyPath in values)
    if ([values[keyPath] doubleValue] > 0.0
        && ![values[keyPath] isEqual: [project valueForKeyPath: keyPath]])
      [commands addObject: [[[VESetProjectValueCommand alloc]
        initWithProject: project keyPath: keyPath value: values[keyPath]
                   name: _(@"Add Recording")] autorelease]];
  return commands;
}

- (VEClip *)clipForAsset:(VEMediaAsset *)asset from:(double)begin
                ofLength:(double)length
{
  VEClip *clip = [[VEClip clipWithAssetID: asset.uniqueID] autorelease];
  clip.sourceIn = begin;
  clip.sourceOut = length > 0.0 ? MIN(length, asset.durationSeconds)
                                : asset.durationSeconds;
  return clip;
}

- (void)addAssets:(NSArray<VEMediaAsset *> *)assets
      ofRecording:(VERecording *)recording
           atTime:(double)time
{
  VEProject *project = _document.project;
  VEMediaAsset *picture = nil;
  NSMutableArray<VEClip *> *sounds = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    if ([[asset.fileURL path] isEqualToString: recording.picturePath])
      picture = asset;
  /* No sound goes on after its picture. */
  double length = MAX(0.0, picture.durationSeconds - recording.unusableEnd);
  double unusable = recording.unusableStart;
  for (VEMediaAsset *asset in assets)
    if (asset.durationSeconds - recording.unusableEnd - unusable < 0.5)
      unusable = 0.0;
  for (NSString *path in [recording mediaPaths])
    for (VEMediaAsset *asset in assets)
      if (asset != picture && [[asset.fileURL path] isEqualToString: path])
        {
          VEClip *sound = [self clipForAsset: asset from: unusable
                                    ofLength: length];
          if (recording.enhancesVoice
              && [path isEqualToString: recording.voicePath])
            [VEVoiceRequest setEnhancesVoice: YES ofClip: sound];
          [sounds addObject: sound];
        }

  VEClip *film = picture != nil ? [self clipForAsset: picture from: unusable
                                            ofLength: length] : nil;
  if (film != nil && recording.showsClicks
      && [[[VEInputEvents eventsWithContentsOfFile: recording.eventsPath]
            clicks] count] > 0)
    {
      VEEffect *rings = [VEEffectCatalog freshEffectWithID: @"clicks"];
      rings.filePath = recording.eventsPath;
      [film.effects addObject: rings];
      [rings release];
    }
  NSArray<VECommand *> *format = [self commandsForFormatOf: picture];
  double height = [format count] > 0 ? picture.height
                                     : project.settings.height;
  NSArray<VEClip *> *captions = @[];
  if (film != nil && recording.showsKeys)
    captions = [film keystrokeCaptionsFromEvents:
      [VEInputEvents eventsWithContentsOfFile: recording.eventsPath]
                                     frameHeight: height];

  NSMutableArray<VECommand *> *parts =
    [NSMutableArray arrayWithArray: format];
  [parts addObject:
    [[[VEAddAssetsCommand alloc] initWithProject: project assets: assets]
      autorelease]];
  [parts addObject:
    [[[VEAddRecordingCommand alloc] initWithTimeline: project.timeline
                                             picture: film
                                              sounds: sounds
                                            captions: captions
                                              atTime: time] autorelease]];
  VEGroupCommand *command =
    [[[VEGroupCommand alloc] initWithName: _(@"Add Recording")
                                 commands: parts] autorelease];
  [_document.commandStack executeCommand: command];
#if VE_SPEECH
  for (VEMediaAsset *asset in assets)
    if ([[asset.fileURL path] isEqualToString: recording.voicePath])
      [_document.speech recordingDidArrive: asset];
#endif

  /* Play shows it, and the Clip menu is about it. */
  VEClip *first = film ?: [sounds firstObject];
  double begin = [[project.timeline clipWithID: first.uniqueID] timelineStart];
  TimelineController *controller = _document.timelineController;
  [controller timelineView].selectedClipIDs = @[ first.uniqueID ];
  [controller refreshAfterModelChange: self];
  [controller setPlayheadTime: begin];
  if ([captions count] > 0)
    [controller showCaptions];
  [_document.viewerController showTimelineAtTime: begin];
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEProxyPreparation.h"

#import <AppKit/AppKit.h>

#import "MainWindowController.h"
#import "MediaLibraryController.h"
#import "TimelineController.h"
#import "VECapturePanel.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEFilmExport.h"
#import "VEMLTEngine.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VESetProjectValueCommand.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "ViewerController.h"
#import "VideoDocument.h"

@implementation VEProxyPreparation
{
  VideoDocument *_document;   // not retained
  VEProxyMode _mode;
  BOOL _modeIsKnown;
  BOOL _stopped;
  BOOL _asking;
  BOOL _askIsDue;
  NSUInteger _questionsAsked;
  BOOL (^_answer)(NSString *);
  /* What the film is shown from, to see when that changes. */
  NSArray<NSString *> *_shown;
}

@synthesize questionsAsked = _questionsAsked;
@synthesize answer = _answer;

/* Nothing is measured or made while a film plays, while the screen is
 * recorded (or sent live, which is a recording) and while a film is
 * exported. */
+ (void)watchApplication
{
  static BOOL watching = NO;
  if (watching)
    return;
  watching = YES;
  [VEProxyManager sharedManager].busyTest = ^BOOL {
    if ([VEFilmExport isAnyRunning]
        || [[VECapturePanel sharedPanel] isRecording])
      return YES;
    for (id document in [[NSDocumentController sharedDocumentController]
                          documents])
      if ([document isKindOfClass: [VideoDocument class]]
          && [[(VideoDocument *) document viewerController] isPlaying])
        return YES;
    return NO;
  };
  /* At the moment a film starts, not half a second later. */
  [[NSNotificationCenter defaultCenter]
    addObserverForName: VEViewerPlaybackStateDidChangeNotification
    object: nil queue: nil usingBlock: ^(NSNotification *notification) {
      (void)notification;
      [[VEProxyManager sharedManager] look];
    }];
}

- (instancetype)initWithDocument:(VideoDocument *)document
{
  self = [super init];
  if (self != nil)
    {
      _document = document;
      [VEProxyPreparation watchApplication];
      NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
      [center addObserver: self
                 selector: @selector(commandStackDidChange:)
                     name: VECommandStackDidChangeNotification
                   object: document.commandStack];
      [center addObserver: self
                 selector: @selector(proxiesDidChange:)
                     name: VEProxyManagerDidChangeNotification
                   object: nil];
    }
  return self;
}

- (void)dealloc
{
  [self stop];
  [_shown release];
  [_answer release];
  [super dealloc];
}

- (void)stop
{
  if (_document == nil)
    return;
  _document = nil;
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [[VEProxyManager sharedManager] setAssets: nil making: NO forOwner: self];
}

/* The films of the library, those of the film first. */
- (NSArray<VEMediaAsset *> *)films
{
  VEProject *project = _document.project;
  NSMutableArray *films = [NSMutableArray array];
  NSMutableSet *taken = [NSMutableSet set];
  for (VETrack *track in project.timeline.tracks)
    for (VEClip *clip in track.clips)
      {
        if (clip.assetID == nil || [taken containsObject: clip.assetID])
          continue;
        VEMediaAsset *asset = [project assetWithID: clip.assetID];
        if (asset.mediaType != VEMediaTypeVideo)
          continue;
        [taken addObject: clip.assetID];
        [films addObject: asset];
      }
  for (VEMediaAsset *asset in project.assets)
    if (asset.mediaType == VEMediaTypeVideo
        && ![taken containsObject: asset.uniqueID])
      [films addObject: asset];
  return films;
}

/* The proxies the film would be shown from now. */
- (NSArray<NSString *> *)proxiesToShow
{
  NSMutableArray *paths = [NSMutableArray array];
  if (_mode != VEProxyModeAutomatic)
    return paths;
  for (VEMediaAsset *asset in [self films])
    {
      NSString *path = [[VEProxyManager sharedManager]
        proxyPathForAsset: asset];
      [paths addObject: path ?: @""];
    }
  return paths;
}

/* Shows the film from the proxies that are there, or from its files, at
 * the picture it stands on. */
- (void)showFilm
{
  NSArray *paths = [self proxiesToShow];
  VEMLTEngine *engine = (VEMLTEngine *) _document.engine;
  BOOL uses = _mode == VEProxyModeAutomatic;
  if (![engine isKindOfClass: [VEMLTEngine class]]
      || (engine.useProxies == uses && [paths isEqualToArray: _shown]))
    return;
  ASSIGN(_shown, paths);
  engine.useProxies = uses;
  [engine projectDidChange];
  [_document.timelineController syncEngineWithTimeline];
}

- (void)update
{
  if (_document == nil)
    return;
  VEProxyManager *manager = [VEProxyManager sharedManager];
  VEProxyMode mode = _document.project.settings.proxyMode;
  if (_modeIsKnown && mode != _mode && mode == VEProxyModeAutomatic)
    {
      /* Asked for anew: what was stopped or removed is made again. */
      _stopped = NO;
      [manager makeAgain];
    }
  _mode = mode;
  _modeIsKnown = YES;
  if (mode == VEProxyModeNever)
    [manager setAssets: nil making: NO forOwner: self];
  else
    [manager setAssets: [self films]
                making: mode == VEProxyModeAutomatic && !_stopped
              forOwner: self];
  [self showFilm];
  [self considerAsking];
  [_document.mediaLibraryController proxyActivityDidChange];
}

- (void)stopMaking
{
  _stopped = YES;
  [self update];
}

- (void)commandStackDidChange:(NSNotification *)notification
{
  (void)notification;
  [self update];
}

- (void)proxiesDidChange:(NSNotification *)notification
{
  if (_document == nil)
    return;
  if ([[notification userInfo][VEProxyManagerFilmsChangedKey] boolValue])
    [self showFilm];
  [self considerAsking];
  [_document.mediaLibraryController proxyActivityDidChange];
}

#pragma mark - What the library shows

- (NSString *)activityText
{
  VEProxyManager *manager = [VEProxyManager sharedManager];
  if (_document == nil || _mode != VEProxyModeAutomatic || _stopped)
    return nil;
  NSArray<VEMediaAsset *> *left = [manager assetsToMakeForOwner: self];
  if ([left count] == 0)
    return nil;
  if (manager.isHeld)
    return _(@"Proxies wait while something is played, recorded or exported");
  VEMediaAsset *inWork = manager.assetInWork;
  VEMediaAsset *named = inWork != nil ? inWork : [left firstObject];
  NSString *name = named.name ?: [named.fileURL.path lastPathComponent];
  if ([left count] == 1)
    return [NSString stringWithFormat: _(@"Making proxy: %@"), name];
  return [NSString stringWithFormat: _(@"Making proxy: %@ (%lu more)"),
                   name, (unsigned long) [left count] - 1];
}

- (double)activityFraction
{
  return [VEProxyManager sharedManager].fractionInWork;
}

#pragma mark - Ask

- (void)considerAsking
{
  if (_document == nil || _mode != VEProxyModeAsk || _asking || _askIsDue)
    return;
  VEProxyManager *manager = [VEProxyManager sharedManager];
  if ([manager countToMeasureForOwner: self] > 0
      || [[manager assetsToMakeForOwner: self] count] == 0)
    return;
  /* Never from inside whatever led here: an import that is finishing, a
   * dialog that is closing. */
  _askIsDue = YES;
  [self performSelector: @selector(ask) withObject: nil afterDelay: 0.0
                inModes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
}

+ (NSString *)wordsForSeconds:(double)seconds
{
  if (seconds < 90.0)
    return _(@"about a minute");
  if (seconds < 5400.0)
    return [NSString stringWithFormat: _(@"about %d minutes"),
                     (int) lrint(seconds / 60.0)];
  return [NSString stringWithFormat: _(@"about %.1f hours"),
                   seconds / 3600.0];
}

- (void)ask
{
  _askIsDue = NO;
  if (_document == nil || _mode != VEProxyModeAsk || _asking)
    return;
  VEProxyManager *manager = [VEProxyManager sharedManager];
  NSArray<VEMediaAsset *> *films = [manager assetsToMakeForOwner: self];
  if ([films count] == 0)
    return;
  NSWindow *window = [_document.mainWindowController window];
  if (_answer == nil && ![window isVisible])
    {
      /* The project is still being opened. */
      _askIsDue = YES;
      [self performSelector: @selector(ask) withObject: nil afterDelay: 0.5];
      return;
    }
  NSString *size = [NSByteCountFormatter
    stringFromByteCount: [manager bytesOfProxiesForAssets: films]
             countStyle: NSByteCountFormatterCountStyleFile];
  NSString *time = [VEProxyPreparation
    wordsForSeconds: [manager secondsToMakeAssets: films]];
  NSString *question = [films count] == 1
    ? [NSString stringWithFormat:
        _(@"One video of this project plays badly on this computer. Making a proxy for it takes %@ in the background and %@ on the disk."),
        time, size]
    : [NSString stringWithFormat:
        _(@"%lu videos of this project play badly on this computer. Making proxies for them takes %@ in the background and %@ on the disk."),
        (unsigned long) [films count], time, size];

  _asking = YES;
  _questionsAsked++;
  BOOL make;
  if (_answer != nil)
    make = _answer(question);
  else
    {
      NSAlert *alert = [[NSAlert new] autorelease];
      [alert setMessageText: _(@"Make Proxies?")];
      [alert setInformativeText: question];
      [alert addButtonWithTitle: _(@"Make Proxies")];
      [alert addButtonWithTitle: _(@"Use Originals")];
      [alert setAlertStyle: NSInformationalAlertStyle];
      make = [alert runModal] == NSAlertFirstButtonReturn;
    }
  _asking = NO;
  /* The project may have gone while the question stood there. */
  if (_document == nil)
    return;
  VESetProjectValueCommand *command = [[[VESetProjectValueCommand alloc]
    initWithProject: _document.project
            keyPath: @"settings.proxyMode"
              value: @(make ? VEProxyModeAutomatic : VEProxyModeNever)
               name: _(@"Proxies")] autorelease];
  [_document.commandStack executeCommand: command];
  [_document.timelineController refreshAfterModelChange: nil];
}

@end

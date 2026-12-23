/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEFilmExport.h"
#import <AppKit/AppKit.h>
#import "VEBackgroundTask.h"
#import "VEExportFinisher.h"
#import "VEExportSettings.h"
#import "VEExportTask.h"
#import "VEMLTEngine.h"
#import "VEMediaEngine.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEVoiceCache.h"
#import "VEVoiceWait.h"

static NSInteger running = 0;

@implementation VEFilmExport
{
  VEProject *_project;
  VEExportSettings *_settings;
  NSDictionary *_taskSettings;
  /* Where the film is while it is rendered, see VEExportFinisher. */
  NSString *_workingPath;
  VEVoiceWait *_voiceWait;
  VEExportTask *_task;
  /* Of the film as it is rendered. */
  double _seconds;
  NSArray<NSDictionary *> *_chapters;
}

+ (BOOL)isAnyRunning
{
  return running > 0;
}

- (instancetype)initWithProject:(VEProject *)project
                       settings:(VEExportSettings *)settings
                           path:(NSString *)path
{
  self = [super init];
  if (self != nil)
    {
      _project = [project retain];
      _settings = [settings retain];
      _path = [path copy];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_changeHandler release];
  [_completionHandler release];
  [_project release];
  [_settings release];
  [_taskSettings release];
  [_path release];
  [_workingPath release];
  [_voiceWait release];
  [_task release];
  [_chapters release];
  [super dealloc];
}

- (BOOL)isRunning
{
  return _phase != VEFilmExportPhaseNotStarted
         && _phase != VEFilmExportPhaseOver;
}

- (void)setPhase:(VEFilmExportPhase)phase progress:(double)progress
{
  _phase = phase;
  _progress = progress;
  if (_changeHandler != nil)
    _changeHandler();
}

- (void)start
{
  if (_phase != VEFilmExportPhaseNotStarted)
    return;
  /* Until -endWithWarning:error:. */
  [self retain];
  running++;
  _workingPath = [[VEExportFinisher workingPathForPath: _path] copy];
  _taskSettings = [[_settings taskSettingsForProject: _project] copy];
  /* An application that quits must not leave half a film behind. */
  [[NSNotificationCenter defaultCenter]
    addObserver: self
       selector: @selector(applicationWillTerminate:)
           name: NSApplicationWillTerminateNotification
         object: nil];

  if (_settings.purpose == VEExportPurposePicture)
    {
      [self setPhase: VEFilmExportPhaseRendering progress: 0.0];
      [self performSelector: @selector(renderPicture) withObject: nil
                 afterDelay: 0.0
                    inModes: @[ NSDefaultRunLoopMode,
                                NSModalPanelRunLoopMode ]];
    }
  else if ([[VEVoiceRequest requestsOfProject: _project] count] > 0)
    [self waitForVoices];
  else
    [self render];
}

- (void)waitForVoices
{
  __block VEFilmExport *export = self;
  _voiceWait = [[VEVoiceWait alloc] initWithProject: _project
    progress: ^(double progress) {
      [export setPhase: VEFilmExportPhaseVoices progress: progress];
    }
    completion: ^(NSError *error) {
      [export voicesDidEndWithError: error];
    }];
  [self setPhase: VEFilmExportPhaseVoices progress: 0.0];
  [_voiceWait start];
}

- (void)voicesDidEndWithError:(NSError *)error
{
  [_voiceWait autorelease];
  _voiceWait = nil;
  if (error != nil)
    [self endWithWarning: nil error: error];
  else
    [self render];
}

- (void)render
{
  _seconds = [_project.timeline totalDuration];
  _chapters = [[_settings chaptersOfProject: _project] copy];
  /* Built for the export's own profile, not the preview's: the film
   * would run too fast or too slow when melt encodes a graph whose frame
   * numbers mean another frame rate. */
  NSError *error = nil;
  NSString *xmlString =
    [VEMLTEngine exportXMLStringForProject: _project
                                     width: [_taskSettings[VEExportWidthKey]
                                              integerValue]
                                    height: [_taskSettings[VEExportHeightKey]
                                              integerValue]
                                       fps: [_taskSettings[VEExportFPSKey]
                                              doubleValue]
                                     error: &error];
  if (xmlString == nil)
    {
      [self endWithWarning: nil error: error];
      return;
    }

  __block VEFilmExport *export = self;
  _task = [[VEExportTask alloc]
    initWithXMLString: xmlString
            outputURL: [NSURL fileURLWithPath: _workingPath]
             settings: _taskSettings];
  _task.progressHandler = ^(double fraction, double elapsed) {
    (void)elapsed;
    if (export->_phase == VEFilmExportPhaseRendering)
      [export setPhase: VEFilmExportPhaseRendering progress: fraction];
  };
  _task.completionHandler = ^(NSURL *url, NSError *failure) {
    (void)url;
    if (failure != nil)
      [export endWithWarning: nil error: failure];
    else
      [export finish];
  };
  [self setPhase: VEFilmExportPhaseRendering progress: 0.0];
  [_task start];
}

- (void)renderPicture
{
  VEMLTEngine *engine = [[[VEMLTEngine alloc] init] autorelease];
  engine.useProxies = NO;
  [engine setPreviewSize: NSMakeSize(_project.settings.width,
                                     _project.settings.height)];
  NSError *error = nil;
  NSData *png = nil;
  if ([engine synchronizeWithProject: _project error: &error])
    {
      NSImage *image = [engine renderFrameAtTime: _pictureTime];
      NSBitmapImageRep *rep =
        [NSBitmapImageRep imageRepWithData: [image TIFFRepresentation]];
      png = [rep representationUsingType: NSPNGFileType properties: @{}];
      if (png == nil)
        error = [NSError errorWithDomain: VEMediaEngineErrorDomain
                                    code: VEMediaEngineErrorBadSettings
                                userInfo: @{ NSLocalizedDescriptionKey:
          _(@"The frame could not be drawn.") }];
    }
  if (png != nil
      && [png writeToFile: _workingPath options: 0 error: &error]
      && [VEExportFinisher moveWorkingFile: _workingPath toPath: _path
                                  replaces: _replacesFile error: &error])
    error = nil;
  [self endWithWarning: nil error: error];
}

/* The renderer is done; the film still has to be looked at and named. */
- (void)finish
{
  [self setPhase: VEFilmExportPhaseFinishing progress: 1.0];
  NSString *working = _workingPath;
  NSString *path = _path;
  BOOL replaces = _replacesFile;
  double seconds = _seconds;
  NSArray *chapters = _chapters;
  NSString *container = _taskSettings[VEExportFormatKey];
  VEBackgroundTask *task =
    [VEBackgroundTask taskWithWorkBlock: ^(VEBackgroundTask *running) {
      NSError *warning = nil;
      NSError *failure = nil;
      BOOL done = [VEExportFinisher finishWorkingFile: working
                                                 path: path
                                             replaces: replaces
                                      expectedSeconds: seconds
                                             chapters: chapters
                                            container: container
                                              warning: &warning
                                                error: &failure];
      running.result = @[ @(done), (id)warning ?: (id)[NSNull null],
                          (id)failure ?: (id)[NSNull null] ];
    }];
  __block VEFilmExport *export = self;
  task.completionHandler = ^(VEBackgroundTask *finished) {
    NSArray *result = finished.result;
    if ([result[0] boolValue])
      [export endWithWarning: result[1] == [NSNull null] ? nil : result[1]
                       error: nil];
    else
      [export endWithWarning: nil error: result[2]];
  };
  [task start];
  [task release];
}

- (void)removeWorkingFile
{
  [[NSFileManager defaultManager] removeItemAtPath: _workingPath error: NULL];
}

- (void)endWithWarning:(NSError *)warning error:(NSError *)error
{
  if (_phase == VEFilmExportPhaseOver)
    return;
  BOOL cancelled = [[error domain] isEqualToString: VEMediaEngineErrorDomain]
                   && [error code] == VEMediaEngineErrorCancelled;
  /* Asked before the unfinished film makes room again. */
  if (error != nil && !cancelled)
    error = [VEExportFinisher diskFullErrorForPath: _path] ?: error;
  if (error != nil)
    [self removeWorkingFile];
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  _phase = VEFilmExportPhaseOver;
  running--;
  void (^completion)(NSError *, NSError *) =
    [[_completionHandler retain] autorelease];
  self.completionHandler = nil;
  self.changeHandler = nil;
  if (completion != nil)
    completion(warning, error);
  [self autorelease];
}

- (void)cancel
{
  if (_phase == VEFilmExportPhaseRendering && _task != nil)
    {
      /* It answers when the renderer has stopped. */
      [_task cancel];
      return;
    }
  if (![self isRunning] || _phase == VEFilmExportPhaseFinishing)
    return;
  [_voiceWait cancel];
  [_voiceWait autorelease];
  _voiceWait = nil;
  [self endWithWarning: nil error:
    [NSError errorWithDomain: VEMediaEngineErrorDomain
                        code: VEMediaEngineErrorCancelled userInfo: nil]];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
  (void)notification;
  [self cancel];
  [self removeWorkingFile];
}

@end

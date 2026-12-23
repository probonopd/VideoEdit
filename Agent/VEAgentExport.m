/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentExport.h"
#import "VEAgentControllerPrivate.h"
#import "VEAgentJobs.h"
#import "VEAgentSupport.h"
#import "VECapturePanel.h"
#import "VEExportSettings.h"
#import "VEFilmExport.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VideoDocument.h"

typedef struct
{
  NSString *name;
  VEExportPurpose purpose;
} VEPurposeName;

static const VEPurposeName kNames[] = {
  { @"best", VEExportPurposeBest }, { @"web", VEExportPurposeWeb },
  { @"screen", VEExportPurposeScreen },
  { @"vertical", VEExportPurposeUpright },
  { @"mail", VEExportPurposeMail }, { @"audio", VEExportPurposeSound },
  { @"picture", VEExportPurposePicture }, { @"720p", VEExportPurpose720 },
  { @"1080p", VEExportPurpose1080 }, { @"2160p", VEExportPurpose2160 },
};
static const size_t kNameCount = sizeof (kNames) / sizeof (kNames[0]);

@implementation VEAgentExport
{
  VEFilmExport *_export;
  VEExportSettings *_settings;
  NSString *_purposeName;
  /* Not the film: the user can close it meanwhile. */
  NSString *_filmID;
  NSUInteger _revision;
  double _length;
  BOOL _waitedForVoices;
  NSString *_job;
}

+ (NSArray<NSString *> *)purposes
{
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (size_t i = 0; i < kNameCount; i++)
    [names addObject: kNames[i].name];
  return names;
}

static NSString *
VERefuse (NSError **error, NSInteger code, NSString *text)
{
  if (error != NULL)
    *error = VEAgentError (code, @"%@", text);
  return nil;
}

+ (NSString *)startWithParams:(NSDictionary *)params
                         film:(VideoDocument *)film
                        error:(NSError **)error
{
  VEAgentController *agent = [VEAgentController sharedController];
  VEProject *project = film.project;
  if (![agent film: film hasRevision: params[@"revision"] error: error])
    return nil;
  if ([VEFilmExport isAnyRunning])
    return VERefuse (error, VEAgentErrorBusy,
      @"Another export is running. Wait until it is over.");
  if ([[VECapturePanel sharedPanel] isRecording])
    return VERefuse (error, VEAgentErrorBusy,
      @"The user is recording, and an export would make the recording "
      @"stutter. Wait until it is over.");

  NSString *name = params[@"purpose"];
  if (name == nil)
    name = [VEExportSettings isScreenRecording: project] ? @"screen" : @"best";
  VEExportPurpose purpose = kNames[[[self purposes] indexOfObject: name]]
    .purpose;
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: purpose project: project];
  settings.includesChapters = [VEExportSettings hasNamedMarkers: project];

  NSNumber *time = params[@"time"] == nil ? nil
    : [agent timeFromValue: params[@"time"] film: film];
  if ((params[@"time"] != nil) != (purpose == VEExportPurposePicture))
    return VERefuse (error, VEAgentErrorParameters,
      @"time is needed for a picture, and only for that.");
  if (purpose == VEExportPurposePicture
      && (time == nil
          || [time doubleValue] >= [project.timeline totalDuration]))
    return VERefuse (error, VEAgentErrorParameters,
      @"time has to be inside the film.");

  NSString *path = [params[@"path"] stringByStandardizingPath];
  NSString *problem =
    [agent problemWithNewPath: path extension: [settings fileExtension]];
  if (problem != nil)
    return VERefuse (error, VEAgentErrorRefused, problem);
  NSError *reason = [settings problemWithPath: path project: project];
  if (reason != nil)
    return VERefuse (error, VEAgentErrorRefused,
      [NSString stringWithFormat: @"%@ %@", [reason localizedDescription],
        [reason localizedRecoverySuggestion]]);

  VEFilmExport *export =
    [[[VEFilmExport alloc] initWithProject: project settings: settings
                                      path: path] autorelease];
  export.pictureTime = [time doubleValue];
  VEAgentExport *run = [[self new] autorelease];
  run->_export = [export retain];
  run->_settings = [settings retain];
  run->_purposeName = [name copy];
  run->_filmID = [film.identifier copy];
  run->_revision = film.revision;
  run->_length = [project.timeline totalDuration];
  [run start];
  return run->_job;
}

- (void)dealloc
{
  [_export release];
  [_settings release];
  [_purposeName release];
  [_filmID release];
  [_job release];
  [super dealloc];
}

/* The blocks of the export hold on to this until it is over. */
- (void)start
{
  VEFilmExport *export = _export;
  _job = [[[VEAgentJobs sharedJobs] startJobNamed: @"Export" cancel: ^{
    [export cancel];
  }] copy];
  [self showAs: _(@"Exporting %@")];
  export.changeHandler = ^{
    [self exportDidChange];
  };
  export.completionHandler = ^(NSError *warning, NSError *error) {
    if (error == nil)
      [self tellThatItIsDone];
    [[VEAgentJobs sharedJobs] finishJob: _job
      result: error != nil ? (id)[self errorFrom: error]
                           : (id)[self resultWithWarning: warning]];
  };
  [export start];
}

- (void)showAs:(NSString *)format
{
  [[VEAgentJobs sharedJobs]
    showJob: _job
      title: [NSString stringWithFormat: format,
                       [_export.path lastPathComponent]]];
}

- (void)tellThatItIsDone
{
  VEAgentController *agent = [VEAgentController sharedController];
  VideoDocument *film = [agent documentWithID: _filmID error: NULL];
  if (film != nil)
    [agent showChange: [NSString stringWithFormat: _(@"%@ is exported"),
                                 [_export.path lastPathComponent]]
               ofFilm: film];
}

- (void)exportDidChange
{
  double progress = _export.progress;
  if (_export.phase == VEFilmExportPhaseVoices)
    {
      if (!_waitedForVoices)
        [self showAs: _(@"Preparing voices for %@")];
      _waitedForVoices = YES;
      progress *= 0.5;
    }
  else if (_waitedForVoices)
    {
      /* The user could go on editing while the voices were made. */
      VideoDocument *film = [[VEAgentController sharedController]
        documentWithID: _filmID error: NULL];
      if (progress == 0.0)
        [self showAs: _(@"Exporting %@")];
      if (progress == 0.0 && film != nil)
        {
          _revision = film.revision;
          _length = [film.project.timeline totalDuration];
        }
      progress = 0.5 + progress * 0.5;
    }
  [[VEAgentJobs sharedJobs] setProgress: progress ofJob: _job];
}

- (NSError *)errorFrom:(NSError *)error
{
  return VEAgentError (VEAgentErrorOperation, @"%@ %@",
    [error localizedDescription],
    [error localizedRecoverySuggestion] ?: @"Nothing was written.");
}

- (NSDictionary *)resultWithWarning:(NSError *)warning
{
  NSDictionary *attributes = [[NSFileManager defaultManager]
    attributesOfItemAtPath: _export.path error: NULL];
  NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:
    @{ @"document": _filmID, @"revision": @(_revision),
       @"path": _export.path, @"purpose": _purposeName,
       @"bytes": @([attributes fileSize]) }];
  if (_settings.purpose != VEExportPurposePicture)
    result[@"length"] = VEAgentRounded (_length, 3);
  if (_settings.purpose != VEExportPurposeSound)
    {
      result[@"width"] = @(_settings.width);
      result[@"height"] = @(_settings.height);
    }
  if (warning != nil)
    result[@"warning"] = [warning localizedDescription];
  return result;
}

@end

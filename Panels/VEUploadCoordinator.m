/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEBuildOptions.h"
#import "VEUploadCoordinator.h"
#import "VEErrorPanel.h"
#import "VEExportSettings.h"
#import "VEFilmExport.h"
#import "VEMLTEngine.h"
#import "VEPreferencesPanel.h"
#import "VEProject.h"
#import "VESubtitleFile.h"
#import "VEUploadAccount.h"
#import "VEUploadEndpoints.h"
#import "VEUploadErrors.h"
#import "VEUploadHTTP.h"
#import "VEUploadMetadata.h"
#import "VEUploadPanel.h"
#import "VEUploadProgressPanel.h"
#import "VEUploadStore.h"
#import "VEUploader.h"

/* YouTube's old limit for a thumbnail, which every channel can take. */
static const NSUInteger kLargestThumbnail = 2 * 1024 * 1024;
static const NSTimeInterval kStateInterval = 10.0;
static const NSInteger kStateQuestions = 60;

@implementation VEUploadOrder

- (void)dealloc
{
  [_metadata release];
  [_file release];
  [_project release];
  [_captionsLanguage release];
  [super dealloc];
}

@end

@implementation VEUploadCoordinator
{
  VEUploadProgressPanel *_progress;
  VEUploadOrder *_order;
  VEFilmExport *_export;
  VEUploader *_uploader;
  /* Of the upload that has just ended. */
  NSString *_link;
  NSString *_videoID;
  NSString *_resultText;
  NSTimer *_stateTimer;
  NSInteger _stateQuestions;
  BOOL _askingState;
  BOOL _browserMissing;
  BOOL _offersSetup;
  /* What could not be prepared on this side. */
  NSMutableArray *_notes;
}

+ (instancetype)sharedCoordinator
{
  static VEUploadCoordinator *shared = nil;
  if (shared == nil)
    shared = [[VEUploadCoordinator alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      VEUploadEndpoints *endpoints = [VEUploadEndpoints googleEndpoints];
#ifdef VE_UPLOAD_TEST_HOOK
      /* Only in a build that was made for trying against standin.py. */
      NSInteger port = [[NSUserDefaults standardUserDefaults]
                         integerForKey: @"VEUploadStandInPort"];
      if (port > 0)
        endpoints = [VEUploadEndpoints endpointsForStandInOnPort: (int)port];
#endif
      _notes = [[NSMutableArray alloc] init];
      [self useEndpoints: endpoints store: [VEUploadStore userStore]];
    }
  return self;
}

- (void)useEndpoints:(VEUploadEndpoints *)endpoints
               store:(VEUploadStore *)store
{
  if ([self isBusy])
    [NSException raise: NSInternalInconsistencyException
                format: @"an upload is running"];
  [_endpoints release];
  _endpoints = [endpoints retain];
  [_store release];
  _store = [store retain];
  [_account release];
  _account = [[VEUploadAccount alloc] initWithEndpoints: endpoints
                                                  store: store];
}

- (NSWindow *)progressWindow
{
  return [_progress window];
}

- (VEUploadProgressPanel *)progress
{
  if (_progress == nil)
    _progress = [[VEUploadProgressPanel alloc] initWithTarget: self];
  return _progress;
}

- (BOOL)isBusy
{
  return _export != nil || [_uploader isRunning];
}

- (void)present:(NSError *)error
{
  [VEErrorPanel presentMessage: [error localizedDescription]
                   explanation: [error localizedRecoverySuggestion]
                        detail: [[error userInfo]
                                  objectForKey: VEUploadErrorReasonKey]];
}

#pragma mark - Opening the dialog

- (NSError *)reasonAgainstUploading
{
  if ([VEUploadClient currentClientInStore: _store] == nil)
    return VEUploadMakeError(VEUploadErrorNoClientID, nil);
  return nil;
}

- (void)offerSetup
{
  NSError *reason = [self reasonAgainstUploading];
  if (_offersSetup || reason == nil)
    {
      return;
    }
  _offersSetup = YES;
  NSAlert *alert = [[[NSAlert alloc] init] autorelease];
  [alert setMessageText: [reason localizedDescription]];
  [alert setInformativeText: [reason localizedRecoverySuggestion]];
  [alert addButtonWithTitle: UL(@"Set Up YouTube...")];
  [alert addButtonWithTitle: _(@"Cancel")];
  if ([alert runModal] == NSAlertFirstButtonReturn)
    {
      [[VEPreferencesPanel sharedPanel] showPane: @"youtube"];
    }
  _offersSetup = NO;
}

- (void)showForProject:(VEProject *)project
                  name:(NSString *)name
              playhead:(double)playhead
                  file:(NSString *)file
{
  if ([self reasonAgainstUploading] != nil)
    {
      /* Once the menu or the export that asked for it is done. */
      [self performSelector: @selector(offerSetup) withObject: nil
                 afterDelay: 0.0];
      return;
    }
  /* One at a time: the one that runs, or the one that waits to go on. */
  if ([self isBusy])
    {
      [[_progress window] makeKeyAndOrderFront: nil];
      return;
    }
  if ([VEUploadJob pendingJobInStore: _store] != nil)
    {
      [self offerUnfinishedUpload];
      return;
    }
  [[VEUploadPanel sharedPanel] showForProject: project
                                         name: name
                                     playhead: playhead
                                         file: file];
}

#pragma mark - Signing in

- (void)signInWithScopes:(NSArray *)scopes
              completion:(void (^)(NSError *))completion
{
  _browserMissing = NO;
  VEUploadEndpoints *endpoints = _endpoints;
  [_account signInWithScopes: scopes opener: ^(NSURL *url) {
#ifdef VE_UPLOAD_TEST_HOOK
    if ([endpoints isStandIn])
      {
        /* The stand-in plays the browser as well; it only has to be
         * asked, which must not hold up the windows. */
        [NSThread detachNewThreadSelector: @selector(askStandIn:)
                                 toTarget: self
                               withObject: [url absoluteString]];
        return;
      }
#endif
    (void)endpoints;
    if (![[NSWorkspace sharedWorkspace] openURL: url])
      {
        _browserMissing = YES;
        [_account cancelSignIn];
      }
  } completion: ^(NSError *error) {
    if (error != nil && _browserMissing)
      error = [NSError errorWithDomain: VEUploadErrorDomain
                                  code: VEUploadErrorSignInFailed
                              userInfo: @{ NSLocalizedDescriptionKey:
        UL(@"No web browser could be opened."),
        NSLocalizedRecoverySuggestionErrorKey:
        UL(@"Signing in happens on Google's page in a web browser. "
           @"Install one, or choose one as the application for web "
           @"pages, then click Sign In again.") }];
    completion(error);
  }];
}

#ifdef VE_UPLOAD_TEST_HOOK
- (void)askStandIn:(NSString *)address
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: _endpoints] autorelease];
  [http send: [VEUploadRequest requestWithMethod: @"GET" URL: address]
       error: NULL];
  [pool release];
}
#endif

#pragma mark - An order from the dialog

- (void)carryOut:(VEUploadOrder *)order
{
  if ([self isBusy])
    [NSException raise: NSInternalInconsistencyException
                format: @"an upload is already running"];
  [_order release];
  _order = [order retain];
  [_notes removeAllObjects];
  [self stopAskingState];

  VEUploadProgressPanel *progress = [self progress];
  [progress setLook: VEUploadProgressLookRunning];
  [progress setFraction: -1.0];
  [[progress detail] setStringValue: @""];
  [[progress note] setStringValue: @""];
  [[progress remaining] setStringValue: @""];
  [[progress window] center];
  [[progress window] makeKeyAndOrderFront: nil];

  if (order.file != nil)
    [self uploadFile: order.file madeForIt: NO];
  else
    [self exportFilm];
}

- (void)exportFilm
{
  NSError *problem = nil;
  NSString *path = [_store pathOfFileNamed: @"film.mp4"];
  VEExportSettings *settings =
    [VEExportSettings settingsForPurpose: VEExportPurposeWeb
                                 project: _order.project];
  if ([VEFilmExport isAnyRunning])
    problem = [NSError errorWithDomain: VEUploadErrorDomain
                                  code: VEUploadErrorCancelled
                              userInfo: @{ NSLocalizedDescriptionKey:
      UL(@"Another export is still running."),
      NSLocalizedRecoverySuggestionErrorKey:
      UL(@"Wait until it is done, then upload again.") }];
  else if ([_store prepare: &problem])
    problem = [settings problemWithPath: path project: _order.project];
  if (problem != nil)
    {
      [[_progress window] orderOut: nil];
      [self present: problem];
      return;
    }

  [[_progress headline] setStringValue:
    UL(@"Exporting the film for YouTube...")];
  [[_progress detail] setStringValue:
    UL(@"The film is written to a file first, in the quality that "
       @"YouTube recommends for the web. The file is removed after the "
       @"upload.")];
  VEFilmExport *export =
    [[VEFilmExport alloc] initWithProject: _order.project
                                 settings: settings
                                     path: path];
  export.replacesFile = YES;
  export.pictureTime = _order.playhead;
  __block VEUploadCoordinator *coordinator = self;
  export.changeHandler = ^{
    [coordinator exportChanged];
  };
  export.completionHandler = ^(NSError *warning, NSError *error) {
    (void)warning;
    [coordinator exportEnded: error path: path];
  };
  _export = export;
  [export start];
}

- (void)exportChanged
{
  if (_export.phase == VEFilmExportPhaseRendering)
    {
      [_progress setFraction: _export.progress];
      [[_progress headline] setStringValue: [NSString stringWithFormat:
        UL(@"Exporting the film for YouTube... %.0f%%"),
        floor(_export.progress * 100.0)]];
    }
  else
    [_progress setFraction: -1.0];
}

- (void)exportEnded:(NSError *)error path:(NSString *)path
{
  [_export autorelease];
  _export = nil;
  if (error != nil)
    {
      [[_progress window] orderOut: nil];
      [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
      if ([[error domain] isEqualToString: VEMediaEngineErrorDomain]
          && [error code] == VEMediaEngineErrorCancelled)
        return;
      [VEErrorPanel presentMessage: UL(@"The film could not be exported "
                                       @"for the upload.")
                       explanation: [error localizedDescription]
                            detail: [error localizedRecoverySuggestion]];
      return;
    }
  [self uploadFile: path madeForIt: YES];
}

/* The picture at the playhead as a JPEG in the private folder; nil with a
 * note when it cannot be made. */
+ (NSImage *)thumbnailOfProject:(VEProject *)project atTime:(double)time
{
  VEMLTEngine *engine = [[VEMLTEngine new] autorelease];
  engine.useProxies = NO;
  [engine setPreviewSize: NSMakeSize(1280.0, 720.0)];
  if (![engine synchronizeWithProject: project error: NULL])
    return nil;
  return [engine renderFrameAtTime: time];
}

- (NSString *)writeThumbnail
{
  NSImage *image = [VEUploadCoordinator thumbnailOfProject: _order.project
                                                    atTime: _order.playhead];
  NSData *tiff = [image TIFFRepresentation];
  NSBitmapImageRep *bitmap = tiff == nil ? nil
    : [NSBitmapImageRep imageRepWithData: tiff];
  NSData *jpeg = nil;
  for (NSNumber *quality in @[ @0.9, @0.75, @0.5 ])
    {
      jpeg = [bitmap representationUsingType: NSJPEGFileType
                                  properties: @{ NSImageCompressionFactor:
                                                   quality }];
      if (jpeg != nil && [jpeg length] <= kLargestThumbnail)
        break;
      jpeg = nil;
    }
  NSString *path = [_store pathOfFileNamed: @"thumbnail.jpg"];
  if (jpeg == nil || ![_store prepare: NULL]
      || ![jpeg writeToFile: path atomically: YES])
    {
      [_notes addObject: UL(@"The thumbnail could not be made from the "
                            @"picture at the playhead; YouTube chooses "
                            @"one itself.")];
      return nil;
    }
  return path;
}

- (NSString *)writeCaptions
{
  NSString *text =
    [VESubtitleFile srtStringFromSubtitles: _order.project.subtitles];
  NSString *path = [_store pathOfFileNamed: @"captions.srt"];
  if ([text length] == 0 || ![_store prepare: NULL]
      || ![text writeToFile: path
                 atomically: YES
                   encoding: NSUTF8StringEncoding
                      error: NULL])
    {
      [_notes addObject: UL(@"The subtitles could not be written for the "
                            @"upload; the video has no captions.")];
      return nil;
    }
  return path;
}

- (void)uploadFile:(NSString *)file madeForIt:(BOOL)madeForIt
{
  VEUploadJob *job = [VEUploadJob jobWithFile: file
                                     metadata: _order.metadata];
  NSError *error = job == nil
    ? VEUploadMakeError(VEUploadErrorFileMissing, nil) : nil;
  if (job != nil)
    {
      job.removesFileWhenDone = madeForIt;
      if (_order.wantsThumbnail)
        job.thumbnailPath = [self writeThumbnail];
      if (_order.wantsCaptions)
        {
          job.captionsPath = [self writeCaptions];
          job.captionsLanguage = _order.captionsLanguage;
        }
      /* Written down before the first byte leaves. */
      [job saveInStore: _store error: &error];
    }
  if (error != nil)
    {
      [[_progress window] orderOut: nil];
      [self present: error];
      return;
    }
  [self startUploader: job];
}

#pragma mark - The upload

- (void)startUploader:(VEUploadJob *)job
{
  [_uploader release];
  _uploader = [[VEUploader alloc] initWithJob: job
                                      account: _account
                                        store: _store];
  __block VEUploadCoordinator *coordinator = self;
  NSString *title = [[job.metadata.title copy] autorelease];
  VEUploadVisibility asked = job.metadata.visibility;
  _uploader.changeHandler = ^{
    [coordinator uploaderChanged];
  };
  _uploader.completionHandler = ^(VEUploadResult *result, NSError *error) {
    [coordinator uploadEnded: result error: error title: title asked: asked];
  };
  VEUploadProgressPanel *progress = [self progress];
  [progress setLook: VEUploadProgressLookRunning];
  [progress setFraction: -1.0];
  [[progress headline] setStringValue: UL(@"Connecting to YouTube...")];
  [[progress detail] setStringValue: [NSString stringWithFormat:
    UL(@"\"%@\" goes to the channel %@."), title,
    [_account channelTitle] ?: @""]];
  [[progress note] setStringValue: @""];
  [[progress window] makeKeyAndOrderFront: nil];
  [_uploader start];
}

- (void)uploaderChanged
{
  if (![_uploader isRunning])
    return;
  VEUploadProgressPanel *progress = _progress;
  unsigned long long sent = _uploader.bytesSent;
  unsigned long long total = _uploader.bytesTotal;
  double fraction = total > 0 ? (double)sent / (double)total : 0.0;
  switch (_uploader.phase)
    {
      case VEUploaderPhaseStarting:
        [progress setFraction: -1.0];
        [[progress headline] setStringValue: UL(@"Connecting to YouTube...")];
        [[progress remaining] setStringValue: @""];
        break;
      case VEUploaderPhaseSending:
        [progress setFraction: fraction];
        [[progress headline] setStringValue: [NSString stringWithFormat:
          UL(@"Uploading... %.0f%% (%@ of %@)"), floor(fraction * 100.0),
          [VEUploadProgressPanel textForBytes: sent],
          [VEUploadProgressPanel textForBytes: total]]];
        [[progress remaining] setStringValue: [VEUploadProgressPanel
          textForRemainingTime: _uploader.secondsRemaining]];
        [[progress note] setStringValue: @""];
        break;
      case VEUploaderPhaseWaiting:
        [[progress headline] setStringValue:
          UL(@"Waiting for the connection...")];
        [[progress remaining] setStringValue: @""];
        [[progress note] setStringValue: [NSString stringWithFormat:
          UL(@"%@ The upload goes on by itself as soon as it can; what "
             @"has arrived is not sent again."),
          [_uploader.waitingFor localizedDescription] ?: @""]];
        break;
      case VEUploaderPhaseThumbnail:
        [progress setFraction: -1.0];
        [[progress headline] setStringValue: UL(@"Setting the thumbnail...")];
        [[progress remaining] setStringValue: @""];
        break;
      case VEUploaderPhaseCaptions:
        [progress setFraction: -1.0];
        [[progress headline] setStringValue: UL(@"Adding the captions...")];
        [[progress remaining] setStringValue: @""];
        break;
      default:
        break;
    }
}

- (NSString *)sentenceForVisibility:(NSString *)status
                              asked:(VEUploadVisibility)asked
{
  static NSString * const names[] = { @"private", @"unlisted", @"public" };
  if (status != nil && ![status isEqualToString: names[asked]]
      && [status isEqualToString: @"private"])
    return UL(@"YouTube has set it to private, although you chose "
              @"otherwise: only you can see it. The visibility can be "
              @"changed in YouTube Studio.");
  if ([status isEqualToString: @"public"]
      || (status == nil && asked == VEUploadVisibilityPublic))
    return UL(@"It is public: everybody can find and watch it.");
  if ([status isEqualToString: @"unlisted"]
      || (status == nil && asked == VEUploadVisibilityUnlisted))
    return UL(@"It is unlisted: whoever has the link can watch it.");
  return UL(@"It is private: only you can see it, signed in to YouTube.");
}

- (void)uploadEnded:(VEUploadResult *)result
              error:(NSError *)error
              title:(NSString *)title
              asked:(VEUploadVisibility)asked
{
  VEUploadProgressPanel *progress = [self progress];
  if (result != nil)
    {
      [_link release];
      _link = [result.link copy];
      [_videoID release];
      _videoID = [result.videoID copy];
      NSMutableArray *lines = [NSMutableArray arrayWithArray: _notes];
      for (NSError *warning in result.warnings)
        [lines addObject: [NSString stringWithFormat: @"%@ %@",
          [warning localizedDescription],
          [warning localizedRecoverySuggestion] ?: @""]];
      [_resultText release];
      _resultText = [[lines componentsJoinedByString: @"\n"] copy];

      [progress setLook: VEUploadProgressLookDone];
      [[progress headline] setStringValue: [NSString stringWithFormat:
        UL(@"\"%@\" is on YouTube."), title]];
      [[progress detail] setStringValue:
        [self sentenceForVisibility: result.privacyStatus asked: asked]];
      [[progress linkField] setStringValue: _link];
      [self showState: UL(@"YouTube is processing the video. Until it is "
                          @"done, the link shows it in low quality or not "
                          @"yet at all.")];
      [[progress window] makeKeyAndOrderFront: nil];
      [self startAskingState];
      return;
    }
  if ([error code] == VEUploadErrorCancelled
      && [[error domain] isEqualToString: VEUploadErrorDomain])
    {
      [[progress window] orderOut: nil];
      return;
    }

  /* What cannot go on with the same file and the same details is over. */
  VEUploadJob *job = [VEUploadJob pendingJobInStore: _store];
  NSInteger code = [error code];
  if (code == VEUploadErrorMetadataRefused || code == VEUploadErrorFileMissing
      || code == VEUploadErrorFileChanged || code == VEUploadErrorFileTooLarge)
    {
      [job discardFromStore: _store];
      job = nil;
    }
  if (job == nil)
    [[progress window] orderOut: nil];
  else
    [self showStopped: job because: error];
  [self present: error];
}

- (void)showStopped:(VEUploadJob *)job because:(NSError *)error
{
  VEUploadProgressPanel *progress = [self progress];
  [progress setLook: VEUploadProgressLookStopped];
  [[progress headline] setStringValue: [NSString stringWithFormat:
    UL(@"The upload of \"%@\" is not finished."), job.metadata.title]];
  [[progress detail] setStringValue: error != nil
    ? [error localizedDescription]
    : UL(@"It was interrupted when VideoEdit was quit.")];
  /* Continue publishes without another question, so it says what. */
  NSString *becomes = nil;
  switch (job.metadata.visibility)
    {
      case VEUploadVisibilityPublic:
        becomes = UL(@"Continued, it will be public: everybody can find "
                     @"and watch it.");
        break;
      case VEUploadVisibilityUnlisted:
        becomes = UL(@"Continued, it will be unlisted: whoever has the "
                     @"link can watch it.");
        break;
      default:
        becomes = UL(@"Continued, it will be private: only you can see it.");
        break;
    }
  [[progress note] setStringValue: [NSString stringWithFormat: @"%@\n%@",
    becomes,
    UL(@"Continue Upload sends the rest; what has arrived at YouTube is "
       @"not sent again. Discard Upload gives it up: nothing of it "
       @"appears on YouTube.")]];
  [[progress window] center];
  [[progress window] makeKeyAndOrderFront: nil];
}

- (void)offerUnfinishedUpload
{
  if ([self isBusy])
    return;
  VEUploadJob *job = [VEUploadJob pendingJobInStore: _store];
  if (job == nil)
    {
      /* An export for an upload that never began. */
      for (NSString *name in @[ @"film.mp4", @"thumbnail.jpg",
                                @"captions.srt" ])
        [_store removeFileNamed: name];
      return;
    }
  [self showStopped: job because: nil];
}

#pragma mark - Buttons of the progress window

- (void)continueUpload:(id)sender
{
  (void)sender;
  if ([self isBusy])
    return;
  VEUploadJob *job = [VEUploadJob pendingJobInStore: _store];
  if (job == nil)
    {
      [[_progress window] orderOut: nil];
      return;
    }
  NSError *reason = [self reasonAgainstUploading];
  if (reason != nil)
    {
      [self present: reason];
      return;
    }
  if (![_account isSignedIn])
    {
      [[_progress headline] setStringValue:
        UL(@"Waiting for the sign-in in the browser...")];
      [[_progress continueButton] setEnabled: NO];
      NSArray *scopes = job.captionsPath != nil
        ? @[ VEUploadScopeCaptions ] : @[];
      [self signInWithScopes: scopes completion: ^(NSError *error) {
        [[_progress continueButton] setEnabled: YES];
        if (error == nil)
          {
            [self continueUpload: nil];
            return;
          }
        [self showStopped: job because: error];
        if ([error code] != VEUploadErrorCancelled)
          [self present: error];
      }];
      return;
    }
  [_order release];
  _order = nil;
  [_notes removeAllObjects];
  [self startUploader: job];
}

- (void)discardUpload:(id)sender
{
  (void)sender;
  if ([self isBusy])
    return;
  [_account cancelSignIn];
  [[VEUploadJob pendingJobInStore: _store] discardFromStore: _store];
  [[_progress window] orderOut: nil];
}

- (void)cancelOrClose:(id)sender
{
  (void)sender;
  if (_export != nil)
    {
      if (_export.phase == VEFilmExportPhaseFinishing)
        return;
      [[_progress cancelButton] setEnabled: NO];
      [[_progress headline] setStringValue: UL(@"Stopping...")];
      [_export cancel];
      return;
    }
  if ([_uploader isRunning])
    {
      if (_uploader.bytesSent > 0)
        {
          NSAlert *alert = [[[NSAlert alloc] init] autorelease];
          alert.messageText = UL(@"Stop the upload?");
          alert.informativeText =
            UL(@"What has been sent so far is thrown away, and nothing of "
               @"it appears on YouTube.");
          [alert addButtonWithTitle: UL(@"Continue Uploading")];
          [alert addButtonWithTitle: UL(@"Stop Upload")];
          if ([alert runModal] == NSAlertFirstButtonReturn)
            return;
          /* It may have come to its end while the question was up. */
          if (![_uploader isRunning])
            return;
        }
      [[_progress cancelButton] setEnabled: NO];
      [[_progress headline] setStringValue: UL(@"Stopping...")];
      [_uploader cancel];
      return;
    }
  [_account cancelSignIn];
  [self stopAskingState];
  [[_progress window] orderOut: nil];
}

- (void)openInBrowser:(id)sender
{
  (void)sender;
  if (_link == nil)
    return;
  if (![[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: _link]])
    [VEErrorPanel presentMessage: UL(@"No web browser could be opened.")
                     explanation: UL(@"Copy the link and paste it into the "
                                     @"address line of a browser.")
                          detail: nil];
}

- (void)copyLink:(id)sender
{
  (void)sender;
  if (_link == nil)
    return;
  NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
  [pasteboard declareTypes: @[ NSStringPboardType ] owner: nil];
  [pasteboard setString: _link forType: NSStringPboardType];
}

#pragma mark - What YouTube makes of it

- (void)showState:(NSString *)sentence
{
  NSString *text = [_resultText length] > 0
    ? [NSString stringWithFormat: @"%@\n%@", sentence, _resultText]
    : sentence;
  [[_progress note] setStringValue: text];
}

- (void)startAskingState
{
  [self stopAskingState];
  _stateQuestions = 0;
  _stateTimer = [[NSTimer scheduledTimerWithTimeInterval: kStateInterval
                                                  target: self
                                                selector: @selector(askState:)
                                                userInfo: nil
                                                 repeats: YES] retain];
}

- (void)stopAskingState
{
  [_stateTimer invalidate];
  [_stateTimer release];
  _stateTimer = nil;
}

- (void)askState:(NSTimer *)timer
{
  (void)timer;
  if (_askingState || _videoID == nil)
    return;
  if (++_stateQuestions > kStateQuestions || ![[_progress window] isVisible])
    {
      [self stopAskingState];
      return;
    }
  _askingState = YES;
  [NSThread detachNewThreadSelector: @selector(stateThread:)
                           toTarget: self
                         withObject: [[_videoID copy] autorelease]];
}

- (void)stateThread:(NSString *)videoID
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  VEUploadHTTP *http =
    [[[VEUploadHTTP alloc] initWithEndpoints: _endpoints] autorelease];
  NSDictionary *state = [VEUploader stateOfVideo: videoID
                                         account: _account
                                            http: http
                                           error: NULL];
  VEUploadOnMain(^{
    _askingState = NO;
    if (state == nil || ![videoID isEqualToString: _videoID]
        || _stateTimer == nil)
      return;
    BOOL final = NO;
    [self showState: [VEUploader sentenceForState: state final: &final]];
    if (final)
      [self stopAskingState];
  });
  [pool release];
}

@end

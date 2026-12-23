/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEBuildOptions.h"
#import "VERelinkDialog.h"

@class VEProject;
@class VECommandStack;
@class VEMediaAsset;
@class VEMediaEngine;
@class MainWindowController;
@class InspectorController;
@class MediaLibraryController;
@class TimelineController;
@class ViewerController;
@class VERecoveryStore;
@class VERecoveryRecord;
@class VEVoicePreparation;
@class VEProxyPreparation;
#if VE_SPEECH
@class VEFilmSpeech;
#endif

@interface VideoDocument : NSDocument <VERelinkDialogDelegate>
{
  VEProject *_project;
  VECommandStack *_commandStack;
  VEMediaEngine *_engine;
  MainWindowController *_mainWindowController;
  InspectorController *_inspectorController;
  MediaLibraryController *_mediaLibraryController;
  TimelineController *_timelineController;
  ViewerController *_viewerController;
  VERecoveryStore *_recoveryStore;
  NSString *_recoveryIdentifier;
  VEVoicePreparation *_voicePreparation;
  VEProxyPreparation *_proxyPreparation;
#if VE_SPEECH
  VEFilmSpeech *_speech;
#endif
  BOOL _isDirty;
  BOOL _needsRelinkPrompt;
  BOOL _savePanelIsUp;
  BOOL _recoveryWriteFailed;
  NSString *_identifier;
  NSUInteger _revision;
  NSString *_proposedName;
}

/* What the AI interface calls this film as long as its window is open; no
 * other one gets the same, also not after a restart. */
@property (nonatomic, readonly, copy) NSString *identifier;
/* Rises with every change of the film, undo and redo included. */
@property (nonatomic, readonly) NSUInteger revision;
/* What it is called until it has a file; nil for Untitled. */
@property (nonatomic, copy) NSString *proposedName;

@property (nonatomic, strong, readonly) VEProject *project;
@property (nonatomic, strong, readonly) VECommandStack *commandStack;
@property (nonatomic, strong) VEMediaEngine *engine;
@property (nonatomic, strong, readonly) MainWindowController *mainWindowController;
@property (nonatomic, strong) InspectorController *inspectorController;
@property (nonatomic, strong) MediaLibraryController *mediaLibraryController;
/* What the project's Proxies setting does. */
@property (nonatomic, readonly) VEProxyPreparation *proxyPreparation;
@property (nonatomic, strong) TimelineController *timelineController;
@property (nonatomic, strong) ViewerController *viewerController;

#if VE_SPEECH
/* What is said in the film. */
@property (nonatomic, readonly) VEFilmSpeech *speech;
#endif

/* Where unsaved changes are kept until they are saved or discarded;
 * defaults to the user's store. */
@property (nonatomic, strong) VERecoveryStore *recoveryStore;

- (void)setDirty:(BOOL)dirty;

/* Takes over a project made elsewhere, such as from a template chosen
 * when the film was started. */
- (void)replaceProject:(VEProject *)newProject;

/* Asks where the media is that was not found, if there is any. */
- (void)showRelinkDialog;
/* The assets whose file is gone, and one for every missing LUT. */
- (NSArray<VEMediaAsset *> *)missingFiles;
/* Makes the film and the library again with files that were found. */
- (void)showRelinkedMedia;

/* Subtitles of the finished film, read from and written back to the SRT
 * files everything else uses. Taking a set in goes on the command stack
 * like every other change. */
- (BOOL)importSubtitlesFromURL:(NSURL *)url error:(NSError **)error;
- (BOOL)exportSubtitlesToURL:(NSURL *)url error:(NSError **)error;

/* Continues the unsaved work of a document that was open when the
 * application ended unexpectedly; call before -makeWindowControllers. */
- (void)restoreFromRecoveryRecord:(VERecoveryRecord *)record;

@end

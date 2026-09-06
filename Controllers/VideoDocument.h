/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VERelinkDialog.h"

@class VEProject;
@class VECommandStack;
@class VEMediaEngine;
@class MainWindowController;
@class InspectorController;
@class MediaLibraryController;
@class TimelineController;
@class ViewerController;

extern NSString * const VEAutosaveDidWriteRecoveryNotification;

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
  NSTimer *_autosaveTimer;
  BOOL _isDirty;
}

@property (nonatomic, strong, readonly) VEProject *project;
@property (nonatomic, strong, readonly) VECommandStack *commandStack;
@property (nonatomic, strong) VEMediaEngine *engine;
@property (nonatomic, strong, readonly) MainWindowController *mainWindowController;
@property (nonatomic, strong) InspectorController *inspectorController;
@property (nonatomic, strong) MediaLibraryController *mediaLibraryController;
@property (nonatomic, strong) TimelineController *timelineController;
@property (nonatomic, strong) ViewerController *viewerController;

- (void)setDirty:(BOOL)dirty;
- (NSURL *)recoveryFileURL;
- (void)writeRecoveryFile;
+ (NSArray<NSURL *> *)allRecoveryFiles;

@end

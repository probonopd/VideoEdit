/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEProject;
@class VEExportTask;
@protocol VEMediaEngine;

typedef NS_ENUM(NSInteger, VEExportPreset)
{
  VEExportPresetWeb = 0,
  VEExportPresetHD,
  VEExportPresetFullHD,
  VEExportPreset4K,
  VEExportPresetCustom
};

@interface ExportPanel : NSObject <NSWindowDelegate>

@property (nonatomic, assign) VEProject *project;
@property (nonatomic, assign) id<VEMediaEngine> engine;

+ (instancetype)sharedPanel;

- (void)showExportPanel;

- (void)showProgressPanel;

- (void)cancelExport;

@end

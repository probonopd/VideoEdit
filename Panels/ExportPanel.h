/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEProject;
@class VEExportTask;
@protocol VEMediaEngine;
@class VEProjectSettings;

typedef NS_ENUM(NSInteger, VEExportPreset)
{
  VEExportPresetWeb = 0,
  VEExportPresetHD,
  VEExportPresetFullHD,
  VEExportPreset4K,
  VEExportPresetiPhone,
  VEExportPresetiPhoneHD,
  VEExportPresetiPad,
  VEExportPresetiPadPro,
  VEExportPresetAndroidPhoneHD,
  VEExportPresetAndroidPhoneFHD,
  VEExportPresetAndroidTablet,
  VEExportPresetCustom
};

@interface ExportPanel : NSObject <NSWindowDelegate>

@property (nonatomic, assign) VEProject *project;
@property (nonatomic, assign) id<VEMediaEngine> engine;
@property (nonatomic, assign) VEProjectSettings *projectSettings;
/* The name the output file starts with in the Movies folder, usually the
 * document's; the extension follows the chosen format. */
@property (nonatomic, copy) NSString *suggestedName;

+ (instancetype)sharedPanel;

- (void)showExportPanel;

- (void)showProgressPanel;

- (void)cancelExport;

@end

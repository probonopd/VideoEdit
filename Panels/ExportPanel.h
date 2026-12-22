/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEProject;
@class VEExportTask;
@protocol VEMediaEngine;

@interface ExportPanel : NSObject <NSWindowDelegate>

/* Kept while the panel shows it: the document may be closed meanwhile. */
@property (nonatomic, retain) VEProject *project;
@property (nonatomic, assign) id<VEMediaEngine> engine;
/* The name the output file starts with in the Movies folder, usually the
 * document's; the extension follows the chosen format. */
@property (nonatomic, copy) NSString *suggestedName;

+ (instancetype)sharedPanel;

- (void)showExportPanel;

- (void)showProgressPanel;

- (void)cancelExport;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEExportSettings;
@class VEProject;

typedef NS_ENUM(NSInteger, VEFilmExportPhase)
{
  VEFilmExportPhaseNotStarted = 0,
  /* The film waits for its enhanced voices. */
  VEFilmExportPhaseVoices,
  VEFilmExportPhaseRendering,
  /* The renderer is done; the film is looked at, gets its chapters and its
   * name. Cannot be cancelled any more. */
  VEFilmExportPhaseFinishing,
  VEFilmExportPhaseOver
};

/* One export of a film, from the start until the file has its name, without
 * any window. Main thread only. It keeps itself until it is over. The film
 * is rendered as it is when rendering begins; later changes do not count. */
@interface VEFilmExport : NSObject

/* Whether any export is running, whoever started it. */
+ (BOOL)isAnyRunning;

- (instancetype)initWithProject:(VEProject *)project
                       settings:(VEExportSettings *)settings
                           path:(NSString *)path;

/* NO unless told otherwise: a file that has the name by the end is left
 * alone and the export fails. */
@property (nonatomic, assign) BOOL replacesFile;
/* The place in the film of a still image. */
@property (nonatomic, assign) double pictureTime;

/* After each change of phase or progress. */
@property (nonatomic, copy) void (^changeHandler)(void);
/* Exactly once. The error of a cancelled export is that of the renderer,
 * VEMediaEngineErrorCancelled. With a warning the film is there, but
 * something is missing in it. Nothing is left of a failed export. */
@property (nonatomic, copy) void (^completionHandler)(NSError *warning,
                                                      NSError *error);

@property (nonatomic, readonly) VEFilmExportPhase phase;
/* Of the phase, from 0 to 1. */
@property (nonatomic, readonly) double progress;
/* From -start until it is over. */
@property (nonatomic, readonly) BOOL isRunning;
@property (nonatomic, readonly) NSString *path;

- (void)start;
- (void)cancel;

@end

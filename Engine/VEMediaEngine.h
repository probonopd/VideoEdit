/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

@class VEProject;

/* Property of a graph made for an export: the directory with the files
 * that were written for it (pictures of titles, wipe maps, subtitles). The
 * export removes it when it is over. */
extern NSString * const VEGraphFilesProperty;

/* What the names of such directories begin with. */
extern NSString * const VEGraphFilesPrefix;

extern NSString * const VEMediaEngineErrorDomain;

typedef NS_ENUM(NSInteger, VEMediaEngineError)
{
  /* An MLT service (producer/filter/transition) could not be created;
   * we fail hard instead of rendering something visually wrong. */
  VEMediaEngineErrorServiceUnavailable = 2,
  /* A frame could not be pulled or converted for preview. */
  VEMediaEngineErrorRenderFailed = 3,
  /* The export was cancelled by the user. */
  VEMediaEngineErrorCancelled = 4,
  /* A media file could not be probed at all. */
  VEMediaEngineErrorProbeFailed = 5,
  /* Export settings were incomplete or contradictory. */
  VEMediaEngineErrorBadSettings = 6,
  /* Files of the film are gone or cannot be read; the message names them. */
  VEMediaEngineErrorMissingMedia = 7,
  /* Enhance Voice is on for a clip and its sound has not been made yet. */
  VEMediaEngineErrorVoiceNotReady = 8
};

/* The engine facade used by controllers and workers (SPEC 36). No MLT
 * types leak through this protocol so the rest of the app stays MLT-free.
 *
 * Threading contract: an engine instance is owned by one thread - all its
 * methods must be called from that thread only (SPEC 37). Probing and
 * exporting are safe from any thread because they build their own isolated
 * resources per call/process respectively. */
@protocol VEMediaEngine <NSObject>

/* Rebuilds the internal render graph to mirror the project's current edit
 * state. Returns NO with a domain error when a required media service or
 * asset is unavailable; the previous graph stays torn down in that case so
 * callers never see stale visuals. */
- (BOOL)synchronizeWithProject:(VEProject *)project
                         error:(NSError **)error;

/* Frame-pull preview: renders the composited timeline frame at the given
 * project time in seconds into an NSImage at the configured preview size.
 * Returns nil on failure. */
- (NSImage *)renderFrameAtTime:(double)seconds;

/* Timeline duration of the synchronized project in seconds. */
- (double)duration;

/* Pictures per second of what was synchronized last. */
- (double)frameRate;

/* Target size for preview frames; frames are scaled to fit while keeping
 * the profile aspect ratio inside this size. */
- (void)setPreviewSize:(NSSize)size;

/* Audio spectrum: returns an array of 16 normalized magnitude values
 * (0.0 to 1.0) for frequency bands from low to high. Returns nil if
 * audio is not available. Used for real-time spectrum visualization. */
- (NSArray<NSNumber *> *)audioFrequencyBandsAtTime:(double)seconds;

/* MLT XML serialization of the current graph (used by the export runner
 * and for diagnostics). Nil when no project has been synchronized. */
- (NSString *)mltXMLString;

/* Picture-in-picture: renders a small preview of the full video using a
 * separate producer. Returns nil if PiP is not available. */
- (NSImage *)renderPiPFrameAtTime:(double)seconds;

/* Plays the timeline's own sound through a real device, starting at this
 * position; the picture is still driven separately by
 * renderFrameAtTime:, so the two are only as close as starting them at
 * the same moment makes them. Calling it again while already playing
 * repositions instead of starting a second stream. Returns NO, without
 * raising, when no audio device could be opened (e.g. a headless
 * environment) - the picture keeps playing either way. */
- (BOOL)startAudioPlaybackAtTime:(double)seconds;

/* How loud that is, from 0 to 1, also while it plays. It changes neither
 * the project nor what is exported. */
- (void)setPlaybackVolume:(double)volume;

/* Silences whatever -startAudioPlaybackAtTime: started; a harmless no-op
 * when nothing is playing. */
- (void)stopAudioPlayback;

@end

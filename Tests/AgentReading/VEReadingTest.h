/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "VEAgentReader.h"
#import "VEAgentSupport.h"
#import "VEClip.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#import "VEProjectSettings.h"
#import "VETimeline.h"
#import "VETrack.h"
#import "VideoDocument.h"

/* A document with a window that leaves nothing in the user's folders. */
VideoDocument *VEReadingDocument(void);
/* Closes it and removes what the test has made. */
void VEReadingEnd(VideoDocument *document);

/* A file in the library; the length is in seconds. */
VEMediaAsset *VEReadingAsset(VideoDocument *document, NSString *path,
                             VEMediaType type, double length, int width,
                             int height);
/* A clip of it at a place of a track; the storyline packs itself. */
VEClip *VEReadingClip(VideoDocument *document, VEMediaAsset *asset,
                      VETrackKind kind, double start, double in, double out);
VEClip *VEReadingTitle(VideoDocument *document, NSString *text, double start,
                       double length);

/* The answer of a method, which must be possible as JSON; a job is waited
 * for and its result is the answer. Nil with the message in the error. */
id VEReading(VideoDocument *document, NSString *method, NSDictionary *params,
             NSError **error);
/* The code and message of the error, for a call that must fail. */
NSError *VEReadingError(VideoDocument *document, NSString *method,
                        NSDictionary *params);
/* The longest time that the main thread was busy in the last job. */
double VEReadingLongestPause(void);

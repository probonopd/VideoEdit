/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEProjectSettings.h"

@class VEProjectSettings;

/* Posted when something that changes how the editor looks was set. */
extern NSString * const VEPreferencesDidChangeNotification;

/* What the editor does before a project says otherwise: the format a new
 * film gets, whether proxies are made, and how soon unsaved work reaches
 * the recovery record. Kept in the user defaults; a value that makes no
 * sense is refused rather than stored. */
@interface VEPreferences : NSObject

+ (instancetype)sharedPreferences;

@property (nonatomic, assign) int defaultWidth;
@property (nonatomic, assign) int defaultHeight;
@property (nonatomic, assign) double defaultFPS;
@property (nonatomic, assign) VEProxyMode proxyMode;
/* Seconds between an edit and the recovery record being written. */
@property (nonatomic, assign) NSTimeInterval recoveryDelay;

/* For those who find the timeline hard to read (SPEC 41): the size of
 * the text on clips in points, and drawing clips with the strongest
 * contrast instead of their usual colours. */
@property (nonatomic, assign) double timelineTextSize;
@property (nonatomic, assign) BOOL highContrast;

/* Whether an AI agent on this computer may read and change the films that
 * are open, and whether it may see pictures of them as well. Both are off
 * until the user turns them on. */
@property (nonatomic, assign) BOOL agentControlAllowed;
@property (nonatomic, assign) BOOL agentPicturesAllowed;

/* Whether the speech of a recording is recognized as soon as it is in the
 * film; YES until the user turns it off. With which model, nil for the one
 * that suits the computer, and in which language, nil to find it out. */
@property (nonatomic, assign) BOOL recognizesRecordings;
@property (nonatomic, copy) NSString *speechModelID;
@property (nonatomic, copy) NSString *speechLanguage;

/* Project settings for a film that is just being started. */
- (VEProjectSettings *)settingsForNewProject;

- (void)resetToDefaults;

@end

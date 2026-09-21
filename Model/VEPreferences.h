/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEProjectSettings.h"

@class VEProjectSettings;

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

/* Project settings for a film that is just being started. */
- (VEProjectSettings *)settingsForNewProject;

- (void)resetToDefaults;

@end

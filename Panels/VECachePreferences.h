/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEDialogLayout;

/* The page of the Preferences window with the files VideoEdit keeps to be
 * faster: thumbnails, waveforms and proxies. They belong to the computer, not
 * to a project. */
@interface VECachePreferences : NSObject

+ (instancetype)sharedPreferences;

- (void)addRowsToLayout:(VEDialogLayout *)layout width:(CGFloat)width;
/* Asks for the sizes, which are added up in the background. */
- (void)load;

@end

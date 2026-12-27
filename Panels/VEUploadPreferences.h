/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEDialogLayout;
@class VEHelpTopic;

/* The part of the Preferences window that belongs to the upload: the
 * client ID, without which Google lets no application in. */
@interface VEUploadPreferences : NSObject

+ (instancetype)sharedPreferences;

/* Fills the pane "YouTube" of the Preferences window as it is built; the
 * width is that of the text. */
- (void)addRowsToLayout:(VEDialogLayout *)layout width:(CGFloat)width;
/* Shows what is kept. */
- (void)load;

@property (nonatomic, readonly) NSTextField *clientField;
@property (nonatomic, readonly) NSButton *fileButton;
@property (nonatomic, readonly) NSButton *helpButton;

/* Takes over what the field says; a sentence when it is no client ID. */
- (void)apply:(id)sender;
/* Reads the file that the Google Cloud console offers for download. */
- (BOOL)takeClientFromFile:(NSString *)path error:(NSError **)error;

/* The page of the guide that leads to a client ID. */
+ (VEHelpTopic *)helpTopic;

@end

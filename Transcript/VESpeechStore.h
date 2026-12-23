/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VESoundLevels;
@class VESpeech;

/* What was recognized in media files, kept so that nothing is ever recognized
 * twice. A file is known by its path, size and date: one that was written
 * anew is another one. Belongs to the files and not to a project; what the
 * user corrects is in the project. */
@interface VESpeechStore : NSObject

+ (instancetype)sharedStore;

/* What is known of the words of a file, or nil. That of this model and
 * language, nil for one that is found out; when it is not complete, any that
 * is, and otherwise the one that knows most. */
- (VESpeech *)speechOfFile:(NSString *)path model:(NSString *)modelID
                  language:(NSString *)language;
/* Only what this model has recognized in this language. */
- (VESpeech *)ownSpeechOfFile:(NSString *)path model:(NSString *)modelID
                     language:(NSString *)language;
- (BOOL)setSpeech:(VESpeech *)speech ofFile:(NSString *)path
            model:(NSString *)modelID language:(NSString *)language
            error:(NSError **)error;

/* For what grows with every sentence: it is used at once, but not written to
 * the disk before -setSpeech:. */
- (void)keepInMemory:(VESpeech *)speech ofFile:(NSString *)path
               model:(NSString *)modelID language:(NSString *)language;

/* A file that is recognized again, with the words so far apart from the ones
 * that are used. They take the place of all others of this file at the end. */
- (VESpeech *)newSpeechOfFile:(NSString *)path model:(NSString *)modelID
                     language:(NSString *)language;
- (BOOL)setNewSpeech:(VESpeech *)speech ofFile:(NSString *)path
               model:(NSString *)modelID language:(NSString *)language
               error:(NSError **)error;
- (BOOL)useNewSpeech:(VESpeech *)speech ofFile:(NSString *)path
               model:(NSString *)modelID language:(NSString *)language
               error:(NSError **)error;
- (void)forgetNewSpeechOfFile:(NSString *)path;

/* How loud the file is; nil until it was stored. */
- (VESoundLevels *)levelsOfFile:(NSString *)path;
- (void)setLevels:(VESoundLevels *)levels ofFile:(NSString *)path;

/* Whether the recognition of a file was asked for and is not finished, which
 * outlasts the end of the application. */
- (BOOL)isWanted:(NSString *)path;
- (void)setWanted:(BOOL)wanted file:(NSString *)path;
/* The same for one that is to be recognized again. */
- (BOOL)isWantedAgain:(NSString *)path;
- (void)setWantedAgain:(BOOL)wanted file:(NSString *)path;

@end

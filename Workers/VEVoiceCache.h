/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEClip;
@class VEProject;
@class VoiceEnhanceSettings;

/* The sound of one file as Enhance Voice makes it with some settings. Two
 * clips that show parts of the same file with the same settings make equal
 * requests, so a file is processed once however it is cut. */
@interface VEVoiceRequest : NSObject

@property (nonatomic, readonly) NSString *sourcePath;
@property (nonatomic, readonly) VoiceEnhanceSettings *settings;

/* Nil when the clip has no such sound: Enhance Voice is off, there is
 * nothing to hear or the file cannot be read. */
+ (instancetype)requestForClip:(VEClip *)clip inProject:(VEProject *)project;

/* The same whether or not it is switched on. */
+ (instancetype)requestForSoundOfClip:(VEClip *)clip
                            inProject:(VEProject *)project;

/* Without doubles, in the order of the film. */
+ (NSArray<VEVoiceRequest *> *)requestsOfProject:(VEProject *)project;

/* What the clip says, or the default. */
+ (VoiceEnhanceSettings *)settingsOfClip:(VEClip *)clip;

/* Switches a clip on or off. What it is set to is written down when it is
 * first switched on, so that a later version of the application with other
 * defaults leaves the film as it is. For clips not in a film yet and for
 * commands; everything else is a command. */
+ (void)setEnhancesVoice:(BOOL)on ofClip:(VEClip *)clip;

@end

typedef NS_ENUM(NSInteger, VEVoiceState)
{
  VEVoiceStateNone = 0,      // nobody asked for it yet
  VEVoiceStateWaiting,       // its turn has not come
  VEVoiceStateRunning,
  VEVoiceStateReady,
  VEVoiceStateFailed
};

/* On the main thread, for progress as well as for an end. */
extern NSString * const VEVoiceCacheDidChangeNotification;

/* The processed files, and the work that makes them, one file at a time in
 * the background. Everything is for the main thread but -pathOfRequest:. */
@interface VEVoiceCache : NSObject

+ (instancetype)sharedCache;

@property (nonatomic, readonly) NSString *cacheDirectory;

/* The file for the noise reduction; the one in the application's resources
 * unless a test says otherwise. */
@property (nonatomic, copy) NSString *modelPath;

/* The processed file, or nil until it is complete. */
- (NSString *)pathOfRequest:(VEVoiceRequest *)request;

- (VEVoiceState)stateOfRequest:(VEVoiceRequest *)request;
- (double)progressOfRequest:(VEVoiceRequest *)request;
/* Why it failed, in the user's language. */
- (NSError *)errorOfRequest:(VEVoiceRequest *)request;

/* Everything that the owner needs from now on. What is not there yet is
 * made, and what neither this nor another owner needs any more is given
 * up. What failed is tried again when an owner asks for it anew. The owner
 * is not kept; it has to say that it needs nothing before it goes. */
- (void)setRequests:(NSArray<VEVoiceRequest *> *)requests forOwner:(id)owner;

/* Files that no film has used for so long, and what an application that
 * was killed left unfinished. Done by itself at the first use. */
- (void)removeFilesUnusedForDays:(double)days;

@end

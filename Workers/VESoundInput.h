/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A microphone, or the sound that the computer itself plays: the sound
 * system FFmpeg reads it through ("pulse", "alsa", "oss", "sndio"), the
 * name the system has for it, and the one people know it by. */
@interface VESoundInput : NSObject

@property (nonatomic, readonly, copy) NSString *system;
@property (nonatomic, readonly, copy) NSString *device;
@property (nonatomic, readonly, copy) NSString *name;
/* The one the user made the default in the system's sound settings. */
@property (nonatomic, readonly) BOOL isDefault;

+ (instancetype)inputWithSystem:(NSString *)system
                         device:(NSString *)device
                           name:(NSString *)name
                      isDefault:(BOOL)isDefault;

/* Every microphone and line input, the default one first. What a speaker
 * plays is no microphone and not in here. */
+ (NSArray<VESoundInput *> *)microphones;

/* The sound that comes out of the speakers, nil when the sound system
 * cannot hand it over. */
+ (VESoundInput *)computerSound;

/* What "ffmpeg -sources" (or -sinks) prints: each line one device, its name
 * and in brackets a description, the default one marked with a star. */
+ (NSArray<VESoundInput *> *)inputsFromListing:(NSString *)listing
                                        system:(NSString *)system;

/* The arguments that make FFmpeg read it. */
- (NSArray<NSString *> *)inputArguments;

@end

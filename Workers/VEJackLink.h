/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, VEJackRole) {
  VEJackMicrophone = 0,
  /* What every program sends to the speakers. */
  VEJackSpeakers
};

/* JACK is used only where a server answers at that moment: it may be
 * installed and not run, or stop between two recordings. So these ask every
 * time and nothing is remembered.
 *
 * FFmpeg opens JACK as a program without connections. A link makes them,
 * for as long as that FFmpeg runs. */
@interface VEJackLink : NSObject

/* NO in an application that was built without the library that finds a JACK
 * server (make jack=no). Nothing below finds a server then: the computer's
 * own sound cannot be recorded, and the interface has to say so. */
+ (BOOL)isBuiltIn;

+ (BOOL)canPlay;
+ (BOOL)canRecord;

/* The arguments that make FFmpeg read it, with a name used only once. */
+ (NSArray<NSString *> *)inputArgumentsForRole:(VEJackRole)role;

/* For the JACK inputs among the arguments of an FFmpeg that was launched;
 * nil when there are none. */
+ (VEJackLink *)linkForArguments:(NSArray<NSString *> *)arguments;

/* What FFmpeg has to be launched with. */
+ (NSDictionary<NSString *, NSString *> *)environment;

- (void)start;
- (void)stop;

/* What has to be connected, as pairs of port names. Ports are dictionaries
 * as in JackSupport.h. */
+ (NSArray<NSArray<NSString *> *> *)connectionsForClient:(NSString *)client
                                                    role:(VEJackRole)role
                                                   ports:(NSArray *)ports;

@end

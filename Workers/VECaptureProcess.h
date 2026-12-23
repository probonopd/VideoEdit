/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* One run of FFmpeg that goes on until it is told to end, and that tells
 * how loud the sound is meanwhile. Its output is read on a thread of its
 * own, so that a busy main thread never holds a recording up. */
@interface VECaptureProcess : NSObject

/* The log gets what FFmpeg has to say; nil for nowhere. */
- (BOOL)launch:(NSArray<NSString *> *)arguments log:(NSString *)log;

/* To be set before -launch:log:. Above 0 FFmpeg gives way to other
 * programs by that much (nice). */
@property (nonatomic, assign) int niceness;
/* Keeps the last value of every "name=value" line that FFmpeg prints, as
 * its -progress does. */
@property (nonatomic, assign) BOOL keepsValues;
/* Named pipes that FFmpeg writes into besides its files. Should this
 * application die, nobody reads them any more and FFmpeg would never
 * end; its shell then empties them until it has. Nil for none, and then
 * nothing is different. */
@property (nonatomic, copy) NSArray<NSString *> *orphanPipes;
- (NSString *)valueNamed:(NSString *)name;

/* Something typed at FFmpeg while it runs. */
- (void)send:(NSString *)text;

/* Lets FFmpeg complete its files; returns at once. */
- (void)askToEnd;
- (void)waitForEnd;
/* For an FFmpeg that writes no file. */
- (void)killNow;

@property (nonatomic, readonly) BOOL hasEnded;
/* The exit code, -1 as long as there is none. */
@property (nonatomic, readonly) int status;

/* The peak level in dB, and when it arrived in seconds since 1970. */
@property (nonatomic, readonly) double level;
@property (nonatomic, readonly) double soundTime;

/* The end of a filter chain that prints the level 20 times a second. */
+ (NSString *)levelFilter;
/* The level in a line that this filter printed, NAN for another line. */
+ (double)levelFromLine:(NSString *)line;

@end

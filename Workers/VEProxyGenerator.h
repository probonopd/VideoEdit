/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class NSTask;

/* Makes the proxy of one film: its pictures at 540 lines with a keyframe
 * every second, which any computer plays and scrubs, and everything else
 * as it is.
 *
 * The proxy stands in for the film while editing, so a picture has to be
 * in it at the very time it has in the film: the times of the pictures
 * are taken over one by one (a film with a changing frame rate keeps
 * it), a film that is turned by a note in its file is turned in the
 * proxy, its shape stays, and its sound is copied, not encoded again. */
@interface VEProxyGenerator : NSObject

/* Whether a QuickTime file can hold sound of these codecs as it is; the
 * proxy is a Matroska file otherwise, whatever its name. */
+ (BOOL)quickTimeHoldsAudioCodecs:(NSArray<NSString *> *)codecs;

/* The colours of a film that does not say how they are meant are read
 * by its size: as BT.709 from 750000 pixels on, as BT.601 below. The
 * proxy is smaller, so it says which of the two its film is read as:
 * "bt709", "smpte170m", or what the film itself names. */
+ (NSString *)colorSpaceForNamed:(NSString *)named
                           width:(int)width
                          height:(int)height;

+ (NSArray<NSString *> *)argumentsForFile:(NSString *)source
                          framesPerSecond:(double)framesPerSecond
                              colorSpace:(NSString *)colorSpace
                                 matroska:(BOOL)matroska
                                   toPath:(NSString *)proxy;

/* The file is written beside the proxy's place and moved there when it is
 * complete, so a proxy that is found is whole. */
- (instancetype)initWithFile:(NSString *)source
             durationSeconds:(double)duration
             framesPerSecond:(double)framesPerSecond
                   proxyPath:(NSString *)proxyPath;

/* Called on the thread of -make with every program that is started and
 * with nil when it has ended, and with the part that is done, 0 to 1. */
@property (nonatomic, copy) void (^started)(NSTask *task);
@property (nonatomic, copy) void (^progress)(double fraction);

/* Makes the proxy and returns when it is there; not on the main thread.
 * NO with an error when it could not be made or was cancelled; nothing is
 * left behind then. */
- (BOOL)make:(NSError **)error;

/* From any thread. */
- (void)cancel;
@property (readonly) BOOL isCancelled;

@end

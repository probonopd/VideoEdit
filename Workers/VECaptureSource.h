/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEBuildOptions.h"

@class VESoundInput;
@class VELiveFeed;

typedef NS_ENUM(NSInteger, VECaptureKind)
{
  VECaptureKindScreen = 0,
  VECaptureKindCamera = 1,
  /* Sound alone, no picture. */
  VECaptureKindAudio = 2,
  VECaptureKindWindow = 3,
  VECaptureKindArea = 4
};

/* Something that can be recorded: a monitor, a window or a part of the
 * X screen named by its display, a video4linux camera named by its device
 * file, or sound alone. */
@interface VECaptureSource : NSObject

+ (instancetype)sourceWithKind:(VECaptureKind)kind
                        device:(NSString *)device
                          name:(NSString *)name;

/* A part of the screen, in its pixels from the top left. */
+ (instancetype)sourceWithKind:(VECaptureKind)kind
                         frame:(NSRect)frame
                          name:(NSString *)name;

@property (nonatomic, readonly) VECaptureKind kind;
@property (nonatomic, readonly, copy) NSString *device;
@property (nonatomic, readonly, copy) NSString *name;
/* What of the screen is recorded. Empty for the whole of it, and for a
 * window or an area that is still to be chosen. */
@property (nonatomic, readonly) NSRect frame;
/* The window to follow, 0 for none. */
@property (nonatomic, assign) unsigned long window;

/* YES for a monitor, a window and an area. */
@property (nonatomic, readonly) BOOL isOnScreen;

/* The monitors, a window, an area, the cameras, sound alone. */
+ (NSArray<VECaptureSource *> *)availableSources;

@end

/* Everything that is chosen before a recording. */
@interface VECaptureSetup : NSObject

@property (nonatomic, strong) VECaptureSource *source;
/* Nil for none. */
@property (nonatomic, strong) VESoundInput *microphone;
@property (nonatomic, strong) VESoundInput *computerSound;
@property (nonatomic, assign) BOOL showsPointer;
/* 30 unless set. */
@property (nonatomic, assign) int framesPerSecond;
#if VE_UPLOAD
/* Nil unless another program gets a copy of what is recorded; the
 * recording is the same with it and without. */
@property (nonatomic, strong) VELiveFeed *feed;
#endif

@end

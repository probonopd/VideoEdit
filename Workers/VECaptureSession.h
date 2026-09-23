/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const VECaptureErrorDomain;

typedef NS_ENUM(NSInteger, VECaptureKind)
{
  VECaptureKindScreen = 0,
  VECaptureKindCamera = 1,
  /* Sound alone, no picture: the device is unused, only the audio input
   * chosen alongside it captures anything. */
  VECaptureKindAudio = 2
};

/* Something that can be recorded: the X11 screen named by a display, a
 * video4linux camera named by its device file, or sound alone. */
@interface VECaptureSource : NSObject

+ (instancetype)sourceWithKind:(VECaptureKind)kind
                        device:(NSString *)device
                          name:(NSString *)name;

@property (nonatomic, readonly) VECaptureKind kind;
@property (nonatomic, readonly, copy) NSString *device;
@property (nonatomic, readonly, copy) NSString *name;

@end

/* Records a source, with sound from one of ffmpeg's sound systems or
 * none, into a Matroska file: a recording cut off by a crash can still
 * be read up to where it stopped. */
@interface VECaptureSession : NSObject

/* The screen first, then the cameras the system has. */
+ (NSArray<VECaptureSource *> *)availableSources;

/* The sound systems ffmpeg can record from here ("pulse", "alsa",
 * "oss", "sndio"), the one to prefer first. */
+ (NSArray<NSString *> *)availableAudioInputs;

+ (NSArray<NSString *> *)argumentsForSource:(VECaptureSource *)source
                                 audioInput:(NSString *)audioInput
                                     output:(NSString *)output;

- (instancetype)initWithSource:(VECaptureSource *)source
                    audioInput:(NSString *)audioInput
                        output:(NSString *)output;

- (BOOL)start:(NSError **)error;
/* Lets ffmpeg finish the file; returns when it is complete. */
- (BOOL)stop:(NSError **)error;
- (BOOL)isRecording;
- (NSString *)output;

@end

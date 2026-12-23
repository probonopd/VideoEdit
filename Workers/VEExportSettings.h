/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEProjectSettings.h"

@class VEProject;

/* What the film is for; also the tags of the export panel's choices. */
typedef NS_ENUM(NSInteger, VEExportPurpose)
{
  VEExportPurposeBest = 0,
  VEExportPurposeWeb,
  VEExportPurposeScreen,
  VEExportPurposeUpright,
  VEExportPurposeMail,
  VEExportPurposeSound,
  VEExportPurposePicture,
  VEExportPurpose720,
  VEExportPurpose1080,
  VEExportPurpose2160,
  /* The technical settings as the user set them. */
  VEExportPurposeCustom
};

/* The formats are the extensions of their files. */
extern NSString * const VEExportFormatMP4;
extern NSString * const VEExportFormatWebM;
extern NSString * const VEExportFormatMOV;
extern NSString * const VEExportFormatMKV;

/* What an export makes of a film, whoever starts it: size, codec and
 * bitrates, what follows from a purpose, and what can be known to go wrong
 * before it starts. */
@interface VEExportSettings : NSObject

/* All purposes in the order in which they are offered. */
+ (NSArray<NSNumber *> *)purposes;
/* Where films go unless the user says otherwise. */
+ (NSString *)moviesFolder;
/* Not translated yet. */
+ (NSString *)titleOfPurpose:(VEExportPurpose)purpose;
+ (NSString *)explanationOfPurpose:(VEExportPurpose)purpose;
/* A film that is mostly a screen recording has to stay sharp. */
+ (BOOL)isScreenRecording:(VEProject *)project;
/* Markers with names are chapters unless the user says otherwise. */
+ (BOOL)hasNamedMarkers:(VEProject *)project;
/* The audio bitrates in kbit/s that are offered. */
+ (NSArray<NSNumber *> *)audioBitrates;
/* The rate every export is mixed at. */
+ (NSString *)sampleRateText;
/* "about 12 MB" */
+ (NSString *)textForBytes:(double)bytes;

/* H.264 in MP4 as the purpose asks for it, for a film like this one. */
+ (instancetype)settingsForPurpose:(VEExportPurpose)purpose
                           project:(VEProject *)project;

@property (nonatomic, assign) VEExportPurpose purpose;
/* Of a film; sound and a still image have formats of their own. */
@property (nonatomic, copy) NSString *format;
@property (nonatomic, assign) VEExportCodec codec;
@property (nonatomic, assign) NSInteger width;
@property (nonatomic, assign) NSInteger height;
@property (nonatomic, assign) double fps;
@property (nonatomic, assign) NSInteger videoKbps;
@property (nonatomic, assign) NSInteger audioKbps;
@property (nonatomic, assign) NSInteger gopSeconds;
@property (nonatomic, assign) VEExportGpuType gpuType;
/* A text or the path of a picture; nil for none. */
@property (nonatomic, copy) NSString *watermark;
@property (nonatomic, assign) NSInteger watermarkPosition;
@property (nonatomic, assign) double watermarkOpacity;
@property (nonatomic, assign) BOOL includesChapters;

- (NSString *)fileExtension;
/* The encoder library's name of the container. */
- (NSString *)containerName;
/* The largest the file will be. */
- (double)estimatedBytesForProject:(VEProject *)project;
/* YES when even the smallest picture is too large for a mail. */
- (BOOL)isTooLargeToMail:(VEProject *)project;
/* What VEExportTask wants to know. */
- (NSDictionary *)taskSettingsForProject:(VEProject *)project;
/* Dictionaries with "time" and "label" for the VEExportFinisher. */
- (NSArray<NSDictionary *> *)chaptersOfProject:(VEProject *)project;

/* Everything that can be known to go wrong before the export starts, in
 * words that say what to do; nil when it can start. Makes the Movies folder
 * when it is the one and missing, but no other: that is a typing mistake. */
- (NSError *)problemWithPath:(NSString *)path project:(VEProject *)project;

@end

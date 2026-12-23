/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, VEUploadVisibility)
{
  /* Only the owner sees it. The preset. */
  VEUploadVisibilityPrivate = 0,
  /* Whoever has the link. */
  VEUploadVisibilityUnlisted,
  VEUploadVisibilityPublic
};

/* What YouTube shows beside a video, with YouTube's limits. Nothing here
 * is changed on the way: what the user typed is what is sent. */
@interface VEUploadMetadata : NSObject <NSCopying>

@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *videoDescription;
@property (nonatomic, copy) NSArray *tags;
@property (nonatomic, copy) NSString *categoryID;
@property (nonatomic, assign) VEUploadVisibility visibility;
/* @YES, @NO, or nil while the user has not decided. The law asks whoever
 * uploads for this declaration; nobody can make it for them. */
@property (nonatomic, retain) NSNumber *madeForKids;

/* @[ id, English name ] of the categories a video can get. */
+ (NSArray *)categories;
/* "a, b,c" as typed, to tags without empty ones. */
+ (NSArray *)tagsFromText:(NSString *)text;
/* What YouTube counts against its limit of 500. */
+ (NSUInteger)countedLengthOfTags:(NSArray *)tags;

/* Sentences that say what to change before this can be uploaded; empty
 * when it can. */
- (NSArray *)problems;

/* The video resource of videos.insert, parts snippet and status. */
- (NSDictionary *)videoResource;

- (NSDictionary *)plist;
+ (instancetype)metadataWithPlist:(NSDictionary *)plist;

@end

/* Chapters are lines in the description. */
@interface VEUploadChapters : NSObject

/* From the named markers of a film (times in seconds, in any order) the
 * lines "0:00 Name". Nil, with a sentence that says why, when YouTube
 * would not take them as chapters: fewer than three, or one shorter than
 * ten seconds. A first line "0:00" is added when no marker is there. */
+ (NSString *)linesForNames:(NSArray *)names
                      times:(NSArray *)times
                   duration:(double)duration
                     reason:(NSString **)reason;

/* 0:07, 12:05, 1:02:03. */
+ (NSString *)stampForSeconds:(double)seconds hours:(BOOL)hours;

@end

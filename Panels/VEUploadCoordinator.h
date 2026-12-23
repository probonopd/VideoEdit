/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEProject;
@class VEUploadAccount;
@class VEUploadEndpoints;
@class VEUploadJob;
@class VEUploadMetadata;
@class VEUploadStore;
@protocol VEMediaEngine;

/* What the user asked for with the click on Upload. */
@interface VEUploadOrder : NSObject
@property (nonatomic, retain) VEUploadMetadata *metadata;
/* A finished file, or nil: the film is exported for the web first. */
@property (nonatomic, copy) NSString *file;
@property (nonatomic, retain) VEProject *project;
@property (nonatomic, assign) double playhead;
@property (nonatomic, assign) BOOL wantsThumbnail;
@property (nonatomic, assign) BOOL wantsCaptions;
@property (nonatomic, copy) NSString *captionsLanguage;
@end

/* Uploading to YouTube from the windows' side: who is signed in, the
 * upload that runs, its export before and its progress window. One for
 * the application. Nothing here is reachable for an AI assistant. */
@interface VEUploadCoordinator : NSObject

+ (instancetype)sharedCoordinator;

@property (nonatomic, readonly) VEUploadAccount *account;
@property (nonatomic, readonly) VEUploadStore *store;
@property (nonatomic, readonly) VEUploadEndpoints *endpoints;

/* For tests: another service and another folder. */
- (void)useEndpoints:(VEUploadEndpoints *)endpoints
               store:(VEUploadStore *)store;

/* File > Upload to YouTube..., and the same from the export window with
 * the file that was just exported. Without a client ID a panel says what
 * is missing and how to get one. */
- (void)showForProject:(VEProject *)project
                  name:(NSString *)name
              playhead:(double)playhead
                  file:(NSString *)file;

/* Nil, or the sentences of what is missing before anything can be shown. */
- (NSError *)reasonAgainstUploading;

/* At the start of the application: an upload that was not finished is
 * offered again. */
- (void)offerUnfinishedUpload;

/* Opens Google's page in the browser. */
- (void)signInWithScopes:(NSArray *)scopes
              completion:(void (^)(NSError *error))completion;

/* An upload, or the export for one, is running. */
@property (nonatomic, readonly) BOOL isBusy;
/* From the dialog, after every check and question. */
- (void)carryOut:(VEUploadOrder *)order;

/* The picture at a moment as YouTube gets it: from the films themselves,
 * never from their proxies, at most 1280 x 720. */
+ (NSImage *)thumbnailOfProject:(VEProject *)project atTime:(double)time;

/* The progress window, when it was built. */
@property (nonatomic, readonly) NSWindow *progressWindow;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEProject;

@interface VEArchiveWriter : NSObject

@property (nonatomic, strong, readonly) VEProject *project;
@property (nonatomic, strong, readonly) NSURL *projectURL;
@property (nonatomic, strong, readonly) NSURL *archiveURL;

@property (nonatomic, copy) void (^progressHandler)(double fraction, NSString *statusMessage);
@property (nonatomic, copy) void (^completionHandler)(NSURL *archiveURL, NSError *error);

+ (instancetype)writerWithProject:(VEProject *)project
                      projectURL:(NSURL *)projectURL
                      archiveURL:(NSURL *)archiveURL;

- (BOOL)start;
- (void)cancel;

@end

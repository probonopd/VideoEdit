/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString * const VERecentProjectsDidChangeNotification;

@interface VERecentProjectsController : NSObject

@property (nonatomic, readonly) NSArray<NSURL *> *recentProjectURLs;
@property (nonatomic, assign) NSUInteger maxRecentCount;

+ (instancetype)sharedController;

- (void)addRecentProjectURL:(NSURL *)url;
- (void)removeRecentProjectURL:(NSURL *)url;
- (void)clearRecentProjects;
- (void)updateOpenRecentMenu:(NSMenu *)menu target:(id)target action:(SEL)action;

@end

NS_ASSUME_NONNULL_END

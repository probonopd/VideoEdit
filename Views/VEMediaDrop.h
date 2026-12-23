/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEProject;
@class VEMediaAsset;

/* Media that the pointer carries: picked up in the library, or files that
 * come from another application. The timeline and the viewer take both. */
@interface VEMediaDrop : NSObject

/* For registerForDraggedTypes:. */
+ (NSArray<NSString *> *)pasteboardTypes;

/* nil when there is no media on the pasteboard. */
+ (instancetype)dropFromPasteboard:(NSPasteboard *)board;

/* What of it is in the library of this project, in the order picked. The
 * library of another project that is open has other media. */
- (NSArray<VEMediaAsset *> *)assetsInProject:(VEProject *)project;

@property (nonatomic, readonly) NSArray<NSURL *> *files;

@end

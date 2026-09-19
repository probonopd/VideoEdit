/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEProject;

/* The unsaved state of one open document as it was last written. */
@interface VERecoveryRecord : NSObject
{
  NSString *_identifier;
  NSURL *_originalURL;
  VEProject *_project;
}

@property (nonatomic, readonly) NSString *identifier;
/* The file the project was last opened from or saved to; nil when it was
 * never saved. */
@property (nonatomic, readonly) NSURL *originalURL;
@property (nonatomic, readonly) VEProject *project;

@end

/* Keeps the unsaved work of open documents in a directory of its own, so
 * autosaving never touches the project files themselves (SPEC 32). Each
 * record carries the identifier of the process that wrote it: after a
 * crash, the records of processes that are gone are the ones to offer,
 * while those of other running instances are left alone. */
@interface VERecoveryStore : NSObject
{
  NSString *_directory;
}

/* The store in the user's Application Support directory. */
+ (instancetype)defaultStore;

- (instancetype)initWithDirectory:(NSString *)directory;

- (NSString *)pathForIdentifier:(NSString *)identifier;

- (BOOL)saveProject:(VEProject *)project
         identifier:(NSString *)identifier
        originalURL:(NSURL *)originalURL
              error:(NSError **)error;

/* Oldest first. Raises for a record that cannot be read. */
- (NSArray<VERecoveryRecord *> *)recordsLeftByEndedProcesses;

- (void)removeRecordWithIdentifier:(NSString *)identifier;

@end

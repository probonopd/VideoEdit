/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VERecoveryStore.h"
#import "VEProject.h"
#import "VESafeFile.h"

#include <errno.h>
#include <signal.h>
#include <unistd.h>

static NSString * const kRecoveryExtension = @"verecovery";
static NSString * const kProcessKey = @"processIdentifier";
static NSString * const kOriginalPathKey = @"originalPath";
static NSString * const kProjectKey = @"project";

/* EPERM means the process exists but belongs to someone else. */
static BOOL ProcessIsRunning(int pid)
{
  return kill(pid, 0) == 0 || errno == EPERM;
}

@implementation VERecoveryRecord

@synthesize identifier = _identifier;
@synthesize originalURL = _originalURL;
@synthesize project = _project;

- (instancetype)initWithIdentifier:(NSString *)identifier
                       originalURL:(NSURL *)originalURL
                           project:(VEProject *)project
{
  self = [super init];
  if (self != nil)
    {
      _identifier = [identifier copy];
      _originalURL = [originalURL retain];
      _project = [project retain];
    }
  return self;
}

- (void)dealloc
{
  [_identifier release];
  [_originalURL release];
  [_project release];
  [super dealloc];
}

@end

@implementation VERecoveryStore

+ (instancetype)defaultStore
{
  NSArray *paths = NSSearchPathForDirectoriesInDomains(
    NSApplicationSupportDirectory, NSUserDomainMask, YES);
  if ([paths count] == 0)
    [NSException raise: NSInternalInconsistencyException
                format: @"No Application Support directory for recovery"];
  NSString *dir = [[paths[0] stringByAppendingPathComponent: @"VideoEdit"]
                    stringByAppendingPathComponent: @"Recovery"];
  return [[[self alloc] initWithDirectory: dir] autorelease];
}

- (instancetype)initWithDirectory:(NSString *)directory
{
  self = [super init];
  if (self != nil)
    _directory = [directory copy];
  return self;
}

- (void)dealloc
{
  [_directory release];
  [super dealloc];
}

- (NSString *)pathForIdentifier:(NSString *)identifier
{
  return [[_directory stringByAppendingPathComponent: identifier]
           stringByAppendingPathExtension: kRecoveryExtension];
}

- (BOOL)saveProject:(VEProject *)project
         identifier:(NSString *)identifier
        originalURL:(NSURL *)originalURL
              error:(NSError **)error
{
  if (![[NSFileManager defaultManager] createDirectoryAtPath: _directory
                                 withIntermediateDirectories: YES
                                                  attributes: nil
                                                       error: error])
    return NO;

  NSMutableDictionary *record = [NSMutableDictionary dictionary];
  record[kProcessKey] = @((int)getpid());
  record[kProjectKey] = [project plistRepresentation];
  if (originalURL != nil)
    record[kOriginalPathKey] = [originalURL path];

  NSData *data =
    [NSPropertyListSerialization dataWithPropertyList: record
                                               format: NSPropertyListXMLFormat_v1_0
                                              options: 0
                                                error: error];
  if (data == nil)
    return NO;
  /* A crash or a full disk while writing leaves the previous record. */
  return [VESafeFile writeData: data
                        toPath: [self pathForIdentifier: identifier]
                         error: error];
}

- (NSArray<VERecoveryRecord *> *)recordsLeftByEndedProcesses
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *entries = [NSMutableArray array];
  for (NSString *name in [fm contentsOfDirectoryAtPath: _directory error: NULL])
    {
      if (![[name pathExtension] isEqualToString: kRecoveryExtension])
        continue;
      NSString *path = [_directory stringByAppendingPathComponent: name];
      NSData *data = [NSData dataWithContentsOfFile: path];
      id record = data == nil ? nil
        : [NSPropertyListSerialization propertyListWithData: data
                                                    options: 0
                                                     format: NULL
                                                      error: NULL];
      if (![record isKindOfClass: [NSDictionary class]]
          || ![record[kProcessKey] isKindOfClass: [NSNumber class]]
          || ![record[kProjectKey] isKindOfClass: [NSDictionary class]])
        [NSException raise: NSInternalInconsistencyException
                    format: @"Unreadable recovery record %@", path];
      if (ProcessIsRunning([record[kProcessKey] intValue]))
        continue;

      NSString *originalPath = record[kOriginalPathKey];
      VEProject *project = [VEProject projectWithPlist: record[kProjectKey]];
      VERecoveryRecord *entry = [[VERecoveryRecord alloc]
        initWithIdentifier: [name stringByDeletingPathExtension]
               originalURL: originalPath != nil
                              ? [NSURL fileURLWithPath: originalPath] : nil
                   project: project];
      [project release];
      NSDate *date = [[fm attributesOfItemAtPath: path error: NULL]
                       fileModificationDate];
      [entries addObject: @{ @"date": date, @"record": entry }];
      [entry release];
    }

  [entries sortUsingComparator: ^NSComparisonResult(NSDictionary *a,
                                                    NSDictionary *b) {
    return [a[@"date"] compare: b[@"date"]];
  }];
  return [entries valueForKey: @"record"];
}

- (void)removeRecordWithIdentifier:(NSString *)identifier
{
  NSString *path = [self pathForIdentifier: identifier];
  NSFileManager *fm = [NSFileManager defaultManager];
  if ([fm fileExistsAtPath: path] && ![fm removeItemAtPath: path error: NULL])
    [NSException raise: NSInternalInconsistencyException
                format: @"Cannot remove recovery record %@", path];
}

@end

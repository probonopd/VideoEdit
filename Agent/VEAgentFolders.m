/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentFolders.h"
#import "VEMediaAsset.h"
#import "VEProject.h"

#include <limits.h>
#include <stdlib.h>

@implementation VEAgentFolders
{
  NSMutableDictionary<NSString *, NSMutableDictionary *> *_answers;
}

+ (instancetype)sharedFolders
{
  static VEAgentFolders *shared = nil;
  if (shared == nil)
    shared = [[VEAgentFolders alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    _answers = [NSMutableDictionary new];
  return self;
}

- (void)dealloc
{
  [_answers release];
  [super dealloc];
}

+ (NSString *)folderOfFile:(NSString *)path
{
  char real[PATH_MAX];
  if (path == nil || realpath ([path fileSystemRepresentation], real) == NULL)
    return nil;
  return [[[NSFileManager defaultManager]
    stringWithFileSystemRepresentation: real length: strlen (real)]
    stringByDeletingLastPathComponent];
}

+ (BOOL)project:(VEProject *)project usesFolder:(NSString *)folder
{
  for (VEMediaAsset *asset in project.assets)
    if ([[self folderOfFile: [asset.fileURL path]] isEqual: folder])
      return YES;
  return NO;
}

- (NSNumber *)answerForFolder:(NSString *)folder client:(NSString *)client
{
  return _answers[client][folder];
}

- (void)setAllowed:(BOOL)allowed
         forFolder:(NSString *)folder
            client:(NSString *)client
{
  if (_answers[client] == nil)
    _answers[client] = [NSMutableDictionary dictionary];
  _answers[client][folder] = @(allowed);
}

- (void)forgetAnswers
{
  [_answers removeAllObjects];
}

@end

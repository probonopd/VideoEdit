/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentFolders.h"
#import "VEAgentJobs.h"
#import "VEMediaAsset.h"
#import "VEProject.h"

#import <AppKit/AppKit.h>

#include <limits.h>
#include <stdlib.h>

@implementation VEAgentFolders
{
  NSMutableDictionary<NSString *, NSMutableDictionary *> *_answers;
  NSMutableSet<NSString *> *_savedByAssistant;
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
    {
      _answers = [NSMutableDictionary new];
      _savedByAssistant = [NSMutableSet new];
    }
  return self;
}

- (void)dealloc
{
  [_answers release];
  [_savedByAssistant release];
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

- (void)askAboutFile:(NSString *)file
               inJob:(NSString *)job
              client:(NSString *)client
         explanation:(NSString *)explanation
              answer:(void (^)(void))answer
{
  NSString *folder = [VEAgentFolders folderOfFile: file];
  NSString *shown = [folder stringByAbbreviatingWithTildeInPath];
  /* The assistant reads the path that it gave: where a link leads is not its
   * business. */
  [[VEAgentJobs sharedJobs]
       askInJob: job
       question: [NSString stringWithFormat:
                   _(@"Let the AI agent use files from %@?"), shown]
    explanation: [NSString stringWithFormat: explanation, shown]
           note: [NSString stringWithFormat:
                   @"Waiting for the user: in the window of VideoEdit, below "
                   @"the picture, they are asked whether you may use files "
                   @"from the folder of %@. Tell them, then ask for the job "
                   @"again.", file]
         answer: ^(BOOL allowed) {
           [self setAllowed: allowed forFolder: folder client: client];
           answer ();
         }];
}

- (void)assistantSavedFile:(NSString *)path
{
  [_savedByAssistant addObject: [path stringByResolvingSymlinksInPath]];
}

- (BOOL)folder:(NSString *)folder isThatOfProjectFile:(NSString *)path
{
  return [[VEAgentFolders folderOfFile: path] isEqual: folder]
    && ![_savedByAssistant containsObject:
          [path stringByResolvingSymlinksInPath]];
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEProject;

/* From which folders an assistant may import media and open projects: from
 * those that are known anyway, and from those the user has allowed to it. What the user answered
 * is kept for each client until it is gone or AI Agent Control is turned
 * off, never in a file. Main thread. */
@interface VEAgentFolders : NSObject

+ (instancetype)sharedFolders;

/* Where the file really lies, with all links followed; nil when it is not
 * there. */
+ (NSString *)folderOfFile:(NSString *)path;
+ (BOOL)project:(VEProject *)project usesFolder:(NSString *)folder;

/* @YES or @NO as the user answered, nil when they were not asked yet. */
- (NSNumber *)answerForFolder:(NSString *)folder client:(NSString *)client;
- (void)setAllowed:(BOOL)allowed
         forFolder:(NSString *)folder
            client:(NSString *)client;
- (void)forgetAnswers;

/* Asks whether files of the folder of this one may be used, in the line of
 * the main windows, and keeps the answer before the block is called. In the
 * explanation %@ stands for the folder. */
- (void)askAboutFile:(NSString *)file
               inJob:(NSString *)job
              client:(NSString *)client
         explanation:(NSString *)explanation
              answer:(void (^)(void))answer;

/* The folder of a project that is open is known, but not when an assistant
 * has saved it there: it could make any folder a known one. */
- (void)assistantSavedFile:(NSString *)path;
- (BOOL)folder:(NSString *)folder isThatOfProjectFile:(NSString *)path;

@end

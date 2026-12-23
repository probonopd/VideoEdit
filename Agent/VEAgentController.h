/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;

/* Posted when the connection was turned on or off or could not be. */
extern NSString * const VEAgentStatusDidChangeNotification;
/* Posted by a VideoDocument that an assistant has changed; the userInfo has
 * the "label" of the step. */
extern NSString * const VEAgentDidChangeFilmNotification;

/* Lets an AI agent read and change the films that are open. Off until the
 * user turns it on in the preferences. It keeps no text or picture of its
 * own: what an agent reads goes to the program that is connected. */
@interface VEAgentController : NSObject

+ (instancetype)sharedController;

/* At launch: listens when the preferences allow it. */
- (void)startIfAllowed;
/* Turns it on or off at once and remembers it. When it cannot be turned on
 * nothing is remembered and the error says why. */
- (BOOL)setAllowed:(BOOL)allowed error:(NSError **)error;

@property (nonatomic, readonly) BOOL serving;
/* Why it does not listen although the preferences allow it, or nil. */
@property (nonatomic, readonly, copy) NSString *problem;

/* What an AI application has to run to be connected: the path of
 * videoedit-mcp in this copy of VideoEdit. */
- (NSString *)connectionProgram;
/* The same, quoted for a shell where it has to be. */
- (NSString *)connectionCommand;

/* One request, as it comes from the socket. */
- (id)callMethod:(NSString *)method
          params:(NSDictionary *)params
           error:(NSError **)error;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Does what an AI application does to be connected: starts videoedit-mcp,
 * asks it for the film and says in words what works or what is missing.
 * The application answers itself, so the main thread has to stay free. */
@interface VEAgentConnectionTest : NSObject

/* On the main thread; the handler gets a sentence for the user there. */
+ (void)testProgram:(NSString *)path
            handler:(void (^)(BOOL works, NSString *sentence))handler;

/* How long the program may take; 20 seconds. */
+ (NSTimeInterval)patience;

@end

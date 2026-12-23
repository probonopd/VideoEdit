/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEAgentServer;

/* Answers one request, on the main thread. Returns the answer as JSON
 * objects, or nil and an error whose code is that of JSON-RPC; everything
 * else in its userInfo that JSON knows becomes error.data. */
@protocol VEAgentServerDelegate <NSObject>
- (id)agentServer:(VEAgentServer *)server
       callMethod:(NSString *)method
           params:(NSDictionary *)params
            error:(NSError **)error;
@end

/* JSON-RPC 2.0 for AI agents on a Unix socket: one object for each line in
 * both directions, no network port. Only the user who runs the application
 * can connect: the folder of the socket is 0700, the socket 0600, and the
 * user id at the other end is checked. Foundation and POSIX only. */
@interface VEAgentServer : NSObject

/* $VIDEOEDIT_AGENT_SOCKET, or ~/.videoedit/agent.sock. */
+ (NSString *)defaultSocketPath;

/* The delegate is not retained. */
- (instancetype)initWithSocketPath:(NSString *)path
                          delegate:(id<VEAgentServerDelegate>)delegate;

@property (nonatomic, readonly, copy) NSString *socketPath;
@property (nonatomic, readonly) BOOL running;

/* While the delegate answers: who asks. The "session" that a request names,
 * which videoedit-mcp makes up anew each time it is started, or else a name
 * for the connection that it came over. */
@property (nonatomic, readonly, copy) NSString *currentClient;

/* The longest request, 1 MiB. */
@property (nonatomic, assign) NSUInteger maximumRequestBytes;
/* How long a request waits for the main thread, which has no time while a
 * dialog or a menu is open, before it is withdrawn and answered with "busy";
 * 4 seconds. */
@property (nonatomic, assign) NSTimeInterval patience;
/* After how long a silent connection is closed; 10 minutes. When there are
 * eight and one more comes, the one that was silent longest goes at once. */
@property (nonatomic, assign) NSTimeInterval idleTime;

/* Main thread. Refuses when another process answers at the path, and when
 * something is there that is not a socket, which is never removed. A socket
 * that a crash left behind is replaced. */
- (BOOL)startWithError:(NSError **)error;
/* Closes all connections and removes the socket. A request that has not
 * begun yet is not carried out. */
- (void)stop;

@end

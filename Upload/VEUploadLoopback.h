/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The address on this computer to which the browser comes back at the end
 * of a sign-in: 127.0.0.1 on a port that the kernel chooses, open only
 * between -open and -close. Blocking; used from the thread that signs in. */
@interface VEUploadLoopback : NSObject

- (BOOL)open;
@property (nonatomic, readonly) int port;
/* http://127.0.0.1:<port>, exactly as it has to be sent to Google. */
@property (nonatomic, readonly) NSString *redirectURI;

/* Waits for the browser. Only a request to "/" that carries this state
 * counts; anything else is answered with a page that says so and the
 * waiting goes on. Returns the code and keeps the browser waiting for
 * -answerWithTitle:text:, or nil with an error: refused by the user,
 * time-out, cancelled. */
- (NSString *)waitForCodeWithState:(NSString *)state
                           timeout:(NSTimeInterval)timeout
                             error:(NSError **)error;

/* The page that ends the sign-in in the browser. Plain text, escaped here. */
- (void)answerWithTitle:(NSString *)title text:(NSString *)text;

/* From any thread. */
- (void)cancel;
- (void)close;

/* "a=1&b=x%20y" as a dictionary; nil when it is malformed. */
+ (NSDictionary *)fieldsOfQuery:(NSString *)query;

@end

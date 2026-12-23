/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A client in the same process as the server: it lets the main run loop go
 * on while it waits for an answer. */
int VETestConnect (NSString *path);
/* The next line, or nil when the connection was closed or time is up. */
NSString *VETestReadLine (int fd, NSTimeInterval seconds);
void VETestSend (int fd, NSString *text);
/* Sends a line and returns the answer. */
NSString *VETestAsk (int fd, NSString *line);
/* A request with this method: the whole answer. */
NSDictionary *VETestCall (int fd, NSString *method, NSDictionary *params);
void VETestRun (NSTimeInterval seconds);

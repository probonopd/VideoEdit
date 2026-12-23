/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEXConnection.h"

@class VEXWatcher;

@protocol VEXWatcherDelegate
/* An XEvent *, on the main thread. */
- (void)watcher:(VEXWatcher *)watcher receivedEvent:(void *)event;
@end

/* Hands over the events of a connection as they arrive, also while a menu
 * or a modal panel is open. Neither the delegate nor the watcher itself is
 * kept by anything here: stop it before it goes away. */
@interface VEXWatcher : NSObject

- (instancetype)initWithConnection:(VEXConnection *)connection
                          delegate:(id<VEXWatcherDelegate>)delegate;
/* What has arrived so far, without waiting for the run loop. */
- (void)deliver;
- (void)stop;

@end

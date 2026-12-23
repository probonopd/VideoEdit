/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEXWatcher.h"

#include <X11/Xlib.h>

/* By their value: the names are the interface library's, and this layer
 * works without it. */
static NSString * const kModalMode = @"NSModalPanelRunLoopMode";
static NSString * const kTrackingMode = @"NSEventTrackingRunLoopMode";

@interface VEXWatcher () <RunLoopEvents>
@end

@implementation VEXWatcher
{
  VEXConnection *_connection;
  id<VEXWatcherDelegate> _delegate;
}

- (instancetype)initWithConnection:(VEXConnection *)connection
                          delegate:(id<VEXWatcherDelegate>)delegate
{
  self = [super init];
  if (self != nil)
    {
      _connection = [connection retain];
      _delegate = delegate;
      void *file = (void *)(intptr_t)ConnectionNumber([connection display]);
      for (NSString *mode in @[ NSDefaultRunLoopMode, kModalMode,
                                kTrackingMode ])
        [[NSRunLoop currentRunLoop] addEvent: file
                                        type: ET_RDESC
                                     watcher: self
                                     forMode: mode];
      [self deliver];
    }
  return self;
}

- (void)dealloc
{
  [self stop];
  [super dealloc];
}

- (void)deliver
{
  [self retain];
  while (_connection != nil && XPending([_connection display]) > 0)
    {
      XEvent event;
      XNextEvent([_connection display], &event);
      [_delegate watcher: self receivedEvent: &event];
    }
  [self release];
}

- (void)receivedEvent:(void *)data
                 type:(RunLoopEventType)type
                extra:(void *)extra
              forMode:(NSString *)mode
{
  (void)data;
  (void)type;
  (void)extra;
  (void)mode;
  [self deliver];
}

- (void)stop
{
  if (_connection == nil)
    return;
  void *file = (void *)(intptr_t)ConnectionNumber([_connection display]);
  for (NSString *mode in @[ NSDefaultRunLoopMode, kModalMode, kTrackingMode ])
    [[NSRunLoop currentRunLoop] removeEvent: file
                                       type: ET_RDESC
                                    forMode: mode
                                        all: YES];
  [_connection release];
  _connection = nil;
}

@end

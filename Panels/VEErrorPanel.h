/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* An error in plain words, with what the machine said kept behind a
 * Details button (SPEC 38). A panel of its own rather than NSAlert,
 * because NSAlert here has no room for an accessory view. */
@interface VEErrorPanel : NSObject
{
  NSWindow *_window;
  NSString *_messageText;
  NSString *_explanationText;
  NSString *_detailText;
  BOOL _detailsVisible;
  BOOL _presented;
}

/* Shows the error and returns when the user has read it. */
+ (void)presentError:(NSError *)error;
+ (void)presentMessage:(NSString *)message
           explanation:(NSString *)explanation
                detail:(NSString *)detail;

- (instancetype)initWithMessage:(NSString *)message
                    explanation:(NSString *)explanation
                         detail:(NSString *)detail;

/* Message, recovery suggestion and, as the detail, the failure reason
 * and whatever error lies underneath. */
- (instancetype)initWithError:(NSError *)error;

- (void)runModal;
- (void)toggleDetails:(id)sender;

/* Runs the panel once whatever is going on right now has finished, so a
 * modal session never starts inside another one. */
- (void)presentWhenIdle;

@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) BOOL detailsVisible;
@property (nonatomic, readonly) BOOL canShowDetails;
@property (nonatomic, readonly, copy) NSString *messageText;
@property (nonatomic, readonly, copy) NSString *explanationText;
@property (nonatomic, readonly, copy) NSString *detailText;

@end

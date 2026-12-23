/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VideoDocument;

/* What a project's Proxies setting does. Automatic: the films that play
 * badly on this computer get a proxy in the background, and the viewer
 * shows a proxy as soon as it is there. Never: nothing is measured, made
 * or shown. Ask: the films are measured, and when one plays badly the
 * user is asked once what the proxies cost in time and room; the answer
 * becomes the project's setting (an edit like any other), so it is never
 * asked again.
 *
 * An edit never waits for a proxy: the film is shown from its own files
 * until one is ready. The export, a still frame and what an assistant
 * looks at are made by engines of their own, which never take one. */
@interface VEProxyPreparation : NSObject

/* Does not keep the document, which has to send -stop before it goes. */
- (instancetype)initWithDocument:(VideoDocument *)document;

/* Follows every edit by itself; this is for what is no edit, such as a
 * project that was opened or a file that was found again. */
- (void)update;
- (void)stop;

/* The Stop button of the library: no more proxies for this project until
 * it is opened again or Proxies is set anew. Those that are ready stay
 * in use. */
- (void)stopMaking;

/* What the library shows as work under way, nil for none, and how far
 * the proxy in work is. */
- (NSString *)activityText;
- (double)activityFraction;

/* The question of Ask. With a block the block answers instead of a
 * dialog (YES makes the proxies); tests use it. */
@property (nonatomic, copy) BOOL (^answer)(NSString *question);
@property (nonatomic, readonly) NSUInteger questionsAsked;

@end

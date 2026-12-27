/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VETrack;

/* Everything that can be done to the selected clips, in one table. The
 * Clip menu lists all of it; the menu a right click on a clip opens is the
 * short form of the same table, so the two always say and do the same. An
 * item means what its action, tag and represented object say, never what
 * its title says. */
@interface VEClipMenu : NSObject

/* The whole table, for the menu bar: actions go up the responder chain
 * and the items carry their keys. */
+ (void)addItemsToMenu:(NSMenu *)menu;

/* The short form, for a clip in the timeline. */
+ (NSMenu *)contextMenuWithTarget:(id)target;

/* Only the choices below Speed: for the clip's badge and the toolbar. */
+ (NSMenu *)speedMenuWithTarget:(id)target;

/* What a right click on a track's header or beside its clips offers. */
+ (NSMenu *)menuForTrack:(VETrack *)track
                   named:(NSString *)name
              withTarget:(id)target;

/* What a right click on the picture in the viewer offers. */
+ (NSMenu *)menuForPictureWithTarget:(id)target;

/* The kinds of track that can be added. */
+ (void)addAddTrackItemsToMenu:(NSMenu *)menu;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Choices that several menus and popups offer alike. Each item carries
 * what it stands for as its tag or represented object, so what an item
 * means never depends on its translated title. */
@interface VEMenuChoices : NSObject

/* The colours a clip can be labelled with: upper-case hex as the
 * represented object, none for "no label". */
+ (void)addLabelColorsToMenu:(NSMenu *)menu target:(id)target action:(SEL)action;

/* The motions a still can have, with the VEAutoMotionPreset as tag. */
+ (void)addMotionPresetsToMenu:(NSMenu *)menu;

/* The same two lists without a menu, as title and what it stands for (0
 * for no label, the preset as a number): a menu is costly to make and to
 * let go of, and the inspector asks for every clip of a selection. */
+ (NSArray<NSArray *> *)labelColorChoices;
+ (NSArray<NSArray *> *)motionPresetChoices;

/* What a title does by itself, before any motion is chosen for it: None,
 * Slide In or Roll. It stands in the place of None. */
+ (NSString *)ownMotionOfTitlePayload:(NSDictionary *)payload;

@end

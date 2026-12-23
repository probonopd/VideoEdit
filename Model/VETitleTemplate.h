/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@interface VETitleTemplate : NSObject

@property (nonatomic, copy, readonly) NSString *templateID;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSString *templateDescription;
@property (nonatomic, copy, readonly) NSString *fontName;
/* Pixels of a 1080-line frame; the Title Editor scales it to the
 * project's frame height. */
@property (nonatomic, assign, readonly) CGFloat fontSize;
@property (nonatomic, copy, readonly) NSString *textColorHex;
@property (nonatomic, copy, readonly) NSString *backgroundColorHex;
@property (nonatomic, assign, readonly) CGFloat backgroundAlpha;
@property (nonatomic, copy, readonly) NSString *alignment;
@property (nonatomic, assign, readonly) BOOL hasBackground;
/* The background is a plate behind the text, see VETitlePlateKey. */
@property (nonatomic, assign, readonly) BOOL hasPlate;
/* Where the middle of the text goes, as fractions from the left and from
 * the top; the middle of the frame when the style does not say. */
@property (nonatomic, assign, readonly) CGFloat positionX;
@property (nonatomic, assign, readonly) CGFloat positionY;
@property (nonatomic, assign, readonly) double fadeIn;
@property (nonatomic, assign, readonly) double fadeOut;
@property (nonatomic, assign, readonly) double animationDuration;

+ (NSArray<VETitleTemplate *> *)allTemplates;
+ (VETitleTemplate *)templateWithID:(NSString *)templateID;

/* Title styles from plists in another folder (SPEC 40); the built-in
 * styles and Library/VideoEdit/TitleTemplates of every domain are read by
 * themselves. A style without an id, or with one that is taken, is
 * skipped. Returns how many were added. */
+ (NSUInteger)addTemplatesFromDirectory:(NSString *)directory;

@end

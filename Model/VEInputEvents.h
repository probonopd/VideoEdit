/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The modifiers by what they do on this desktop, not by the key they are
 * on. The order is that in which menus write them. */
typedef NS_OPTIONS(NSUInteger, VEKeyModifiers)
{
  VEKeyModifierControl = 1 << 0,
  VEKeyModifierOption = 1 << 1,
  VEKeyModifierShift = 1 << 2,
  VEKeyModifierCommand = 1 << 3
};

typedef NS_ENUM(NSInteger, VEInputEventKind)
{
  VEInputEventKey = 0,
  VEInputEventClick = 1
};

/* A shortcut, a named key or a click during a recording. */
@interface VEInputEvent : NSObject

@property (nonatomic, assign) VEInputEventKind kind;
/* Seconds of the film. */
@property (nonatomic, assign) double time;
@property (nonatomic, assign) VEKeyModifiers modifiers;
/* The name the X library has for the key: "s", "Return", "F5". */
@property (nonatomic, copy) NSString *key;
/* Pixels of the picture, from its top left. */
@property (nonatomic, assign) double x;
@property (nonatomic, assign) double y;
/* 1 left, 2 middle, 3 right. */
@property (nonatomic, assign) int button;

/* NO for plain typing: letters, digits, signs and spaces with nothing or
 * only Shift held. Such a key must not be written down anywhere, since it
 * may belong to a password. */
+ (BOOL)mayRecordKey:(NSString *)key modifiers:(VEKeyModifiers)modifiers;

/* As a line of the file. */
- (NSString *)line;
+ (instancetype)eventFromLine:(NSString *)line;

/* The way the menus of the desktop write a shortcut: the symbols of
 * Control, Option, Shift and Command, then the key. */
+ (NSString *)notationForKey:(NSString *)key
                   modifiers:(VEKeyModifiers)modifiers;

@end

/* Some text that is shown for a while. */
@interface VEKeyCaption : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) double start;
@property (nonatomic, assign) double end;
@end

/* What was clicked and which shortcuts were used during a recording, kept
 * in a text file beside the picture. */
@interface VEInputEvents : NSObject

@property (nonatomic, readonly, copy) NSArray<VEInputEvent *> *events;
/* The size of the recorded picture. */
@property (nonatomic, readonly) NSSize pictureSize;

- (instancetype)initWithEvents:(NSArray<VEInputEvent *> *)events
                   pictureSize:(NSSize)size;

/* Nil when there is no such file or it is something else. */
+ (instancetype)eventsWithContentsOfFile:(NSString *)path;

/* The file that belongs to a recording, by its name. */
+ (NSString *)pathForRecording:(NSString *)picturePath;

/* The first line of a file. */
+ (NSString *)headerForPictureSize:(NSSize)size;

/* While a recording runs the times are those of the clock. This makes them
 * times of the film, of which each part began at one of the starts and has
 * one of the lengths. NO when there is nothing to convert. */
+ (BOOL)convertLiveFile:(NSString *)live
                 toFile:(NSString *)path
                 starts:(NSArray<NSNumber *> *)starts
                lengths:(NSArray<NSNumber *> *)lengths;

- (NSArray<VEInputEvent *> *)clicks;

/* The shortcuts as captions: one stays for a second and a half and gives
 * way to the next, the same one several times in a row is one with a
 * count, and those that follow too quickly to be read share one. */
- (NSArray<VEKeyCaption *> *)keyCaptions;

@end

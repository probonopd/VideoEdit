/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class VEBackgroundTask;

/* How closely to look. Each step costs more and begins with what the one
 * before it found. */
typedef NS_ENUM(NSInteger, VEScanDepth)
{
  /* The sizes of the packets, which need no decoding, and the keyframes. */
  VEScanQuick = 0,
  /* Small pictures every half second where something changes as well. */
  VEScanNormal,
  /* Every picture around a change as well, to name the frame. */
  VEScanExact
};

/* "quick", "normal" and "exact"; NO for any other word. */
extern BOOL VEScanDepthFromName(NSString *name, VEScanDepth *depth);
extern NSString *VEScanDepthName(VEScanDepth depth);

/* Recognizes what happens in the picture of a film, by arithmetic on very
 * small pictures and without an AI model.
 *
 * The answer is a property list of words and numbers. Times are seconds from
 * the beginning of the file, as a clip counts them, whatever time stamp its
 * first picture carries. An area is [x, y, width, height] in parts of the
 * picture as it is shown, from its top left. "sure" is from 0 to 1.
 *
 *   version, depth ("quick"...), from, to, width, height, framesPerSecond
 *   looksLike  { kind = screen | camera; sure }, missing when unclear
 *   colors     [ { color = "#rrggbb"; share } ], most frequent first
 *
 * and these lists, each sorted by time. A list that is EMPTY was looked for
 * and not found; one that is MISSING was not looked for at this depth.
 *
 *   coarse     [ [from, to], ... ]
 *              where only the first and the last picture were looked at,
 *              because more is too much work for this depth: cuts, fades,
 *              typing and the like may be missing from there, which is
 *              common for "quick", and for "normal" in films of many bits
 *              or with keyframes far apart. "exact" has none.
 *   cuts       [ { time; within; frame; sure } ]
 *              time is that of the first picture after the cut, which may be
 *              earlier by up to "within" seconds; 0 when it is exact, and
 *              only then "frame" counts the pictures of the file from 0
 *              (missing when the scan did not begin with the file).
 *              Up to 0.8 only the encoder and the pictures around it tell.
 *   dissolves  [ { from; to; sure } ], from normal on; the least certain
 *              list: with much movement some are missing
 *   fades      [ { from; to; through = black | white; sure } ],
 *              from normal on
 *   black, white  [ { from; to; sure } ]
 *   dark, bright  [ { from; to; brightness; sure } ], 0 to 1; of a camera
 *   stills     [ { from; to; frozen; sure } ]
 *              nothing happens but noise, a blinking cursor or a moving
 *              mouse pointer; frozen when not even noise is left. A
 *              camera is only ever frozen, otherwise its picture moves.
 *   activity   [ { from; to; area; sure } ]
 *              where on the screen something happens: areas worth a zoom.
 *              Missing for a camera picture.
 *   windows    [ { time; within; area; what = appears | goes; sure } ]
 *              a window, dialog or menu
 *   scrolling  [ { from; to; area; direction = up | down; sure } ]
 *              down when later text comes into sight
 *   typing     [ { from; to; area; sure } ], of a screen, from normal on:
 *              that letters are added there one after another, by a person
 *              or a program, never what
 *   camera     [ { from; to; what = pan | shake; direction = left | right |
 *                  up | down; sure } ], from normal on; a pan names where
 *              the camera turns, a shake is trembling that is easily seen
 *   views      [ { ranges = [ [from, to], ... ]; sure } ]
 *              the same view more than once: a retake, or back to a scene
 */
@interface VEPictureScan : NSObject

/* Takes a while and belongs on a thread of its own; ends within a second of
 * the task being cancelled, then returns nil and no error. Nil with an error
 * when the file cannot be read or has no picture. A "to" that is not after
 * "from" means to the end. The answer is kept for the file until the file
 * changes. */
+ (NSDictionary *)scanOfFile:(NSString *)path from:(double)from to:(double)to
                       depth:(VEScanDepth)depth task:(VEBackgroundTask *)task
                       error:(NSError **)error;

/* The kept answer to the same question, at once; nil when there is none. */
+ (NSDictionary *)keptScanOfFile:(NSString *)path
                            from:(double)from to:(double)to
                           depth:(VEScanDepth)depth;

@end

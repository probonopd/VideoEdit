/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEClip.h"

/* Effects, transform and keyframes of one clip, for the mutation block of a
 * command. The numbers have to be in the range that the catalog says. */
@interface VEClip (Effects)

/* A look is made of colors and stands alone: another one takes its place. A
 * LUT is a file that can go with it. */
+ (BOOL)isLook:(NSString *)effectID;

/* What an effect starts with so that it can be seen; the defaults of the
 * catalog leave the picture as it is. Nil where the defaults will do. */
+ (NSDictionary<NSString *, NSNumber *> *)
    startingValuesOfEffect:(NSString *)effectID inFrame:(NSSize)frame;

/* Counted from 1 among those with the same id; nil when there are fewer. */
- (VEEffect *)effectWithID:(NSString *)effectID
                occurrence:(NSUInteger)occurrence;
- (VEAudioEffect *)audioEffectWithID:(NSString *)effectID
                          occurrence:(NSUInteger)occurrence;

/* An effect of the catalog at the end of the list, or in the place of the
 * look that is there. */
- (void)addEffectWithID:(NSString *)effectID
                 values:(NSDictionary<NSString *, NSNumber *> *)values
                   file:(NSString *)path;
- (void)addAudioEffectWithID:(NSString *)effectID
                      values:(NSDictionary<NSString *, NSNumber *> *)values;
- (void)removeLook;

/* Percent of the picture that are cut off at each side; the crop that is
 * there changes, and goes when nothing is cut off. */
- (void)cropLeft:(double)left top:(double)top
           right:(double)right bottom:(double)bottom;

/* One value of a keyed property ("scale", "positionX", "positionY",
 * "rotation", "opacity", "volume") for the whole clip. */
- (void)setValue:(double)value ofKeyedProperty:(NSString *)property;
/* Times from the beginning of the clip and values, in place of the keyframes
 * that are there. */
- (void)setKeyframes:(NSArray<NSArray<NSNumber *> *> *)keyframes
               style:(VEKeyframeStyle)style
     ofKeyedProperty:(NSString *)property;
/* Opacity and volume are what they are for the whole clip again, size, place
 * and rotation as recorded. */
- (void)removeKeyframesOfKeyedProperty:(NSString *)property;

/* The sound of other clips goes down by a part of it while this one is
 * heard, or not any more. */
- (void)duckOthersBy:(double)reduction transition:(double)seconds;
- (void)stopDucking;

@end

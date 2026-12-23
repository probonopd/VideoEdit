/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEAutoMotionPreset.h"
#import "VEClip.h"
#import "VEKeyframes.h"
#import "VETrack.h"

/* The words an assistant reads and writes for what the model counts. They
 * must stay the same from version to version and in every language. */

NSArray<NSString *> *VEAgentMotionNames (void);
NSString *VEAgentMotionName (VEAutoMotionPreset preset);
BOOL VEAgentMotionFromName (NSString *name, VEAutoMotionPreset *preset);

NSArray<NSString *> *VEAgentBlendNames (void);
NSString *VEAgentBlendName (VEBlendMode mode);
BOOL VEAgentBlendFromName (NSString *name, VEBlendMode *mode);

NSArray<NSString *> *VEAgentKeyframeStyleNames (void);
NSString *VEAgentKeyframeStyleName (VEKeyframeStyle style);
BOOL VEAgentKeyframeStyleFromName (NSString *name, VEKeyframeStyle *style);

/* overlay, storyline, music, titles */
NSArray<NSString *> *VEAgentTrackKindNames (void);
NSString *VEAgentTrackKindName (VETrackKind kind);
BOOL VEAgentTrackKindFromName (NSString *name, VETrackKind *kind);

/* The properties that can have keyframes, as -[VEClip keyframeAnimations]
 * calls them, in the order to show them, and the track of one. */
NSArray<NSString *> *VEAgentKeyframeProperties (void);
VEKeyframes *VEAgentKeyframesOfClip (VEClip *clip, NSString *property);

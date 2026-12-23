/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentNames.h"

/* Each list is in the order of its enum, which starts at 0. */

static NSString *NameAt (NSArray<NSString *> *names, NSInteger index)
{
  if (index < 0 || index >= (NSInteger)[names count])
    [NSException raise: NSInvalidArgumentException
                format: @"There is no name for %ld in %@", (long)index, names];
  return names[index];
}

static BOOL IndexOf (NSArray<NSString *> *names, NSString *name,
                     NSInteger *index)
{
  NSUInteger found = [names indexOfObject: name];
  if (found == NSNotFound)
    return NO;
  *index = (NSInteger)found;
  return YES;
}

NSArray<NSString *> *VEAgentMotionNames (void)
{
  return @[ @"none", @"zoomIn", @"zoomOut", @"panLeft", @"panRight",
            @"panAndZoom" ];
}

NSString *VEAgentMotionName (VEAutoMotionPreset preset)
{
  return NameAt (VEAgentMotionNames (), preset);
}

BOOL VEAgentMotionFromName (NSString *name, VEAutoMotionPreset *preset)
{
  return IndexOf (VEAgentMotionNames (), name, (NSInteger *)preset);
}

NSArray<NSString *> *VEAgentBlendNames (void)
{
  return @[ @"normal", @"multiply", @"screen", @"overlay", @"softLight",
            @"hardLight", @"difference", @"exclusion" ];
}

NSString *VEAgentBlendName (VEBlendMode mode)
{
  return NameAt (VEAgentBlendNames (), mode);
}

BOOL VEAgentBlendFromName (NSString *name, VEBlendMode *mode)
{
  return IndexOf (VEAgentBlendNames (), name, (NSInteger *)mode);
}

NSArray<NSString *> *VEAgentKeyframeStyleNames (void)
{
  return @[ @"linear", @"smooth", @"hold" ];
}

NSString *VEAgentKeyframeStyleName (VEKeyframeStyle style)
{
  return NameAt (VEAgentKeyframeStyleNames (), style);
}

BOOL VEAgentKeyframeStyleFromName (NSString *name, VEKeyframeStyle *style)
{
  return IndexOf (VEAgentKeyframeStyleNames (), name, (NSInteger *)style);
}

NSArray<NSString *> *VEAgentTrackKindNames (void)
{
  return @[ @"overlay", @"storyline", @"music", @"titles" ];
}

NSString *VEAgentTrackKindName (VETrackKind kind)
{
  return NameAt (VEAgentTrackKindNames (), kind);
}

BOOL VEAgentTrackKindFromName (NSString *name, VETrackKind *kind)
{
  return IndexOf (VEAgentTrackKindNames (), name, (NSInteger *)kind);
}

NSArray<NSString *> *VEAgentKeyframeProperties (void)
{
  return @[ @"scale", @"positionX", @"positionY", @"rotation", @"opacity",
            @"volume" ];
}

VEKeyframes *VEAgentKeyframesOfClip (VEClip *clip, NSString *property)
{
  if (![VEAgentKeyframeProperties () containsObject: property])
    [NSException raise: NSInvalidArgumentException
                format: @"%@ has no keyframes", property];
  return [clip valueForKey: [property stringByAppendingString: @"Keyframes"]];
}

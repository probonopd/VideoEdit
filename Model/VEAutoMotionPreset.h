/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Automatic motion presets for still image clips (SPEC 22).
 * Each preset generates keyframed position/scale values that drive
 * the MLT affine filter when applied to an image clip. */
typedef NS_ENUM(NSInteger, VEAutoMotionPreset)
{
  VEAutoMotionPresetNone = 0,
  VEAutoMotionPresetSlowZoomIn,
  VEAutoMotionPresetSlowZoomOut,
  VEAutoMotionPresetPanLeft,
  VEAutoMotionPresetPanRight,
  VEAutoMotionPresetPanAndZoom
};

/* Human-readable title for each preset, used in UI popups. */
NSString *VEAutoMotionPresetGetTitle(VEAutoMotionPreset preset);

/* Whether the preset is "no motion" (used to clear motion from a clip). */
BOOL VEAutoMotionPresetIsNoOp(VEAutoMotionPreset preset);
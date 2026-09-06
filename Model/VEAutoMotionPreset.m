/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAutoMotionPreset.h"

NSString *VEAutoMotionPresetGetTitle(VEAutoMotionPreset preset)
{
  switch (preset)
    {
      case VEAutoMotionPresetNone:
        return @"None";
      case VEAutoMotionPresetSlowZoomIn:
        return @"Zoom In";
      case VEAutoMotionPresetSlowZoomOut:
        return @"Zoom Out";
      case VEAutoMotionPresetPanLeft:
        return @"Pan Left";
      case VEAutoMotionPresetPanRight:
        return @"Pan Right";
      case VEAutoMotionPresetPanAndZoom:
        return @"Pan and Zoom";
    }
  return @"Unknown";
}

BOOL VEAutoMotionPresetIsNoOp(VEAutoMotionPreset preset)
{
  return preset == VEAutoMotionPresetNone;
}
/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* ObjectTesting coverage for VEAutoMotionPreset: enum values, titles,
 * and no-op detection (SPEC 22). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Model/VEAutoMotionPreset.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- enum values are contiguous starting at 0 --- */
  PASS(VEAutoMotionPresetNone == 0, "VEAutoMotionPresetNone is 0");
  PASS(VEAutoMotionPresetSlowZoomIn == 1, "VEAutoMotionPresetSlowZoomIn is 1");
  PASS(VEAutoMotionPresetSlowZoomOut == 2, "VEAutoMotionPresetSlowZoomOut is 2");
  PASS(VEAutoMotionPresetPanLeft == 3, "VEAutoMotionPresetPanLeft is 3");
  PASS(VEAutoMotionPresetPanRight == 4, "VEAutoMotionPresetPanRight is 4");
  PASS(VEAutoMotionPresetPanAndZoom == 5, "VEAutoMotionPresetPanAndZoom is 5");

  /* --- titles are non-nil, non-empty strings --- */
  PASS([VEAutoMotionPresetGetTitle(VEAutoMotionPresetNone) isEqualToString: @"None"],
       "None title is 'None'");
  PASS([VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomIn) isEqualToString: @"Zoom In"],
       "Zoom In title is 'Zoom In'");
  PASS([VEAutoMotionPresetGetTitle(VEAutoMotionPresetSlowZoomOut) isEqualToString: @"Zoom Out"],
       "Zoom Out title is 'Zoom Out'");
  PASS([VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanLeft) isEqualToString: @"Pan Left"],
       "Pan Left title is 'Pan Left'");
  PASS([VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanRight) isEqualToString: @"Pan Right"],
       "Pan Right title is 'Pan Right'");
  PASS([VEAutoMotionPresetGetTitle(VEAutoMotionPresetPanAndZoom) isEqualToString: @"Pan and Zoom"],
       "Pan and Zoom title is 'Pan and Zoom'");

  /* --- no-op detection --- */
  PASS(VEAutoMotionPresetIsNoOp(VEAutoMotionPresetNone) == YES,
       "None is a no-op");
  PASS(VEAutoMotionPresetIsNoOp(VEAutoMotionPresetSlowZoomIn) == NO,
       "Zoom In is not a no-op");
  PASS(VEAutoMotionPresetIsNoOp(VEAutoMotionPresetSlowZoomOut) == NO,
       "Zoom Out is not a no-op");
  PASS(VEAutoMotionPresetIsNoOp(VEAutoMotionPresetPanLeft) == NO,
       "Pan Left is not a no-op");
  PASS(VEAutoMotionPresetIsNoOp(VEAutoMotionPresetPanRight) == NO,
       "Pan Right is not a no-op");
  PASS(VEAutoMotionPresetIsNoOp(VEAutoMotionPresetPanAndZoom) == NO,
       "Pan and Zoom is not a no-op");

  [arp release];
  return 0;
}

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ViewerController+Area.h"
#import "VEAreaPicker.h"
#import "VEViewerFrameView.h"

@implementation ViewerController (Area)

static VEViewerFrameView *PictureIn(NSView *view)
{
  if ([view isKindOfClass: [VEViewerFrameView class]])
    return (VEViewerFrameView *)view;
  for (NSView *part in [view subviews])
    {
      VEViewerFrameView *found = PictureIn(part);
      if (found != nil)
        return found;
    }
  return nil;
}

- (void)chooseAreaWithMessage:(NSString *)message
                   keepsShape:(BOOL)keepsShape
                   completion:(void (^)(NSRect area))completion
{
  [VEAreaPicker pickAreaOf: PictureIn([self view]) message: message
                keepsShape: keepsShape
                completion: completion];
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * GNUstep's GSToolTips creates a new X11 window via orderFront: each time
 * a tooltip fires.  Under the Eau theme this window creation hits a
 * corrupted XGServer screen context and crashes with SIGSEGV in
 * objc_msgSend_fpret.  Swizzle _timedOut: to a no-op so tooltips are
 * silently suppressed until the underlying X11 issue is fixed upstream.
 */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface GSToolTips : NSObject
- (void)_timedOut:(NSTimer *)timer;
@end

@implementation GSToolTips (VETipSuppression)

+ (void)load
{
  Class cls = NSClassFromString(@"GSToolTips");
  if (cls == nil)
    return;

  SEL origSel = @selector(_timedOut:);
  SEL newSel = @selector(_ve_noop_tipTimeout:);

  Method origMethod = class_getInstanceMethod(cls, origSel);
  Method newMethod = class_getInstanceMethod(self, newSel);

  if (origMethod == NULL || newMethod == NULL)
    return;

  method_exchangeImplementations(origMethod, newMethod);
}

- (void)_ve_noop_tipTimeout:(NSTimer *)timer
{
  (void)timer;
}

@end

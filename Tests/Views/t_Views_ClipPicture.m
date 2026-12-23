/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The picture at the beginning of a clip in the timeline stood on its head
 * and was squeezed into a square. Needs DISPLAY: the view is drawn. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VETimelineView.h"
#import "VETimelineLayout.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VEMediaAsset.h"

/* 160 x 80: red above, blue below. */
static void WritePicture(NSString *path)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithBitmapDataPlanes: NULL pixelsWide: 160 pixelsHigh: 80
               bitsPerSample: 8 samplesPerPixel: 3 hasAlpha: NO isPlanar: NO
              colorSpaceName: NSCalibratedRGBColorSpace
                 bytesPerRow: 0 bitsPerPixel: 0] autorelease];
  for (NSInteger y = 0; y < 80; y++)
    for (NSInteger x = 0; x < 160; x++)
      {
        unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow] + x * 3;
        p[0] = y < 40 ? 255 : 0;
        p[1] = 0;
        p[2] = y < 40 ? 0 : 255;
      }
  [[rep representationUsingType: NSPNGFileType properties: nil]
    writeToFile: path atomically: YES];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"clip-picture-%d.png",
              [[NSProcessInfo processInfo] processIdentifier]]];
  WritePicture(path);

  VEProject *project = [[VEProject new] autorelease];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.thumbnailPath = path;
  [project addAsset: asset];
  VEClip *clip = [VEClip clipWithAssetID: asset.uniqueID];
  clip.sourceOut = 8.0;
  [project.timeline appendClipsToMain: @[ clip ]];
  [clip release];

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 300)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: NO];
  VETimelineView *view =
    [[VETimelineView alloc] initWithFrame: NSMakeRect(0, 0, 800, 300)];
  [window setContentView: view];
  view.project = project;
  [view reloadData];
  [window orderFront: nil];
  [view display];
  [view lockFocus];
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithFocusedViewRect: [view bounds]] autorelease];
  [view unlockFocus];

  NSRect rect = [view.layout clipRectForClip: clip
                                     inTrack: [project.timeline mainTrack]];
  double scale = [rep pixelsWide] / NSWidth([view bounds]);
  NSInteger red = 0, blue = 0;
  double redY = 0, blueY = 0;
  NSInteger left = NSIntegerMax, right = 0, top = NSIntegerMax, bottom = 0;
  for (NSInteger y = NSMinY(rect) * scale; y < NSMaxY(rect) * scale; y++)
    for (NSInteger x = NSMinX(rect) * scale; x < NSMaxX(rect) * scale; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y]
          colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        BOOL isRed = [c redComponent] > 0.9 && [c blueComponent] < 0.1
                     && [c greenComponent] < 0.1;
        BOOL isBlue = [c blueComponent] > 0.9 && [c redComponent] < 0.1
                      && [c greenComponent] < 0.1;
        if (!isRed && !isBlue)
          continue;
        if (isRed)
          red++, redY += y;
        else
          blue++, blueY += y;
        left = MIN(left, x); right = MAX(right, x);
        top = MIN(top, y); bottom = MAX(bottom, y);
      }
  PASS(red > 50 && blue > 50, "the clip shows its picture (%d, %d)",
       (int)red, (int)blue);
  PASS(red > 0 && blue > 0 && redY / red < blueY / blue,
       "which stands upright");
  double aspect = (right - left + 1) / (double)(bottom - top + 1);
  PASS(fabs(aspect - 2.0) < 0.1, "and has its own proportions (%.2f)", aspect);

  [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
  [view release];
  [window release];
  [arp release];
  return 0;
}

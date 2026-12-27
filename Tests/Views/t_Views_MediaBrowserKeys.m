/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Media can be picked and used without a mouse (SPEC 41): the arrow keys
 * walk the browser from one file to the next, Return puts the chosen
 * media into the film and Delete takes it out of the project. Needs
 * DISPLAY: the view sits in a real window. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VEMediaBrowserView.h"
#import "VEMediaLibraryPane.h"
#import "VETimelineView.h"
#import "VEMediaAsset.h"

@interface VEMediaBrowserView (EmptyMessageAccess)
- (NSRect)emptyMessageRect;
@end

@interface BrowserKeyDelegate : NSObject <VEMediaBrowserViewDelegate>
{
@public
  NSUInteger adds;
  NSArray *removed;
  VEMediaAsset *renamed;
}
@end

@implementation BrowserKeyDelegate
- (void)mediaBrowserDidRequestAddToTimeline:(id)browser
{
  (void)browser;
  adds++;
}
- (void)mediaBrowser:(id)browser requestRenameOfAsset:(VEMediaAsset *)asset
{
  (void)browser;
  renamed = asset;
}
- (void)mediaBrowser:(id)browser requestRemovalOfAssets:(NSArray *)assets
{
  (void)browser;
  [removed release];
  removed = [assets copy];
}
@end

static NSEvent *keyEvent(NSView *view, unichar key, NSUInteger mods)
{
  NSString *characters = [NSString stringWithCharacters: &key length: 1];
  return [NSEvent keyEventWithType: NSKeyDown
                          location: NSZeroPoint
                     modifierFlags: mods
                         timestamp: 0
                      windowNumber: [[view window] windowNumber]
                           context: nil
                        characters: characters
       charactersIgnoringModifiers: characters
                         isARepeat: NO
                           keyCode: 0];
}

/* The sky is red and the ground is blue. */
static NSImage *landscape(void)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithBitmapDataPlanes: NULL pixelsWide: 160 pixelsHigh: 90
               bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
              colorSpaceName: NSDeviceRGBColorSpace
                 bytesPerRow: 640 bitsPerPixel: 32] autorelease];
  for (int i = 0; i < 160 * 90; i++)
    {
      BOOL sky = i < 160 * 45;
      unsigned char *pixel = [rep bitmapData] + i * 4;
      pixel[0] = sky ? 255 : 0;
      pixel[1] = 0;
      pixel[2] = sky ? 0 : 255;
      pixel[3] = 255;
    }
  NSImage *image =
    [[[NSImage alloc] initWithSize: NSMakeSize(160, 90)] autorelease];
  [image addRepresentation: rep];
  return image;
}

/* The first row of the view, from the top, that has the color in it. */
static NSInteger firstRow(NSView *view, BOOL red)
{
  [view display];
  [view lockFocus];
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithFocusedViewRect: [view bounds]] autorelease];
  [view unlockFocus];
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x += 4)
      {
        NSColor *color = [[rep colorAtX: x y: y]
          colorUsingColorSpaceName: NSDeviceRGBColorSpace];
        if ([color greenComponent] < 0.1
            && [color redComponent] > (red ? 0.9 : -1.0)
            && [color redComponent] < (red ? 2.0 : 0.1)
            && [color blueComponent] > (red ? -1.0 : 0.9)
            && [color blueComponent] < (red ? 0.1 : 2.0))
          return y;
      }
  return -1;
}

/* As much of a drag as the views ask for. */
@interface FakeDrag : NSObject
{
@public
  id source;
}
@end

@implementation FakeDrag
- (id)draggingSource
{
  return source;
}
- (NSPasteboard *)draggingPasteboard
{
  return [NSPasteboard pasteboardWithName: @"ve-test-drag"];
}
- (NSPoint)draggingLocation
{
  return NSMakePoint(10, 10);
}
@end

static NSString *selectedName(VEMediaBrowserView *browser)
{
  NSArray *selected = [browser selectedAssets];
  return [selected count] == 1 ? [[selected firstObject] name] : nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  NSMutableArray *assets = [NSMutableArray array];
  for (NSString *name in @[ @"a.mp4", @"b.mp4", @"c.mp4" ])
    {
      VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
      asset.name = name;
      asset.mediaType = VEMediaTypeVideo;
      asset.durationSeconds = 2.0;
      [assets addObject: asset];
    }

  NSWindow *window =
    [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 400)
                                styleMask: NSBorderlessWindowMask
                                  backing: NSBackingStoreBuffered
                                    defer: YES];
  VEMediaBrowserView *browser =
    [[VEMediaBrowserView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
  [window setContentView: browser];
  BrowserKeyDelegate *delegate = [[BrowserKeyDelegate new] autorelease];
  browser.delegate = delegate;
  [browser setAssets: assets];

  [browser keyDown: keyEvent(browser, NSRightArrowFunctionKey, 0)];
  PASS_EQUAL(selectedName(browser), @"a.mp4",
             "with nothing chosen, an arrow chooses the first file");
  [browser keyDown: keyEvent(browser, NSRightArrowFunctionKey, 0)];
  PASS_EQUAL(selectedName(browser), @"b.mp4", "the next arrow the next one");
  [browser keyDown: keyEvent(browser, NSLeftArrowFunctionKey, 0)];
  PASS_EQUAL(selectedName(browser), @"a.mp4", "and back");
  [browser keyDown: keyEvent(browser, NSLeftArrowFunctionKey, 0)];
  PASS_EQUAL(selectedName(browser), @"a.mp4", "the first stays the first");
  [browser keyDown: keyEvent(browser, NSEndFunctionKey, 0)];
  PASS_EQUAL(selectedName(browser), @"c.mp4", "End goes to the last");
  [browser keyDown: keyEvent(browser, NSHomeFunctionKey, 0)];
  PASS_EQUAL(selectedName(browser), @"a.mp4", "Home to the first");

  [browser keyDown: keyEvent(browser, NSRightArrowFunctionKey,
                             NSShiftKeyMask)];
  PASS([[browser selectedAssets] count] == 2,
       "with shift the choice grows instead of moving");

  [browser keyDown: keyEvent(browser, NSF2FunctionKey, 0)];
  PASS(delegate->renamed == nil,
       "F2 renames nothing while several files are chosen");
  [browser keyDown: keyEvent(browser, NSHomeFunctionKey, 0)];
  [browser keyDown: keyEvent(browser, NSF2FunctionKey, 0)];
  PASS_EQUAL([delegate->renamed name], @"a.mp4",
             "and asks to rename the one that is chosen");
  [browser keyDown: keyEvent(browser, NSRightArrowFunctionKey,
                             NSShiftKeyMask)];

  [browser keyDown: keyEvent(browser, '\r', 0)];
  PASS(delegate->adds == 1, "Return puts the chosen media into the film");

  [browser keyDown: keyEvent(browser, 0x7F, 0)];
  PASS([delegate->removed count] == 2,
       "Delete asks to take the chosen media out of the project");

  /* What a right click offers, for a file and beside the files. */
  {
    NSPoint onFile = [browser convertPoint: NSMakePoint(40, 80) toView: nil];
    NSPoint beside = [browser convertPoint: NSMakePoint(40, 380) toView: nil];
    NSEvent *click[2];
    for (int i = 0; i < 2; i++)
      click[i] = [NSEvent mouseEventWithType: NSRightMouseDown
                                    location: i == 0 ? onFile : beside
                               modifierFlags: 0
                                   timestamp: 0
                                windowNumber: [window windowNumber]
                                     context: nil
                                 eventNumber: 0
                                  clickCount: 1
                                    pressure: 1.0];
    [browser keyDown: keyEvent(browser, NSEndFunctionKey, 0)];
    NSMenu *menu = [browser menuForEvent: click[0]];
    PASS_EQUAL(selectedName(browser), @"a.mp4",
               "a right click chooses the file under it");
    PASS([menu numberOfItems] == 6
         && [[menu itemAtIndex: 0] action] == @selector(addAction:)
         && [[menu itemAtIndex: 2] isEnabled],
         "and offers what can be done with it");
    menu = [browser menuForEvent: click[1]];
    PASS([menu numberOfItems] == 1
         && [[menu itemAtIndex: 0] action] == @selector(importMedia:),
         "beside the files it offers to import some");
  }

  /* An empty browser too narrow for its hint on one line wraps it inside
   * the margins instead of letting it run out at both ends (German does
   * that at the browser's usual width). */
  {
    VEMediaBrowserView *empty =
      [[VEMediaBrowserView alloc] initWithFrame: NSMakeRect(0, 0, 150, 500)];
    NSRect hint = [empty emptyMessageRect];
    PASS(NSMinX(hint) >= 8.0 && NSMaxX(hint) <= 142.0,
         "the empty browser's hint stays inside the margins (%.1f..%.1f)",
         NSMinX(hint), NSMaxX(hint));
    PASS(NSHeight(hint) > 20.0,
         "and wraps onto a second line (%.1f high)", NSHeight(hint));
    [empty release];
  }

  /* --- a library that is higher than its pane --- */
  {
    NSMutableArray *many = [NSMutableArray array];
    for (NSUInteger i = 0; i < 9; i++)
      {
        VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
        asset.name = [NSString stringWithFormat: @"Shot %lu", i + 1];
        asset.mediaType = VEMediaTypeVideo;
        [many addObject: asset];
      }
    VEMediaBrowserView *library = [[[VEMediaBrowserView alloc]
      initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    VEMediaLibraryPane *pane = [[[VEMediaLibraryPane alloc]
      initWithBrowser: library
                frame: NSMakeRect(0, 0, 250, 400)] autorelease];
    [library setAssets: many];
    NSRect seen = [[pane.scrollView contentView] documentVisibleRect];
    PASS(NSHeight([library frame]) > NSHeight(seen),
         "nine files are higher than the pane (%.0f of %.0f)",
         NSHeight([library frame]), NSHeight(seen));
    [library selectAssets: @[ [many lastObject] ]];
    seen = [[pane.scrollView contentView] documentVisibleRect];
    PASS(NSMinY(seen) > 0.0,
         "choosing the last one scrolls to it (%.0f)", NSMinY(seen));
    PASS([[library searchField] superview] == [library barView]
         && NSMinY([pane.scrollView frame])
            == NSHeight([[library barView] frame]),
         "the search field stays above them");
    CGFloat before = NSMinY([pane.scrollView frame]);
    [library showActivity: @"Importing" fraction: 0.5];
    PASS(NSMinY([pane.scrollView frame]) > before,
         "and running work makes room for itself");
    [library showActivity: nil fraction: 0.0];
    [pane setFrameSize: NSMakeSize(700, 400)];
    PASS(NSWidth([library frame]) <= 700.0
         && NSHeight([library frame])
            == NSHeight([[pane.scrollView contentView] bounds]),
         "a wide pane shows more beside each other (%.0fx%.0f)",
         NSWidth([library frame]), NSHeight([library frame]));
  }

  /* --- dragging --- */
  FakeDrag *drag = [[FakeDrag new] autorelease];
  [[drag draggingPasteboard] declareTypes: @[ NSFilenamesPboardType ]
                                    owner: nil];
  PASS([browser draggingEntered: (id)drag] == NSDragOperationCopy,
       "files from elsewhere can be dropped on the library");
  drag->source = browser;
  PASS([browser draggingEntered: (id)drag] == NSDragOperationNone
       && [browser draggingUpdated: (id)drag] == NSDragOperationNone,
       "what was dragged out of it is not imported again");
  /* --- a picture is the right way up --- */
  for (VEMediaAsset *asset in assets)
    [[browser valueForKey: @"thumbnailCache"] setObject: landscape()
                                                 forKey: asset.uniqueID];
  [window orderFront: nil];
  NSInteger sky = firstRow(browser, YES), ground = firstRow(browser, NO);
  PASS(sky >= 0 && sky < ground,
       "the sky of a picture is above its ground (rows %ld and %ld)",
       (long)sky, (long)ground);

  VETimelineView *timelineView = [[[VETimelineView alloc]
    initWithFrame: NSMakeRect(0, 0, 600, 200)] autorelease];
  PASS([[timelineView registeredDraggedTypes]
         containsObject: VEMediaBrowserAssetsPasteboardType],
       "the timeline takes media from the library");

  [browser release];
  [window release];
  [arp release];
  return 0;
}

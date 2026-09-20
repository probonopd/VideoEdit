/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Whenever no clip is selected the inspector shows the project settings:
 * as soon as it gets its document at startup, and again when a clip
 * selection is cleared. Needs DISPLAY: the rows are real AppKit views. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "InspectorController.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VEClip.h"
#import "VETrack.h"
#import "VEKeyframes.h"
#import "VECommandStack.h"
#import "VEProjectSettings.h"
#import "VEProxyManager.h"
#import "VERecoveryStore.h"

static BOOL showsGroup(InspectorController *inspector, NSString *title)
{
  NSView *rows = [(NSScrollView *)[inspector panel] documentView];
  for (NSView *row in [rows subviews])
    {
      if ([row isKindOfClass: [NSTextField class]]
          && [[(NSTextField *)row stringValue] isEqualToString: title])
        return YES;
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  InspectorController *inspector = [InspectorController new];
  VideoDocument *document = [VideoDocument new];
  PASS(!showsGroup(inspector, @"Project"),
       "no project settings without a document");

  inspector.document = document;
  PASS(showsGroup(inspector, @"Project"),
       "project settings show as soon as the inspector has its document");

  VEClip *clip = [VEClip clipWithAssetID: @"asset"];
  clip.sourceOut = 2.0;
  [document.project.timeline appendClipsToMain: @[ clip ]];
  [inspector showForClip: clip];
  PASS(showsGroup(inspector, @"Clip") && !showsGroup(inspector, @"Project"),
       "a selected clip replaces them");

  [inspector clearSelection];
  PASS(showsGroup(inspector, @"Project"),
       "clearing the selection brings them back");

  /* --- an overlay clip can be placed, sized and turned, undoably --- */
  VEClip *overlay = [VEClip clipWithAssetID: @"asset"];
  overlay.sourceOut = 2.0;
  [[document.project.timeline trackForKind: VETrackKindOverlay]
    addClip: overlay];
  [overlay release];
  [inspector showForClip: overlay];
  PASS(showsGroup(inspector, @"Positioning"),
       "an overlay clip can be positioned");

  NSSlider *scale = [inspector valueForKey: @"scaleSlider"];
  NSSlider *rotation = [inspector valueForKey: @"rotationSlider"];
  PASS(scale != nil && rotation != nil,
       "with a size and a rotation of its own");

  [scale setDoubleValue: 0.5];
  [inspector sliderChanged: scale];
  PASS([overlay.scaleKeyframes valueAtTime: 0] == 0.5,
       "the slider scales the clip");
  [document.commandStack undo];
  PASS(overlay.scaleKeyframes.isEmpty, "and scaling can be undone");

  [rotation setDoubleValue: 90.0];
  [inspector sliderChanged: rotation];
  PASS([overlay.rotationKeyframes valueAtTime: 0] == 90.0,
       "the slider turns the clip");
  [document.commandStack undo];
  PASS(overlay.rotationKeyframes.isEmpty, "and turning can be undone");

  /* --- project settings offer the proxy choice and count as an edit --- */
  VERecoveryStore *store = [[VERecoveryStore alloc] initWithDirectory:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-inspector-%d", (int)getpid()]]];
  document.recoveryStore = store;
  [store release];
  [inspector clearSelection];
  NSPopUpButton *proxy = [inspector valueForKey: @"proxyModePopup"];
  PASS(proxy != nil && [proxy numberOfItems] == 3,
       "the project settings offer automatic, never and ask");
  [proxy selectItemAtIndex: 1];
  [inspector proxyModeChanged: proxy];
  PASS(document.project.settings.proxyMode == VEProxyModeNever,
       "choosing one changes the project");
  PASS([document isDocumentEdited],
       "and counts as an unsaved change");

  [inspector showForClip: clip];
  PASS_RUNS([inspector release],
            "an inspector showing a clip is released without a crash");
  PASS_RUNS([document release],
            "a closed document tears its engine down without raising");
  [[NSFileManager defaultManager] removeItemAtPath:
    [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"ve-inspector-%d", (int)getpid()]]
                                             error: NULL];
  [arp release];
  return 0;
}

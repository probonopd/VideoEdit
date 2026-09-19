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

  /* The inspector is leaked on purpose: its -dealloc releases controls
   * it already released after adding them, and the app never tears one
   * down yet (documents stay alive after their window closes). */
  PASS_RUNS([document release],
            "a closed document tears its engine down without raising");
  [arp release];
  return 0;
}

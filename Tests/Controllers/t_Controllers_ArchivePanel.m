/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Packing a large film takes a while: the window shows how far it is, the
 * application goes on working, and Cancel leaves nothing behind. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "VEArchivePanel.h"
#import "VEMediaAsset.h"
#import "VEProject.h"
#include <unistd.h>

static const unsigned long long kFilmBytes = 1500000000ULL;

static id find(NSView *view, Class class, NSString *title)
{
  if ([view isKindOfClass: class]
      && (title == nil || [[(id)view title] isEqualToString: title]))
    return view;
  for (NSView *child in [view subviews])
    {
      id found = find(child, class, title);
      if (found != nil)
        return found;
    }
  return nil;
}

static BOOL shows(NSView *view, NSString *text)
{
  if ([view isKindOfClass: [NSTextField class]]
      && [[(NSTextField *)view stringValue] rangeOfString: text].location
           != NSNotFound)
    return YES;
  for (NSView *child in [view subviews])
    if (shows(child, text))
      return YES;
  return NO;
}

static NSArray *filesIn(NSString *folder)
{
  return [[NSFileManager defaultManager] contentsOfDirectoryAtPath: folder
                                                             error: NULL];
}

/* Returns the longest time the interface could not do anything. */
static double run(BOOL (^until)(void))
{
  double longest = 0.0;
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 90.0];
  while (!until() && [deadline timeIntervalSinceNow] > 0.0)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSDate *before = [NSDate date];
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
      longest = MAX(longest, -[before timeIntervalSinceNow]);
      [pool release];
    }
  return longest;
}

/* What the file manager was asked to show. */
static NSString *shownFile = nil;
static NSString *shownFolder = nil;

static BOOL NoteShown(id self, SEL _cmd, NSString *file, NSString *folder)
{
  [shownFile release];
  shownFile = [file copy];
  [shownFolder release];
  shownFolder = [folder copy];
  return YES;
}

static void NoteWhatIsShown(void)
{
  method_setImplementation(class_getInstanceMethod([NSWorkspace class],
    @selector(selectFile:inFileViewerRootedAtPath:)), (IMP)NoteShown);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-archiving-%d", (int)getpid()]];
  NSString *out = [base stringByAppendingPathComponent: @"out"];
  [fm createDirectoryAtPath: out withIntermediateDirectories: YES
                 attributes: nil error: NULL];

  /* A hole, so that only the archive needs the room. */
  NSString *film = [base stringByAppendingPathComponent: @"film.mp4"];
  [fm createFileAtPath: film contents: nil attributes: nil];
  NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath: film];
  [handle truncateFileAtOffset: kFilmBytes];
  [handle closeFile];
  VEProject *project = [[VEProject new] autorelease];
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.name = @"film.mp4";
  asset.fileURL = [NSURL fileURLWithPath: film];
  [project addAsset: asset];
  NSURL *projectURL = [NSURL fileURLWithPath:
    [base stringByAppendingPathComponent: @"Holiday.veproject"]];
  NSURL *archive = [NSURL fileURLWithPath:
    [out stringByAppendingPathComponent: @"Holiday.zip"]];

  /* --- Cancel --- */
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  VEArchivePanel *panel = [[VEArchivePanel archiveProject: project
    projectURL: projectURL archiveURL: archive] retain];
  NSView *content = [panel.window contentView];
  NSProgressIndicator *bar = find(content, [NSProgressIndicator class], nil);
  PASS([panel.window isVisible] && [bar doubleValue] == 0.0
       && [find(content, [NSButton class], @"Show in Folder") isEnabled] == NO,
       "a window shows the start");
  double longest = run(^BOOL { return [bar doubleValue] > 0.05; });
  PASS([bar doubleValue] > 0.05 && [bar doubleValue] < 1.0
       && shows(content, @"of 1.5 GB"), "and how far it is (%g)",
       [bar doubleValue]);
  PASS(longest < 0.2, "without holding up the interface (%g s)", longest);
  PASS(![fm fileExistsAtPath: [archive path]],
       "an unfinished archive does not have the name of one");
  [find(content, [NSButton class], @"Cancel") performClick: nil];
  PASS([panel.window isVisible] && shows(content, @"Stopping"),
       "Cancel says that it stops");
  run(^BOOL { return ![panel.window isVisible]; });
  PASS(![panel.window isVisible] && !panel.isArchiving,
       "then the window goes");
  PASS([filesIn(out) count] == 0, "and nothing is left of the archive");
  [pool release];
  PASS([panel retainCount] == 1, "nor of the panel");
  [panel release];

  /* --- the application ends --- */
  panel = [VEArchivePanel archiveProject: project projectURL: projectURL
                              archiveURL: archive];
  run(^BOOL { return [filesIn(out) count] > 0; });
  PASS([filesIn(out) count] == 1, "while packing there is a hidden folder");
  [[NSNotificationCenter defaultCenter]
    postNotificationName: NSApplicationWillTerminateNotification
                  object: NSApp];
  PASS([filesIn(out) count] == 0, "but not after the application has ended");
  run(^BOOL { return !panel.isArchiving; });

  /* --- to the end --- */
  [[NSFileHandle fileHandleForWritingAtPath: film] truncateFileAtOffset: 5000];
  panel = [[VEArchivePanel archiveProject: project projectURL: projectURL
                               archiveURL: archive] retain];
  content = [panel.window contentView];
  run(^BOOL { return !panel.isArchiving; });
  NSButton *close = find(content, [NSButton class], @"Close");
  PASS([panel.window isVisible] && [fm fileExistsAtPath: [archive path]]
       && shows(content, @"The project was archived"),
       "the same window says that it is done");
  PASS([close isEnabled] && [[close keyEquivalent] isEqual: @"\r"]
       && [find(content, [NSButton class], @"Show in Folder") isEnabled],
       "and shows where the archive is");
  NoteWhatIsShown();
  [find(content, [NSButton class], @"Show in Folder") performClick: nil];
  PASS_EQUAL(shownFile, [archive path], "which it selects");
  PASS_EQUAL(shownFolder, out, "in its folder");
  [close performClick: nil];
  PASS(![panel.window isVisible], "Close closes it");
  [panel release];

  [fm removeItemAtPath: base error: NULL];
  [arp release];
  return 0;
}

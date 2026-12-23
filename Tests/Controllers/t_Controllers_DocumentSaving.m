/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A save that fails tells the user why, leaves the saved project as it was
 * and the changes unsaved; the same goes for the safety copy. A limit on
 * the size of files stands for the full disk. Pressing Save again while the
 * save panel is up does not open a second one. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "Testing.h"
#import "VideoDocument.h"
#import "VEProject.h"
#import "VEErrorPanel.h"
#import "VERecoveryStore.h"

#include <signal.h>
#include <sys/resource.h>
#include <unistd.h>

static NSMutableArray<NSString *> *messages;

/* In the place of the panels, which would wait for a click. */
static void NoteError(id self, SEL _cmd, NSError *error)
{
  [messages addObject: [error localizedDescription] ?: @""];
}

static void NoteMessage(id self, SEL _cmd, NSString *message, NSString *text,
                        NSString *detail)
{
  [messages addObject: [NSString stringWithFormat: @"%@ %@", message, text]];
}

static void RunFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void SetSizeLimit(BOOL limited)
{
  static struct rlimit usual;
  struct rlimit limit;
  if (limited)
    {
      signal(SIGXFSZ, SIG_IGN);
      getrlimit(RLIMIT_FSIZE, &usual);
      limit = usual;
      limit.rlim_cur = 200000;
      setrlimit(RLIMIT_FSIZE, &limit);
    }
  else
    setrlimit(RLIMIT_FSIZE, &usual);
}

/* Save is pressed again while its panel is up. */
@interface ImpatientDocument : VideoDocument
{
@public
  int panels;
}
@end

@implementation ImpatientDocument
- (NSInteger)runModalSavePanel:(NSSavePanel *)panel
             withAccessoryView:(NSView *)view
{
  panels++;
  if (panels < 3)
    [self saveDocument: nil];
  return NSCancelButton;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  messages = [NSMutableArray new];
  Class meta = object_getClass([VEErrorPanel class]);
  class_replaceMethod(meta, @selector(presentError:), (IMP)NoteError, "v@:@");
  class_replaceMethod(meta, @selector(presentMessage:explanation:detail:),
                      (IMP)NoteMessage, "v@:@@@");

  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-docsaving-%d", (int)getpid()]];
  NSString *folder = [base stringByAppendingPathComponent: @"films"];
  [fm createDirectoryAtPath: folder withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  NSString *path = [folder stringByAppendingPathComponent: @"film.veproject"];
  NSURL *url = [NSURL fileURLWithPath: path];
  VEProject *initial = [[[VEProject alloc] init] autorelease];
  [initial writeToURL: url error: NULL];
  NSData *before = [NSData dataWithContentsOfFile: path];

  NSDocumentController *dc = [NSDocumentController sharedDocumentController];
  VideoDocument *document =
    [dc openDocumentWithContentsOfURL: url display: YES error: NULL];
  document.recoveryStore = [[[VERecoveryStore alloc] initWithDirectory:
    [base stringByAppendingPathComponent: @"Recovery"]] autorelease];
  document.project.metadata.notes =
    [@"" stringByPaddingToLength: 3000000 withString: @"note "
                 startingAtIndex: 0];
  [document setDirty: YES];

  SetSizeLimit(YES);
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 60.0];
  PASS_RUNS(while ([messages count] == 0 && [limit timeIntervalSinceNow] > 0)
              RunFor(0.2),
            "a safety copy that cannot be written does not end "
            "the application");
  PASS([messages count] == 1, "but is reported (%lu)",
       (unsigned long)[messages count]);
  [document setDirty: YES];
  RunFor(3.0);
  PASS([messages count] == 1, "once, not after every edit");
  [messages removeAllObjects];

  PASS_RUNS([document saveDocument: nil],
            "a save that fails does not end the application");
  RunFor(0.2);
  SetSizeLimit(NO);
  PASS([messages count] == 1 && [messages[0] length] > 0,
       "and is reported (%s)", [[messages lastObject] UTF8String]);
  PASS([[NSData dataWithContentsOfFile: path] isEqual: before],
       "the saved project is still there");
  PASS([[fm contentsOfDirectoryAtPath: folder error: NULL] count] == 1,
       "with nothing beside it");
  PASS([document isDocumentEdited], "the changes still count as unsaved");

  [document saveDocument: nil];
  PASS(![document isDocumentEdited]
         && [[NSData dataWithContentsOfFile: path] length] > 3000000,
       "with room again they are saved");
  PASS([[fm contentsOfDirectoryAtPath: folder error: NULL] count] == 1,
       "and nothing is left beside the project");
  [document close];

  ImpatientDocument *impatient = [[ImpatientDocument alloc] init];
  [impatient setFileType: VEProjectFileType];
  [impatient saveDocument: nil];
  PASS(impatient->panels == 1, "there is one save panel at a time (%d)",
       impatient->panels);
  [impatient saveDocument: nil];
  PASS(impatient->panels == 2, "and a new one after it was closed (%d)",
       impatient->panels);
  [impatient release];

  [fm removeItemAtPath: base error: NULL];
  [messages release];
  [arp release];
  return 0;
}

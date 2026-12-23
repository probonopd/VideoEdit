/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The window in which a film is sent to YouTube. What it must never do is
 * decide for the user: a video is private unless they choose otherwise,
 * whether it is made for children has no preset and must be answered,
 * Public asks once more and names the channel, and nothing leaves before
 * the click on Upload. Against standin.py on 127.0.0.1; the real service
 * is never contacted. Needs DISPLAY. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "VEProject.h"
#import "VETimeline.h"
#import "VETimelineMarker.h"
#import "VEUploadCoordinator.h"
#import "VEUploadPanel.h"
#import "VEUploadPreferences.h"
#import "VEUploadProgressPanel.h"
#import "VEHelpPanel.h"
#import "VEDialogLayout.h"
#import "VEUploadTestServer.h"

static VEUploadTestServer *server;

static NSUInteger Count(NSString *key)
{
  return [[[server state] objectForKey: key] unsignedIntegerValue];
}

static NSUInteger ControlsWithoutToolTip(NSView *view)
{
  NSUInteger count = 0;
  if ([view isKindOfClass: [NSControl class]]
      && ![view isKindOfClass: [NSScroller class]]
      && ([(NSControl *)view action] != NULL
          || ([view isKindOfClass: [NSTextField class]]
              && [(NSTextField *)view isEditable]))
      && [[view toolTip] length] == 0)
    {
      NSLog(@"no tooltip: %@", view);
      count++;
    }
  for (NSView *sub in [view subviews])
    count += ControlsWithoutToolTip(sub);
  return count;
}

static NSString *TextOf(NSView *view)
{
  NSMutableString *text = [NSMutableString string];
  if ([view isKindOfClass: [NSTextField class]])
    [text appendFormat: @"%@\n", [(NSTextField *)view stringValue]];
  for (NSView *sub in [view subviews])
    [text appendString: TextOf(sub)];
  return text;
}

/* Answers the question that Upload asks before a public video. */
@interface Answerer : NSObject
{
@public
  NSString *asked;
  NSInteger answer;
}
@end

@implementation Answerer
- (void)answerQuestion
{
  NSWindow *window = [NSApp modalWindow];
  if (window == nil)
    return;
  [asked release];
  asked = [TextOf([window contentView]) copy];
  [NSApp stopModalWithCode: answer];
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
                                       location: NSZeroPoint
                                  modifierFlags: 0
                                      timestamp: 0
                                   windowNumber: 0
                                        context: nil
                                        subtype: 0
                                          data1: 0
                                          data2: 0]
           atStart: NO];
}
- (void)arm
{
  [asked release];
  asked = nil;
  [self performSelector: @selector(answerQuestion)
             withObject: nil
             afterDelay: 0.5
                inModes: @[ NSModalPanelRunLoopMode ]];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [NSApplication sharedApplication];
  START_SET("The upload window")
  server = [VEUploadTestServer startedServer];
  VEUploadStore *store = VEUploadTestStore();
  VEUploadCoordinator *coordinator = [VEUploadCoordinator sharedCoordinator];
  [coordinator useEndpoints: server.endpoints store: store];

  VEUploadTestSetClient(nil);
  NSError *reason = [coordinator reasonAgainstUploading];
  PASS([reason code] == VEUploadErrorNoClientID
         && [[reason localizedRecoverySuggestion]
              rangeOfString: @"Preferences"].location != NSNotFound,
       "without a client ID a sentence says what is missing and where it goes");
  VEUploadTestSetClient(@"1234-standin.apps.googleusercontent.com");
  PASS([coordinator reasonAgainstUploading] == nil,
       "with one the window can open");

  VEProject *project = [[[VEProject alloc] init] autorelease];
  NSString *film = VEUploadTestFilm([store pathOfFileNamed: @""], 700 * 1024);
  VEUploadPanel *panel = [VEUploadPanel sharedPanel];
  [panel showForProject: project
                 engine: nil
                   name: @"Holiday"
               playhead: 0.0
                   file: film];
  PASS([[panel window] isVisible], "it opens");
  PASS([[panel.titleField stringValue] isEqual: @"Holiday"],
       "the title starts as the name of the film");
  PASS([[panel.visibilityPopup selectedItem] tag] == VEUploadVisibilityPrivate,
       "Private is the preset");
  PASS([panel.kidsYes state] == NSOffState && [panel.kidsNo state] == NSOffState
         && [panel metadata].madeForKids == nil,
       "whether it is made for children has no preset");
  PASS([panel.thumbnailCheckbox state] == NSOffState
         && [panel.captionsCheckbox state] == NSOffState
         && ![panel.captionsCheckbox isEnabled],
       "thumbnail and captions are not sent unasked, and captions need subtitles");
  PASS(ControlsWithoutToolTip([[panel window] contentView]) == 0,
       "every control explains itself");
  NSString *all = TextOf([[panel window] contentView]);
  PASS([all rangeOfString: @"YouTube Terms of Service"].location != NSNotFound,
       "the terms are named before the upload");
  PASS(![panel.chaptersButton isEnabled], "a film without markers has no chapters");

  reason = [panel reasonAgainstUpload];
  PASS([[reason localizedRecoverySuggestion]
         rangeOfString: @"made for children"].location != NSNotFound,
       "Upload asks for the decision about children first");
  [panel.kidsNo performClick: nil];
  PASS([[panel metadata].madeForKids isEqual: @NO]
         && [panel.kidsYes state] == NSOffState, "No can be chosen");
  [panel.kidsYes performClick: nil];
  PASS([[panel metadata].madeForKids isEqual: @YES]
         && [panel.kidsNo state] == NSOffState, "and Yes instead");
  [panel.kidsNo performClick: nil];

  reason = [panel reasonAgainstUpload];
  PASS([reason code] == VEUploadErrorNotSignedIn,
       "then it asks to sign in");
  NSError *problem = VEUploadTestSignIn(coordinator.account, nil);
  PASS(problem == nil && [[panel.accountLabel stringValue]
         isEqual: [coordinator.account channelTitle]]
         && [[coordinator.account channelTitle] length] > 0,
       "after signing in the window shows the channel");

  [panel.titleField setStringValue:
    [@"" stringByPaddingToLength: 103 withString: @"x" startingAtIndex: 0]];
  reason = [panel reasonAgainstUpload];
  PASS([[reason localizedRecoverySuggestion]
         rangeOfString: @"Shorten it by 3"].location != NSNotFound,
       "a title that is too long is refused with what to change");
  [panel.titleField setStringValue: @"Holiday <3"];
  PASS([panel reasonAgainstUpload] != nil, "and one with < as well");
  [panel.titleField setStringValue: @"Holiday"];
  PASS([panel reasonAgainstUpload] == nil, "a good one can go");

  /* Public: asked once more, with the channel; Cancel sends nothing. */
  Answerer *answerer = [[[Answerer alloc] init] autorelease];
  NSUInteger inits = Count(@"inits");
  [panel.visibilityPopup selectItemAtIndex: VEUploadVisibilityPublic];
  answerer->answer = NSAlertFirstButtonReturn;
  [answerer arm];
  [panel upload: nil];
  NSString *channel = [coordinator.account channelTitle];
  PASS(answerer->asked != nil
         && [answerer->asked rangeOfString: channel].location != NSNotFound
         && [answerer->asked rangeOfString: @"Holiday"].location != NSNotFound,
       "Public asks once more and names the film and the channel");
  VEUploadTestWait(0.5, ^BOOL { return NO; });
  PASS(Count(@"inits") == inits && [[panel window] isVisible]
         && ![coordinator isBusy],
       "the first button of that question publishes nothing");

  /* Private goes without a question. */
  [panel.visibilityPopup selectItemAtIndex: VEUploadVisibilityPrivate];
  [[panel.descriptionView textStorage] replaceCharactersInRange:
    NSMakeRange(0, 0) withString: @"Two weeks by the sea"];
  [panel.tagsField setStringValue: @"sea, holiday"];
  [panel upload: nil];
  PASS(![[panel window] isVisible] && [[coordinator progressWindow] isVisible],
       "Upload closes the window and shows the progress");
  BOOL done = VEUploadTestWait(60.0, ^BOOL { return ![coordinator isBusy]; });
  NSDictionary *state = [server state];
  NSDictionary *session = [[[state objectForKey: @"sessions"] allValues]
    lastObject];
  NSDictionary *snippet = [[session objectForKey: @"video"]
    objectForKey: @"snippet"];
  NSDictionary *status = [[session objectForKey: @"video"]
    objectForKey: @"status"];
  PASS(done && Count(@"inits") == inits + 1, "the film is uploaded, once");
  PASS([[snippet objectForKey: @"title"] isEqual: @"Holiday"]
         && [[snippet objectForKey: @"description"]
              isEqual: @"Two weeks by the sea"]
         && [[snippet objectForKey: @"tags"] count] == 2,
       "with what the window said");
  PASS([[status objectForKey: @"privacyStatus"] isEqual: @"private"]
         && [[status objectForKey: @"selfDeclaredMadeForKids"] isEqual: @NO],
       "private and not made for children");
  NSString *shown = TextOf([[coordinator progressWindow] contentView]);
  PASS([shown rangeOfString: @"/watch/video"].location != NSNotFound
         && [shown rangeOfString: @"is on YouTube"].location != NSNotFound
         && [shown rangeOfString: @"private"].location != NSNotFound,
       "at the end the window shows the link and who can see the video");
  PASS([[NSFileManager defaultManager] fileExistsAtPath: film],
       "a film that the user exported is not removed");
  [coordinator performSelector: @selector(copyLink:) withObject: nil];
  PASS([[[NSPasteboard generalPasteboard] stringForType: NSStringPboardType]
         rangeOfString: @"/watch/video"].location != NSNotFound,
       "Copy Link puts it on the pasteboard");
  [coordinator performSelector: @selector(cancelOrClose:) withObject: nil];
  PASS(![[coordinator progressWindow] isVisible], "Close closes it");

  /* Chapters from the named markers. */
  VEProject *marked = [[[VEProject alloc] init] autorelease];
  [marked.timeline addMarker: [VETimelineMarker markerWithTime: 20.0
    label: @"The beach" color: nil]];
  [marked.timeline addMarker: [VETimelineMarker markerWithTime: 45.0
    label: @"The storm" color: nil]];
  [panel showForProject: marked engine: nil name: @"Sea" playhead: 0.0
                   file: film];
  PASS([[panel.visibilityPopup selectedItem] tag] == VEUploadVisibilityPrivate
         && [panel metadata].madeForKids == nil
         && [[panel.descriptionView string] length] == 0,
       "the next film starts from the presets again, nothing is taken over");
  NSString *why = nil;
  NSString *lines = [panel chapterLines: &why];
  if (lines == nil)
    {
      /* A project without clips has no length; the rule is tested in
       * t_Upload_Rules. */
      PASS([why length] > 0 && ![panel.chaptersButton isEnabled],
           "chapters that YouTube would not show are not offered, with the reason");
    }
  else
    {
      [panel insertChapters: nil];
      PASS([[panel.descriptionView string] rangeOfString: @"0:00"].location
             != NSNotFound
             && [[panel.descriptionView string]
                  rangeOfString: @"The storm"].location != NSNotFound,
           "Insert Chapters writes them into the description to be seen");
    }
  [panel cancel: nil];
  PASS(![[panel window] isVisible] && Count(@"inits") == inits + 1,
       "Cancel sends nothing");

  /* Preferences and the guide. */
  NSWindow *window = [[[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, 500, 300)
              styleMask: NSTitledWindowMask
                backing: NSBackingStoreBuffered
                  defer: YES] autorelease];
  VEDialogLayout *layout = [[[VEDialogLayout alloc]
    initWithView: [window contentView] left: 20 labelWidth: 150] autorelease];
  VEUploadPreferences *preferences = [VEUploadPreferences sharedPreferences];
  [preferences addRowsToLayout: layout];
  PASS(ControlsWithoutToolTip([window contentView]) == 0,
       "the client ID field and its buttons explain themselves");
  NSString *json = [store pathOfFileNamed: @"client_secret.json"];
  [@"{\"installed\":{\"client_id\":\"77-abc.apps.googleusercontent.com\","
    @"\"client_secret\":\"standin-secret\"}}"
    writeToFile: json atomically: YES encoding: NSUTF8StringEncoding
          error: NULL];
  VEUploadTestSetClient(nil);
  NSError *fileError = nil;
  BOOL taken = [preferences takeClientFromFile: json error: &fileError];
  NSString *domainText = [[[NSUserDefaults standardUserDefaults]
    persistentDomainForName: [[NSProcessInfo processInfo] processName]]
    description] ?: @"";
  PASS(taken && [[preferences.clientField stringValue]
         isEqual: @"77-abc.apps.googleusercontent.com"],
       "the file from the Google Cloud console is read");
  PASS([domainText rangeOfString: @"standin-secret"].location == NSNotFound
         && VEUploadTestMode([store pathOfFileNamed: @"client.plist"]) == 0600,
       "its secret goes into the private file, not into the defaults");
  PASS(![coordinator.account isSignedIn],
       "a sign-in does not outlive the client ID it was made with");
  [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"VEUploadClientID"];

  BOOL inGuide = NO;
  for (VEHelpTopic *topic in [VEHelpPanel topics])
    if ([topic.question rangeOfString: @"YouTube"].location != NSNotFound
        && [topic.answer rangeOfString: @"console.cloud.google.com"].location
             != NSNotFound)
      inGuide = YES;
  PASS(inGuide, "the guide tells how to get a client ID");

  [server stop];
  END_SET("The upload window")
  [pool release];
  return 0;
}

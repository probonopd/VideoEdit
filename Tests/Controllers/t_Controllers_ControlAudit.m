/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The control ledger, CONTROLS.md, made from the running application: every
 * window, panel and context menu is opened and each control in it has to
 * lead somewhere, explain itself in a tooltip, be translated and be
 * reachable with Tab. The menu bar has a test of its own, MenuAudit.
 * With VE_LEDGER=<file> the list of all controls is written there.
 * Needs DISPLAY.
 *
 * The desktop's theme gives some of the look without being asked: labels
 * without a frame, rounded buttons. t_Controllers_ControlAuditPlain is this
 * file once more with GNUstep's own theme, where VideoEdit has to see to
 * these itself; the two checks on the look are made under either theme. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "AppDelegate.h"
#import "ExportPanel.h"
#import "InspectorController.h"
#import "MainWindowController.h"
#import "NewProjectDialogController.h"
#import "TimelineController.h"
#import "TimelineController+Color.h"
#import "TimelineController+Recording.h"
#import "TitlePanel.h"
#import "TransitionPicker.h"
#import "VEApplication.h"
#import "VEAreaPicker.h"
#import "VEArchivePanel.h"
#import "VEAudioEffect.h"
#import "VECapturePanel.h"
#import "VEClip.h"
#import "VECommandStack.h"
#import "VEDocumentController.h"
#import "VEDurationDialog.h"
#import "VEEffectCatalog.h"
#import "VEErrorPanel.h"
#import "VEHelpPanel.h"
#import "VEInspectorRow.h"
#import "VEMediaAsset.h"
#import "VEMediaBrowserView.h"
#import "VEMixerPanel.h"
#import "VEConnectPanel.h"
#import "VEPreferencesPanel.h"
#import "VEProject.h"
#import "VECaptureSource.h"
#import "VESoundInput.h"
#import "VERecoveryStore.h"
#import "VERelinkDialog.h"
#import "VESpeedDialog.h"
#import "VESubtitle.h"
#import "VESuggestionDialog.h"
#import "VESubtitlePanel.h"
#import "VETextPrompt.h"
#import "VETimeline.h"
#import "VETimelineView.h"
#import "VETrack.h"
#import "VideoDocument.h"
#import "ViewerController.h"
#import <GNUstepGUI/GSTheme.h>
#include <unistd.h>
#import "../VETestModal.h"

@interface AppDelegate (Tested)
- (void)buildMenu;
@end

@interface InspectorController (Tested)
- (void)addAudioEffectOfType:(NSMenuItem *)sender;
@end

@interface TimelineController (Tested)
- (void)showTransitionPickerForPlaces:(NSArray<NSArray *> *)places;
@end

static NSDictionary *german;
static NSMutableString *ledger;
static VideoDocument *document;

static BOOL hasLetters(NSString *text)
{
  return [text rangeOfCharacterFromSet:
           [NSCharacterSet letterCharacterSet]].length > 0;
}

/* Whether a text was put together from a translated one, "%@" and all. */
static BOOL isMadeOfTranslated(NSString *text)
{
  static NSMutableArray *patterns = nil;
  if (patterns == nil)
    {
      patterns = [NSMutableArray new];
      NSRegularExpression *place = [NSRegularExpression
        regularExpressionWithPattern: @"%[0-9.$]*l?[@a-z]"
                             options: 0 error: NULL];
      for (NSString *key in german)
        {
          if ([key rangeOfString: @"%"].length == 0)
            continue;
          NSString *marked = [place stringByReplacingMatchesInString: key
            options: 0 range: NSMakeRange(0, [key length])
            withTemplate: @"\001"];
          NSString *pattern = [[NSRegularExpression
            escapedPatternForString: marked]
              stringByReplacingOccurrencesOfString: @"\001"
                                        withString: @".*"];
          /* One that is nothing but places fits everything. */
          if (hasLetters(pattern))
            [patterns addObject: [NSRegularExpression
              regularExpressionWithPattern:
                [NSString stringWithFormat: @"^%@$", pattern]
              options: NSRegularExpressionDotMatchesLineSeparators
                error: NULL]];
        }
    }
  for (NSRegularExpression *pattern in patterns)
    if ([pattern firstMatchInString: text options: 0
                              range: NSMakeRange(0, [text length])] != nil)
      return YES;
  return NO;
}

/* Names of the test's own media, formats and numbers with their units are
 * the same in every language. */
/* What the microphones and cameras of this machine are called. */
static NSSet<NSString *> *namesOfDevices(void)
{
  static NSMutableSet *names = nil;
  if (names != nil)
    return names;
  names = [NSMutableSet new];
  for (VESoundInput *input in [VESoundInput microphones])
    [names addObject: [input name]];
  for (VECaptureSource *source in [VECaptureSource availableSources])
    if ([source kind] == VECaptureKindCamera)
      [names addObject: [source name]];
  return names;
}

static BOOL isTranslated(NSString *text)
{
  /* A keyboard shortcut is the same in every language. */
  if ([text rangeOfString: @"^[⌃⌥⇧⌘]+.$"
                  options: NSRegularExpressionSearch].length > 0)
    return YES;
  if (!hasLetters(text) || german[text] != nil
      || ([text hasSuffix: @"..."]
          && german[[text substringToIndex: [text length] - 3]] != nil)
      || ([text hasSuffix: @":"]
          && german[[text substringToIndex: [text length] - 1]] != nil)
      || [@[ @"beach", @"dog", @"music", @"The End",
            @"H.264, 1920 x 1080, 30 fps, 12.4 Mbit/s, AAC 320 kbit/s, 48 kHz",
            @"WebM", @"kbit/s", @"VAAPI", @"NVENC", @"Helvetica-Bold 120", @"VideoEdit", @"ALSA", @"OSS", @"x", @"fps",
            /* the marks of the tracks, and of their buttons */
            @"V1", @"V2", @"A1", @"T1", @"M", @"S" ] containsObject: text])
    return YES;
  if ([namesOfDevices() containsObject: text])
    return YES;
  static NSRegularExpression *value = nil;
  if (value == nil)
    value = [[NSRegularExpression alloc] initWithPattern:
      @"^(HD |Full HD |H\\.|AAC |[0-9])[0-9.,x %K]*"
      @"(p|fps|KB|MB|GB|kHz|Hz|dB|s|Mbit/s|kbit/s)?$" options: 0 error: NULL];
  return [value firstMatchInString: text options: 0
                             range: NSMakeRange(0, [text length])] != nil
    || isMadeOfTranslated(text);
}

/* What stands in front of a control, for those that have no title. */
static NSTextField *labelOf(NSView *control)
{
  if ([control enclosingScrollView] != nil
      && [[control enclosingScrollView] documentView] == control)
    control = [control enclosingScrollView];
  NSTextField *best = nil;
  NSRect here = [control convertRect: [control bounds] toView: nil];
  for (NSView *view in [[control superview] subviews])
    {
      if (![view isKindOfClass: [NSTextField class]] || view == control
          || [(NSTextField *)view isEditable]
          || !hasLetters([(NSTextField *)view stringValue]))
        continue;
      NSRect there = [view convertRect: [view bounds] toView: nil];
      if (NSMaxX(there) > NSMinX(here) + 4.0
          || fabs(NSMidY(there) - NSMidY(here)) > 12.0)
        continue;
      if (best == nil
          || NSMaxX(there) > NSMaxX([best convertRect: [best bounds]
                                               toView: nil]))
        best = (NSTextField *)view;
    }
  return best;
}

static void collect(NSView *view, NSMutableArray *into)
{
  for (NSView *sub in [view subviews])
    {
      if ([sub isHidden])
        continue;
      if ([sub isKindOfClass: [NSTabView class]])
        {
          NSTabView *tabs = (NSTabView *)sub;
          for (NSTabViewItem *item in [tabs tabViewItems])
            {
              [into addObject: item];
              [tabs selectTabViewItem: item];
              collect([item view], into);
            }
          [tabs selectFirstTabViewItem: nil];
          continue;
        }
      BOOL label = [sub isKindOfClass: [NSTextField class]]
                   && ![(NSTextField *)sub isEditable];
      BOOL text = [sub isKindOfClass: [NSTextView class]]
                  && [(NSTextView *)sub isEditable]
                  && ![(NSTextView *)sub isFieldEditor];
      if ([sub isKindOfClass: [NSScroller class]]
          || ([sub isKindOfClass: [NSTextView class]]
              && [(NSTextView *)sub isFieldEditor])
          || [sub isKindOfClass: [NSTableHeaderView class]])
        continue;
      if (text || label || [sub isKindOfClass: [NSControl class]])
        [into addObject: sub];
      collect(sub, into);
    }
}

/* Everything Tab gets to in a window. Where the first Tab goes does not
 * matter here. */
static NSSet *reachable(NSWindow *window)
{
  [window makeKeyWindow];
  [NSApp sendEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint
    modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber]
    context: [window graphicsContext] characters: @"\t"
    charactersIgnoringModifiers: @"\t" isARepeat: NO keyCode: 23]];
  NSMutableSet *views = [NSMutableSet set];
  NSView *view = [window initialFirstResponder];
  if (view == nil)
    view = [window contentView];
  while (view != nil && ![views containsObject: view])
    {
      [views addObject: view];
      view = [view nextKeyView];
    }
  return views;
}

static NSString *titleOf(id control)
{
  if ([control isKindOfClass: [NSPopUpButton class]]
      && ![control pullsDown])
    return @"";
  if ([control isKindOfClass: [NSButton class]])
    return [control title];
  return @"";
}

static void add(NSMutableArray *list, NSString *name)
{
  if (![list containsObject: name])
    [list addObject: name];
}

static void audit(NSString *name, NSWindow *window, NSView *root)
{
  NSMutableArray *dead = [NSMutableArray array];
  NSMutableArray *mute = [NSMutableArray array];
  NSMutableArray *english = [NSMutableArray array];
  NSMutableArray *offTab = [NSMutableArray array];
  NSMutableArray *boxed = [NSMutableArray array];
  NSMutableArray *thin = [NSMutableArray array];
  BOOL ownTheme = [[GSTheme theme] isMemberOfClass: [GSTheme class]];
  NSMutableArray *found = [NSMutableArray array];
  collect(root, found);
  NSSet *loop = reachable(window);
  NSTabView *tabs = nil;
  NSUInteger count = 0;
  [ledger appendFormat: @"\n== %@\n", name];
  if ([[window title] length] > 0 && ![[window title] hasPrefix: @"Untitled"]
      && ![[window title] hasPrefix: @"Unbenannt"]
      && !isTranslated([window title]))
    [english addObject: [window title]];
  for (id control in found)
    {
      if ([control isKindOfClass: [NSTabViewItem class]])
        {
          [ledger appendFormat: @"-- %@\n", [control label]];
          if (!isTranslated([control label]))
            add(english, [control label]);
          tabs = [control tabView];
          [tabs selectTabViewItem: control];
          loop = reachable(window);
          continue;
        }
      if ([control isKindOfClass: [NSTextField class]]
          && ![control isEditable])
        {
          if (!isTranslated([control stringValue]))
            add(english, [control stringValue]);
          /* A text that is only read is part of the window; a frame makes
           * it look like a field to type into. A field that is switched
           * off keeps its frame and is grey. */
          if ([control isEnabled]
              && ([control isBezeled] || [control isBordered]))
            add(boxed, [control stringValue]);
          continue;
        }
      /* GNUstep's own theme draws the rounded bezel as a thin capsule
       * below the title. */
      if (ownTheme && [control isKindOfClass: [NSButton class]]
          && [[control cell] isBordered]
          && [[control cell] bezelStyle] == NSRoundedBezelStyle)
        add(thin, [control title]);
      count++;
      NSString *title = titleOf(control);
      NSTextField *label = labelOf(control);
      NSString *tip = [control toolTip];
      if ([tip length] == 0)
        tip = [[control enclosingScrollView] documentView] == control
          && [[[control enclosingScrollView] toolTip] length] > 0
          ? [[control enclosingScrollView] toolTip] : [label toolTip];
      NSString *called = [NSString stringWithFormat: @"%@ \"%@\"",
        NSStringFromClass([control class]),
        [title length] > 0 ? title : [label stringValue]];
      SEL action = NULL;
      id target = nil;
      if ([control isKindOfClass: [NSControl class]])
        {
          action = [control action];
          target = [control target];
        }
      BOOL isButton = [control isMemberOfClass: [NSButton class]];
      BOOL answered = action != NULL
        && (target == nil || [target respondsToSelector: action]);
      /* A checkbox may be read when the dialog is done. */
      if (isButton && action == NULL
          && ([[control cell] showsStateBy] & NSContentsCellMask) != 0)
        answered = YES;
      if ((isButton && !answered) || (action != NULL && !answered))
        add(dead, called);
      /* A picture beside a text says nothing of its own. */
      if ([control isKindOfClass: [NSImageView class]])
        continue;
      /* These say everything there is to say, the last ones in a panel that
       * asks for just that. */
      if ([tip length] == 0
          && ![@[ @"OK", @"Cancel", @"Close", @"Change Speed",
                  @"Change Duration", @"Add Marker" ] containsObject: title])
        add(mute, called);
      if (!isTranslated(title))
        add(english, title);
      for (NSString *line in [tip componentsSeparatedByString: @"\n"])
        if (!isTranslated(line))
          add(english, line);
      if ([control isKindOfClass: [NSPopUpButton class]])
        for (NSMenuItem *item in [control itemArray])
          if (!isTranslated([item title]))
            add(english, [item title]);
      BOOL enabled = ![control isKindOfClass: [NSControl class]]
                     || [control isEnabled];
      if (enabled && ![loop containsObject: control])
        add(offTab, called);
      [ledger appendFormat: @"%@ | %@ | %@ | %@ | %@\n", called,
              enabled ? @"on" : @"off", action == NULL ? @"-"
                : NSStringFromSelector(action),
              [loop containsObject: control] ? @"tab" : @"no tab",
              [tip length] > 0 ? tip : @"NO TOOLTIP"];
    }
  [tabs selectFirstTabViewItem: nil];
  [ledger appendFormat: @"!! dead %@\n!! mute %@\n!! english %@\n"
          @"!! off tab %@\n", dead, mute, english, offTab];
  const char *where = [name UTF8String];
  [ledger appendFormat: @"%lu controls\n", (unsigned long)count];
#define NONE(list, what) \
  PASS([list count] == 0, "%s: " what " (not: %s)", where, \
       [[list componentsJoinedByString: @", "] UTF8String])
  NONE(dead, "every control leads somewhere");
  NONE(mute, "every control explains itself");
  NONE(english, "every text is translated");
  NONE(offTab, "Tab gets to every control");
  NONE(boxed, "no text that is only read has a frame");
  NONE(thin, "no button has a bezel that the theme cannot draw");
}

static void auditMenu(NSString *name, NSMenu *menu)
{
  NSMutableArray *dead = [NSMutableArray array];
  NSMutableArray *english = [NSMutableArray array];
  NSMutableArray *menus = [NSMutableArray arrayWithObject: menu];
  [ledger appendFormat: @"\n== %@\n", name];
  while ([menus count] > 0)
    {
      NSMenu *next = menus[0];
      for (NSMenuItem *item in [next itemArray])
        {
          if ([item isSeparatorItem])
            continue;
          [ledger appendFormat: @"%@ > %@ | %@\n", [next title], [item title],
                  NSStringFromSelector([item action])];
          if ([item submenu] != nil)
            [menus addObject: [item submenu]];
          else if ([item isEnabled]
                   && ([item action] == NULL
                       || ([item target] != nil && ![[item target]
                             respondsToSelector: [item action]])))
            [dead addObject: [item title]];
          if (!isTranslated([item title]))
            [english addObject: [item title]];
        }
      [menus removeObjectAtIndex: 0];
    }
  const char *where = [name UTF8String];
  NONE(dead, "every item leads somewhere");
  NONE(english, "every item is translated");
}

/* A view has different menus in different places: all of them. */
static NSUInteger auditMenusOf(NSString *name, NSView *view)
{
  NSMutableSet *seen = [NSMutableSet set];
  NSRect visible = [view visibleRect];
  NSWindow *window = [view window];
  for (CGFloat y = NSMinY(visible) + 3; y < NSMaxY(visible); y += 8)
    for (CGFloat x = NSMinX(visible) + 3; x < NSMaxX(visible); x += 16)
      {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSPoint point = [view convertPoint: NSMakePoint(x, y) toView: nil];
        NSMenu *menu = [view menuForEvent:
          [NSEvent mouseEventWithType: NSRightMouseDown location: point
                        modifierFlags: 0 timestamp: 0
                         windowNumber: [window windowNumber]
                              context: [window graphicsContext]
                          eventNumber: 0 clickCount: 1 pressure: 0.0]];
        NSString *titles = [[[menu itemArray] valueForKey: @"title"]
          componentsJoinedByString: @"/"];
        if (menu != nil && ![seen containsObject: titles])
          {
            [seen addObject: titles];
            auditMenu([NSString stringWithFormat: @"%@, menu %lu", name,
                       (unsigned long)[seen count]], menu);
          }
        [pool release];
      }
  return [seen count];
}

/* What the menu bar offers in the state the project is in. */
static NSArray *offered(NSString *state)
{
  NSMutableArray *names = [NSMutableArray array];
  NSMutableArray *menus = [NSMutableArray arrayWithObject: [NSApp mainMenu]];
  while ([menus count] > 0)
    {
      NSMenu *next = menus[0];
      [next update];
      for (NSMenuItem *item in [next itemArray])
        if ([item submenu] != nil)
          [menus addObject: [item submenu]];
        else if (![item isSeparatorItem] && [item isEnabled])
          [names addObject: [NSString stringWithFormat: @"%@ > %@",
                              [next title], [item title]]];
      [menus removeObjectAtIndex: 0];
    }
  [ledger appendFormat: @"\n== Menu bar, %@\n%@\n", state,
          [names componentsJoinedByString: @"\n"]];
  return names;
}

/* Looks at the dialog that is up, then cancels it. */
@interface Visitor : NSObject
@end

@implementation Visitor

- (void)visit:(NSString *)name
{
  NSWindow *window = [NSApp modalWindow];
  audit(name, window, [window contentView]);
  [NSApp stopModalWithCode: NSCancelButton];
  VETestWakeModalLoop();
}

@end

static void auditDialog(NSString *name, void (^run)(void))
{
  Visitor *visitor = [[Visitor new] autorelease];
  [visitor performSelector: @selector(visit:) withObject: name
                afterDelay: 0.3
                   inModes: @[ NSModalPanelRunLoopMode ]];
  run();
}

static void waitABit(void)
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static VEMediaAsset *asset(NSString *name, VEMediaType type)
{
  VEMediaAsset *asset = [[VEMediaAsset new] autorelease];
  asset.uniqueID = name;
  asset.name = name;
  asset.mediaType = type;
  asset.durationSeconds = 20.0;
  asset.width = 640;
  asset.height = 360;
  asset.framesPerSecond = 25.0;
  asset.hasAudio = YES;
  asset.fileURL =
    [NSURL fileURLWithPath: [@"/nowhere/" stringByAppendingString: name]];
  return asset;
}

static VEClip *clipOf(NSString *assetID, double start)
{
  VEClip *clip = [[VEClip clipWithAssetID: assetID] autorelease];
  clip.sourceOut = 6.0;
  clip.timelineStart = start;
  return clip;
}

/* All of German. A part that can be left out of the build has a table of its
 * own beside the common one. */
static NSDictionary *germanTable(void)
{
  NSMutableDictionary *table = [NSMutableDictionary dictionary];
  NSString *folder = @"../../German.lproj";
  for (NSString *file in [[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: folder error: NULL])
    if ([[file pathExtension] isEqualToString: @"strings"])
      [table addEntriesFromDictionary: [[NSString stringWithContentsOfFile:
          [folder stringByAppendingPathComponent: file]
          encoding: NSUTF8StringEncoding error: NULL]
        propertyListFromStringsFileFormat]];
  return table;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
#ifdef VE_PLAIN_THEME
  /* As if started with -GSTheme GNUstep: the theme GNUstep has built in. */
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *arguments = [NSMutableDictionary dictionaryWithDictionary:
    [defaults volatileDomainForName: NSArgumentDomain]];
  arguments[@"GSTheme"] = @"GNUstep";
  [defaults removeVolatileDomainForName: NSArgumentDomain];
  [defaults setVolatileDomain: arguments forName: NSArgumentDomain];
#endif
  [VEApplication sharedApplication];
#ifdef VE_PLAIN_THEME
  PASS([[GSTheme theme] isMemberOfClass: [GSTheme class]],
       "this run has GNUstep's own theme (%s)",
       [[[GSTheme theme] name] UTF8String]);
#endif
  german = [germanTable() retain];
  ledger = [NSMutableString new];

  VEDocumentController *documents = [[VEDocumentController alloc] init];
  AppDelegate *delegate = [[AppDelegate alloc] init];
  [NSApp setDelegate: delegate];
  [delegate buildMenu];
  document = [VideoDocument new];
  [documents addDocument: document];
  NSString *storePath = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"ve-ledger-%d", (int)getpid()]];
  VERecoveryStore *store =
    [[VERecoveryStore alloc] initWithDirectory: storePath];
  document.recoveryStore = store;
  [store release];
  [document makeWindowControllers];
  MainWindowController *controller = document.mainWindowController;
  NSWindow *window = [controller window];
  [window orderFront: nil];
  [window makeMainWindow];
  waitABit();
  offered(@"empty project");
  NSView *content = [window contentView];
  audit(@"Main window, empty project", window, content);
  /* An empty film cannot be played or searched through. */
  NSMutableArray *transport = [NSMutableArray array];
  collect([controller.viewerController view], transport);
  for (id control in transport)
    if ([control isKindOfClass: [NSButton class]]
        && ![[control title] isEqualToString: @"Full Screen"])
      PASS(![control isEnabled], "%s is off while the film is empty",
           [[control title] UTF8String]);
  auditMenusOf(@"Timeline, empty", [document.timelineController timelineView]);

  VEProject *project = document.project;
  [project addAsset: asset(@"beach", VEMediaTypeVideo)];
  [project addAsset: asset(@"dog", VEMediaTypeVideo)];
  [project addAsset: asset(@"music", VEMediaTypeAudio)];
  VETimeline *timeline = project.timeline;
  VEClip *beach = clipOf(@"beach", 0.0);
  [timeline appendClipsToMain: @[ beach, clipOf(@"dog", 0.0) ]];
  [timeline packMainTrack];
  VEClip *music = clipOf(@"music", 1.0);
  [[timeline trackForKind: VETrackKindMusic] addClip: music];
  VEClip *title = [[VEClip titleClipWithText: @"The End"
                             durationSeconds: 3.0] autorelease];
  title.timelineStart = 2.0;
  [[timeline trackForKind: VETrackKindTitles] addClip: title];
  VETimelineView *timelineView = [document.timelineController timelineView];
  [document.timelineController refreshAfterModelChange: nil];
  waitABit();
  offered(@"nothing selected");
  audit(@"Main window, nothing selected", window, content);
  for (VEClip *clip in @[ beach, music, title ])
    {
      timelineView.selectedClipIDs = @[ clip.uniqueID ];
      [document.timelineController timelineViewDidChangeSelection:
        timelineView];
      waitABit();
      NSString *kind = clip == beach ? @"film" : clip == music ? @"sound"
                                               : @"title";
      audit([NSString stringWithFormat: @"Main window, %@ clip", kind],
            window, content);
    }

  /* Everything open, one effect of each kind, and room for the volume. */
  timelineView.selectedClipIDs = @[ beach.uniqueID ];
  [document.timelineController timelineViewDidChangeSelection: timelineView];
  InspectorController *inspector = document.inspectorController;
  for (VEInspectorSection *section in
         [inspector valueForKey: @"sections"])
    [inspector setSection: section.identifier open: YES];
  for (VEEffectDefinition *definition in [VEEffectCatalog allEffects])
    if (!definition.needsFile)
      [inspector addEffectWithID: definition.effectID];
  for (NSInteger type = VEAudioEffectTypeEQ; type <= VEAudioEffectTypeNormalize;
       type++)
    {
      NSMenuItem *item = [[[NSMenuItem alloc] init] autorelease];
      [item setTag: type];
      [inspector addAudioEffectOfType: item];
    }
  NSRect frame = [window frame];
  [window setFrame: NSMakeRect(0, 0, 1590, 900) display: YES];
  waitABit();
  audit(@"Main window, everything open", window, content);
  [window setFrame: frame display: YES];
  while ([document.commandStack canUndo])
    [document.commandStack undo];
  waitABit();
  PASS(auditMenusOf(@"Timeline", timelineView) > 2, "the timeline has menus");
  PASS(auditMenusOf(@"Browser", (NSView *)[controller mediaBrowser]) > 0,
       "the browser has menus");
  [controller.viewerController showAsset: [project assetWithID: @"dog"]];
  waitABit();
  audit(@"Viewer, media from the library", window,
        [controller.viewerController view]);

  /* --- the rectangle on the picture --- */
  void (^pick)(NSString *, void (^)(void)) =
    ^(NSString *name, void (^choose)(void)) {
    [document.timelineController setPlayheadTime: 1.0];
    choose();
    waitABit();
    id picker = [window firstResponder];
    PASS([picker isKindOfClass: [VEAreaPicker class]],
         "%s: the keys go to the rectangle", [name UTF8String]);
    audit(name, window, [controller.viewerController view]);
    [NSApp sendEvent: [NSEvent keyEventWithType: NSKeyDown
      location: NSZeroPoint modifierFlags: 0 timestamp: 0
      windowNumber: [window windowNumber] context: nil
      characters: @"\033" charactersIgnoringModifiers: @"\033"
      isARepeat: NO keyCode: 9]];
    PASS([picker superview] == nil, "%s: Escape leaves it",
         [name UTF8String]);
  };
  pick(@"Zoom to Area", ^{
    [document.timelineController chooseAreaToZoomTo]; });
  pick(@"Hide Area", ^{ [document.timelineController 
    chooseAreaToHideFromPlayhead: NO]; });
  pick(@"White Balance", ^{
    [document.timelineController chooseAreaToBalance]; });

  /* --- panels --- */
#define PANEL(name, panel) do { NSWindow *w = (panel); waitABit(); \
    audit(name, w, [w contentView]); [w orderOut: nil]; } while (0)
  NSMutableArray *before =
    [NSMutableArray arrayWithArray: [NSApp windows]];
  NSWindow *(^newWindow)(void) = ^NSWindow *(void) {
    for (NSWindow *w in [NSApp windows])
      if (![before containsObject: w] && [w isVisible]
          && [w contentView] != nil && [w level] != NSPopUpMenuWindowLevel
          && [[w title] length] > 0)
        {
          [before addObject: w];
          return w;
        }
    return nil;
  };
  [controller showExportPanel: nil];
  NSWindow *exporter = newWindow();
  PANEL(@"Export", exporter);
  NSMutableArray *found = [NSMutableArray array];
  collect([exporter contentView], found);
  for (id control in found)
    if ([control isKindOfClass: [NSButton class]]
        && [control action] == NSSelectorFromString(@"toggleSettings:"))
      [control performClick: nil];
  [exporter orderFront: nil];
  PANEL(@"Export, more settings", exporter);
  [controller showTitlePanel: nil];
  PANEL(@"Title Editor", newWindow());
  [document.timelineController showTransitionPickerForPlaces:
    @[ @[ beach.uniqueID, @"out" ] ]];
  PANEL(@"Transitions", newWindow());
  [[VEMixerPanel sharedPanel] showForDocument: document];
  PANEL(@"Mixer", [[VEMixerPanel sharedPanel] window]);
  [[VESubtitlePanel sharedPanel] showForDocument: document];
  PANEL(@"Subtitles, none", [[VESubtitlePanel sharedPanel] window]);
  [[VESubtitlePanel sharedPanel] addSubtitleAtTime: 1.0];
  [[[VESubtitlePanel sharedPanel] window] orderFront: nil];
  PANEL(@"Subtitles, one", [[VESubtitlePanel sharedPanel] window]);
  [[VECapturePanel sharedPanel] showForDocument: document];
  PANEL(@"Record", [[VECapturePanel sharedPanel] window]);
  [[VECapturePanel sharedPanel] showVoiceOverForDocument: document];
  PANEL(@"Record Voice-Over", [[VECapturePanel sharedPanel] window]);
  [[VEPreferencesPanel sharedPanel] show];
  PANEL(@"Preferences", [[VEPreferencesPanel sharedPanel] window]);
  [[VEConnectPanel sharedPanel] show];
  PANEL(@"Connect an Assistant", [[VEConnectPanel sharedPanel] window]);
  [[VEHelpPanel sharedPanel] showGuide];
  PANEL(@"Help", [VEHelpPanel sharedPanel].window);

  /* --- dialogs --- */
  auditDialog(@"New Project", ^{
    [[[[NewProjectDialogController alloc] init] autorelease] runModal];
  });
  auditDialog(@"Speed", ^{
    [[[[VESpeedDialog alloc] initWithSpeed: 1.0 keepsPitch: YES
      sourceSeconds: 4.0 clipCount: 1 minimumSpeed: 0.25 maximumSpeed: 8.0
      fps: 25.0] autorelease] runModal];
  });
  auditDialog(@"Duration", ^{
    [[[[VEDurationDialog alloc] initWithSeconds: 4.0 clipCount: 1
      minimum: 0.1 maximum: 9.0 fps: 25.0] autorelease] runModal];
  });
  auditDialog(@"Shorten Waiting", ^{
    VESuggestionDialog *dialog = [[[VESuggestionDialog alloc]
      initWithTitle: _(@"Shorten Waiting") choiceLabel: _(@"What to Do:")
      choices: @[ _(@"Cut"), _(@"Speed Up 8x") ]
      toolTip: _(@"Cut takes the waiting out of the film. Speed Up lets "
                 @"it pass quickly and silently, so that one sees that "
                 @"time went by.")
      confirmTitle: _(@"Shorten")] autorelease];
    dialog.text = _(@"Looking for places where nothing happens...");
    dialog.lines = ^NSArray<NSString *> *(NSInteger choice) {
      return @[ @"1" ]; };
    [dialog runModalForWindow: window];
  });
  auditDialog(@"Marker", ^{
    [VETextPrompt runWithTitle: @"Marker" label: @"Name:" text: @""
      toolTip: @"The name in the library. The file on the disk keeps its own."
      button: @"Add Marker"];
  });
  auditDialog(@"Missing Media", ^{
    [[[[VERelinkDialog alloc] initWithAssets: [project assets]]
      autorelease] runModal];
  });
  auditDialog(@"Error", ^{
    [[[[VEErrorPanel alloc] initWithMessage: @"" explanation: @""
      detail: @"1"] autorelease] runModal];
  });

  NSString *file =
    [[[NSProcessInfo processInfo] environment] objectForKey: @"VE_LEDGER"];
  if (file != nil)
    [ledger writeToFile: file atomically: YES encoding: NSUTF8StringEncoding
                  error: NULL];
  [document close];
  [document release];
  [[NSFileManager defaultManager] removeItemAtPath: storePath error: NULL];
  [arp release];
  return 0;
}

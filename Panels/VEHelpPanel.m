/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEHelpPanel.h"
#import "VEGlossary.h"
#import "AppearanceMetrics.h"

static const CGFloat kWindowWidth = 560.0;
static const CGFloat kWindowHeight = 520.0;

@implementation VEHelpTopic

@synthesize question = _question;
@synthesize answer = _answer;
@synthesize menuPaths = _menuPaths;

/* The text has one %@ for each path, in the same order. */
- (instancetype)initWithQuestion:(NSString *)question
                            text:(NSString *)text
                       menuPaths:(NSArray<NSArray<NSString *> *> *)paths
{
  self = [super init];
  if (self != nil)
    {
      _question = [question copy];
      _menuPaths = [paths copy];
      NSArray<NSString *> *parts = [text componentsSeparatedByString: @"%@"];
      if ([parts count] != [paths count] + 1)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The help on \"%@\" names %lu menu items, not %lu",
                            question, (unsigned long)([parts count] - 1),
                            (unsigned long)[paths count]];
      NSMutableString *answer =
        [NSMutableString stringWithString: parts.firstObject];
      for (NSUInteger i = 0; i < [paths count]; i++)
        {
          [answer appendString: [paths[i] componentsJoinedByString: @" > "]];
          [answer appendString: parts[i + 1]];
        }
      _answer = [answer copy];
    }
  return self;
}

- (void)dealloc
{
  [_question release];
  [_answer release];
  [_menuPaths release];
  [super dealloc];
}

@end

@implementation VEHelpPanel

@synthesize window = _window;
@synthesize textView = _textView;

+ (instancetype)sharedPanel
{
  static VEHelpPanel *shared = nil;
  if (shared == nil)
    shared = [[VEHelpPanel alloc] init];
  return shared;
}

+ (NSArray<VEHelpTopic *> *)topics
{
  NSString *file = _(@"File"), *edit = _(@"Edit"), *clip = _(@"Clip");
  NSString *timeline = _(@"Timeline");
  NSString *speed = _(@"Speed"), *volume = _(@"Volume");
  NSString *transition = _(@"Transition"), *turn = _(@"Rotate and Flip");
  NSArray *table = @[
    @[ _(@"Put pictures and sound into my film"),
       _(@"Choose %@ and pick the files. Click one of them in the library, "
         @"then click Add under the viewer. Pictures go to the cut nearest to "
         @"the playhead, or to the end; music goes onto its own track. %@ "
         @"cuts the clip at the playhead in two and puts the pictures "
         @"there. %@ always adds at the end."),
       @[ @[ file, _(@"Import Media...") ],
          @[ timeline, _(@"Insert at Playhead") ],
          @[ timeline, _(@"Append to Film") ] ] ],
    @[ _(@"Change how long photos and titles are seen"),
       _(@"Click the photo or title; hold Shift to select several. Choose %@ "
         @"and type the seconds."),
       @[ @[ clip, _(@"Duration...") ] ] ],
    @[ _(@"Cut something out of the middle of a clip"),
       _(@"Put the playhead where the part begins and choose %@. Do the same "
         @"where it ends. Click the part in between and choose %@; the rest "
         @"moves together."),
       @[ @[ clip, _(@"Split at Playhead") ],
          @[ clip, _(@"Ripple Delete") ] ] ],
    @[ _(@"Make a clip shorter"),
       _(@"Drag its left or right end in the timeline. Or click the clip, put "
         @"the playhead where it should begin or end and choose %@ or %@."),
       @[ @[ clip, _(@"Trim Start to Playhead") ],
          @[ clip, _(@"Trim End to Playhead") ] ] ],
    @[ _(@"Change the speed of a clip"),
       _(@"Click the clip; hold Shift to select several. Choose %@ or another "
         @"speed. With %@ you can type any speed, or how long the clip should "
         @"take. The clips after it move along. A clip with a changed speed "
         @"shows it in a yellow badge; click the badge to change it again."),
       @[ @[ clip, speed, _(@"Fast 2x") ],
          @[ clip, speed, _(@"Custom...") ] ] ],
    @[ _(@"Play a clip backwards"),
       _(@"Click the clip and choose %@. Choose it again to play the clip "
         @"forwards."),
       @[ @[ clip, speed, _(@"Reverse") ] ] ],
    @[ _(@"Hold a picture still for a moment"),
       _(@"Put the playhead on the picture and choose %@."),
       @[ @[ clip, _(@"Add Freeze Frame") ] ] ],
    @[ _(@"Make a clip quieter, louder or silent"),
       _(@"Click the clip and choose %@, %@ or %@. %@ takes it all back."),
       @[ @[ clip, volume, _(@"Quiet 50%") ],
          @[ clip, volume, _(@"Loud 200%") ],
          @[ clip, volume, _(@"Mute") ],
          @[ clip, volume, _(@"Reset Volume") ] ] ],
    @[ _(@"Let the sound come in or end softly"),
       _(@"Click the clip or the music and choose %@ or %@."),
       @[ @[ clip, volume, _(@"Audio Fade In") ],
          @[ clip, volume, _(@"Audio Fade Out") ] ] ],
    @[ _(@"Let the music stop when the film does"),
       _(@"Click the music and choose %@. It is cut off after the last "
         @"picture and fades out."),
       @[ @[ clip, _(@"End with Film") ] ] ],
    @[ _(@"Begin or end the film in black"),
       _(@"Click the first clip and choose %@. Click the last clip and choose "
         @"%@."),
       @[ @[ clip, transition, _(@"Video Fade In") ],
          @[ clip, transition, _(@"Video Fade Out") ] ] ],
    @[ _(@"Blend one clip into the next"),
       _(@"Put the playhead near the cut and choose %@. The window says "
         @"between which clips the transition goes, and can add it at all "
         @"cuts of the film. With several clips selected it goes to every "
         @"cut between them. %@ makes the cuts at a selected clip plain "
         @"again."),
       @[ @[ clip, transition, _(@"Add Transition...") ],
          @[ clip, transition, _(@"Remove Transitions") ] ] ],
    @[ _(@"Write a title over the picture"),
       _(@"Put the playhead where the title should appear and choose %@. To "
         @"change the words later, click the title and choose %@."),
       @[ @[ timeline, _(@"Add Title") ],
          @[ clip, _(@"Edit Title...") ] ] ],
    @[ _(@"Turn a picture that lies on its side"),
       _(@"Click the clip and choose %@ or %@."),
       @[ @[ clip, turn, _(@"Rotate Right") ],
          @[ clip, turn, _(@"Rotate Left") ] ] ],
    @[ _(@"Change colors or the look of a clip"),
       _(@"Click the clip and choose an effect below %@. Its sliders are in "
         @"the inspector at the right. %@ gives the clip its first look back."),
       @[ @[ clip, _(@"Effects") ],
          @[ clip, _(@"Effects"), _(@"Remove All Effects") ] ] ],
    @[ _(@"Use another file in the place of a clip"),
       _(@"Click the clip and choose %@. The clip keeps its place and its "
         @"effects."),
       @[ @[ clip, _(@"Replace Media...") ] ] ],
    @[ _(@"Speak over the film"),
       _(@"Put the playhead where the voice should begin and choose %@. The "
         @"recording goes onto a sound track there."),
       @[ @[ file, _(@"Record Voice-Over...") ] ] ],
    @[ _(@"Record a voice, the screen or a camera"),
       _(@"Choose %@. The recording joins the library."),
       @[ @[ file, _(@"Record...") ] ] ],
    @[ _(@"Take a change back"),
       _(@"Choose %@, as often as needed. Every change can be undone."),
       @[ @[ edit, _(@"Undo") ] ] ],
    @[ _(@"Save the film as a video file"),
       _(@"Choose %@, say what the film is for and where the file should go. "
         @"%@ saves the project, which you can go on working on; it is not a "
         @"film others can watch."),
       @[ @[ file, _(@"Export...") ], @[ file, _(@"Save") ] ] ],
    @[ _(@"Take a project to another computer"),
       _(@"Save the project, then choose %@. The archive holds the project "
         @"and all files it uses."),
       @[ @[ file, _(@"Archive Project...") ] ] ]
  ];

  NSMutableArray<VEHelpTopic *> *topics = [NSMutableArray array];
  for (NSArray *entry in table)
    {
      VEHelpTopic *topic = [[VEHelpTopic alloc] initWithQuestion: entry[0]
                                                            text: entry[1]
                                                       menuPaths: entry[2]];
      [topics addObject: topic];
      [topic release];
    }
  return topics;
}

#pragma mark - Keys

+ (NSString *)nameOfKey:(NSString *)key
{
  NSDictionary *names = @{
    @(NSHomeFunctionKey): _(@"Home"), @(NSEndFunctionKey): _(@"End"),
    @(NSUpArrowFunctionKey): _(@"Up Arrow"),
    @(NSDownArrowFunctionKey): _(@"Down Arrow"),
    @(NSLeftArrowFunctionKey): _(@"Left Arrow"),
    @(NSRightArrowFunctionKey): _(@"Right Arrow"),
    @((unichar)'\b'): _(@"Backspace")
  };
  NSString *name = names[@([key characterAtIndex: 0])];
  return name != nil ? name : [key uppercaseString];
}

+ (void)addShortcutsInMenu:(NSMenu *)menu
                    toList:(NSMutableArray<NSArray<NSString *> *> *)list
{
  for (NSMenuItem *item in [menu itemArray])
    {
      if ([item submenu] != nil)
        [self addShortcutsInMenu: [item submenu] toList: list];
      NSString *key = [item keyEquivalent];
      if ([key length] == 0)
        continue;
      /* AppKit takes an upper case letter for the key with Shift held. */
      BOOL shift = ([item keyEquivalentModifierMask] & NSShiftKeyMask) != 0
                   || ![key isEqualToString: [key lowercaseString]];
      [list addObject: @[
        [NSString stringWithFormat: shift ? _(@"Shift Command %@")
                                          : _(@"Command %@"),
                  [self nameOfKey: key]],
        [item title] ]];
    }
}

+ (NSArray<NSArray<NSString *> *> *)shortcutsInMenu:(NSMenu *)mainMenu
{
  NSMutableArray<NSArray<NSString *> *> *list = [NSMutableArray array];
  [self addShortcutsInMenu: mainMenu toList: list];
  return list;
}

/* What -[VETimelineView keyDown:] takes; no menu can show these. */
+ (NSArray<NSArray<NSString *> *> *)timelineShortcuts
{
  return @[
    @[ _(@"Space"), _(@"Play/Pause") ],
    @[ @"S", _(@"Split at Playhead") ],
    @[ @"[", _(@"Trim Start to Playhead") ],
    @[ @"]", _(@"Trim End to Playhead") ],
    @[ @",", _(@"Nudge Left") ],
    @[ @".", _(@"Nudge Right") ],
    @[ @"D", _(@"Duplicate") ],
    @[ _(@"Delete"), _(@"Delete") ],
    @[ @"M", _(@"Add Marker") ],
    @[ @"N", _(@"Toggle Snapping") ],
    @[ _(@"Left Arrow"), _(@"Previous Frame") ],
    @[ _(@"Right Arrow"), _(@"Next Frame") ],
    @[ _(@"Shift and Left or Right Arrow"), _(@"Move by one second") ],
    @[ _(@"Up Arrow"), _(@"Previous Edit") ],
    @[ _(@"Down Arrow"), _(@"Next Edit") ],
    @[ _(@"Alt and Left or Right Arrow"), _(@"Select the clip beside") ],
    @[ _(@"1 to 9"), _(@"Cut to Angle") ],
    @[ _(@"+ and -"), _(@"Zoom the timeline") ]
  ];
}

#pragma mark - Window

- (void)build
{
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, kWindowWidth, kWindowHeight)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask
                          | NSResizableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: YES];
  [_window setReleasedWhenClosed: NO];
  [_window setMinSize: NSMakeSize(360, 240)];

  NSScrollView *scroll =
    [[NSScrollView alloc] initWithFrame: [[_window contentView] bounds]];
  [scroll setHasVerticalScroller: YES];
  [scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  NSSize size = [scroll contentSize];
  _textView = [[NSTextView alloc]
    initWithFrame: NSMakeRect(0, 0, size.width, size.height)];
  [_textView setEditable: NO];
  [_textView setTextContainerInset: NSMakeSize(METRICS_SPACE_16,
                                               METRICS_SPACE_16)];
  [_textView setMinSize: size];
  [_textView setMaxSize: NSMakeSize(1e7, 1e7)];
  [_textView setHorizontallyResizable: NO];
  [_textView setVerticallyResizable: YES];
  [_textView setAutoresizingMask: NSViewWidthSizable];
  [[_textView textContainer] setWidthTracksTextView: YES];
  [scroll setDocumentView: _textView];
  [[_window contentView] addSubview: scroll];
  [scroll release];
  [_window center];
}

- (void)showText:(NSAttributedString *)text title:(NSString *)title
{
  if (_window == nil)
    [self build];
  [_window setTitle: title];
  [[_textView textStorage] setAttributedString: text];
  [_textView scrollRangeToVisible: NSMakeRange(0, 0)];
  [_window makeKeyAndOrderFront: nil];
}

static void Append(NSMutableAttributedString *text, NSString *string,
                   NSFont *font, NSParagraphStyle *style)
{
  NSAttributedString *part = [[NSAttributedString alloc]
    initWithString: string
        attributes: @{ NSFontAttributeName: font,
                       NSParagraphStyleAttributeName: style }];
  [text appendAttributedString: part];
  [part release];
}

- (void)showGuide
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setParagraphSpacing: METRICS_SPACE_12];
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
  for (VEHelpTopic *topic in [VEHelpPanel topics])
    {
      Append(text, [topic.question stringByAppendingString: @"\n"],
             METRICS_FONT_SYSTEM_BOLD_13, [NSParagraphStyle defaultParagraphStyle]);
      Append(text, [topic.answer stringByAppendingString: @"\n"],
             METRICS_FONT_SYSTEM_REGULAR_13, style);
    }
  [self showText: text title: _(@"How Do I...")];
  [text release];
  [style release];
}

- (void)showGlossary
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setParagraphSpacing: METRICS_SPACE_12];
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
  for (NSArray<NSString *> *entry in [VEGlossary entries])
    {
      Append(text, [entry[0] stringByAppendingString: @"\n"],
             METRICS_FONT_SYSTEM_BOLD_13, [NSParagraphStyle defaultParagraphStyle]);
      Append(text, [entry[1] stringByAppendingString: @"\n"],
             METRICS_FONT_SYSTEM_REGULAR_13, style);
    }
  [self showText: text title: _(@"Glossary")];
  [text release];
  [style release];
}

- (void)showKeyboardShortcuts
{
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
  NSArray *groups = @[
    @[ _(@"In the timeline, after a click into it"),
       [VEHelpPanel timelineShortcuts] ],
    @[ _(@"Everywhere"),
       [VEHelpPanel shortcutsInMenu: [NSApp mainMenu]] ]
  ];
  /* The keys have longer names in some languages. */
  CGFloat column = 0.0;
  NSDictionary *font = @{ NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13 };
  for (NSArray *group in groups)
    for (NSArray<NSString *> *shortcut in group[1])
      column = MAX(column, [shortcut[0] sizeWithAttributes: font].width);
  column = ceil(column) + METRICS_SPACE_16;
  NSMutableParagraphStyle *row = [[NSMutableParagraphStyle alloc] init];
  NSTextTab *tab = [[NSTextTab alloc] initWithType: NSLeftTabStopType
                                          location: column];
  [row setTabStops: @[ tab ]];
  [row setHeadIndent: column];
  [tab release];
  for (NSArray *group in groups)
    {
      Append(text, [group[0] stringByAppendingString: @"\n"],
             METRICS_FONT_SYSTEM_BOLD_13, row);
      for (NSArray<NSString *> *shortcut in group[1])
        Append(text, [NSString stringWithFormat: @"%@\t%@\n", shortcut[0],
                                                 shortcut[1]],
               METRICS_FONT_SYSTEM_REGULAR_13, row);
      Append(text, @"\n", METRICS_FONT_SYSTEM_REGULAR_13, row);
    }
  [self showText: text title: _(@"Keyboard Shortcuts")];
  [text release];
  [row release];
}

- (void)dealloc
{
  [_window release];
  [_textView release];
  [super dealloc];
}

@end

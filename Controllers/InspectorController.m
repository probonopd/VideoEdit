/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "InspectorControllerPrivate.h"
#import "VELook.h"

#import "TimelineController.h"
#import "ViewerController.h"
#import "VEClipStateCommand.h"
#import "VEEditingCommands.h"

static const CGFloat kInspectorWidth = 294.0;
static const CGFloat kMargin = 8.0;
static const CGFloat kHeaderHeight = 20.0;
static const CGFloat kSectionGap = 12.0;
static const CGFloat kCheckboxColumnGap = 4.0;
static const CGFloat kResetHeight = 17.0;
static const CGFloat kLineScroll = 24.0;
static const CGFloat kResetGap = 8.0;

static NSString * const kOpenSectionsKey = @"InspectorOpenSections";

/* The bar above a section's rows. */
typedef NS_ENUM(NSUInteger, VEInspectorHeaderPart)
{
  VEInspectorHeaderTriangle,
  VEInspectorHeaderReset
};

@implementation InspectorController

@synthesize document = _document;

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    {
      _headers = [NSMutableDictionary new];
      [self buildInterface];
    }
  return self;
}

- (void)dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  /* The pane can outlive this object in its window. */
  [self forgetControls];
  [_clips release];
  [_sections release];
  [_headers release];
  [_structure release];
  [_panel release];
  [_contentView release];
  [super dealloc];
}

- (NSView *)panel
{
  return _panel;
}

/* Nothing else asks for the project settings before the first clip
 * selection, so they show as soon as the inspector has its document. */
- (void)setDocument:(VideoDocument *)document
{
  _document = document;
  if (document == nil)
    {
      /* The project is going away and takes its clips along. */
      [NSObject cancelPreviousPerformRequestsWithTarget: self];
      DESTROY(_clips);
      return;
    }
  [self refresh];
}

#pragma mark - What is shown

- (void)showForClip:(VEClip *)clip
{
  [self showForClips: clip != nil ? @[ clip ] : @[]];
}

- (void)clearSelection
{
  [self showForClips: @[]];
}

/* The clips are owned: the timeline hands over a list nobody else keeps,
 * and an undo can take a clip out of the project before the selection
 * follows. */
- (void)showForClips:(NSArray<VEClip *> *)clips
{
  /* What was typed belongs to the clips shown so far. */
  BOOL others = ![[clips valueForKey: @"uniqueID"]
                   isEqual: [_clips ?: @[] valueForKey: @"uniqueID"]];
  if (others)
    {
      [self finishTyping];
    }
  NSArray *copy = [clips copy];
  [_clips release];
  _clips = copy;
  [self refresh];
  if (others)
    {
      [_contentView scrollPoint:
        NSMakePoint(0.0, NSMaxY([_contentView bounds]))];
    }
}

- (NSArray<VEClip *> *)shownClips
{
  return _clips;
}

- (NSArray<VEInspectorSection *> *)sections
{
  return _sections;
}

- (NSArray *)targets
{
  if ([_clips count] > 0)
    return _clips;
  return _document.project != nil ? @[ _document.project ] : @[];
}

- (VEInspectorRow *)rowNamed:(NSString *)identifier
{
  for (VEInspectorSection *section in _sections)
    for (VEInspectorRow *row in section.rows)
      if ([row.identifier isEqualToString: identifier])
        return row;
  return nil;
}

- (VEInspectorRow *)rowOfControl:(id)control
{
  for (VEInspectorSection *section in _sections)
    for (VEInspectorRow *row in section.rows)
      if ([row ownsControl: control])
        return row;
  return nil;
}

/* Follows every frame of the playback, so only the rows that keyframes can
 * change are asked. */
- (void)playheadDidMove:(NSNotification *)notification
{
  (void)notification;
  for (VEInspectorSection *section in _sections)
    {
      if (_headers[section.identifier] == nil || ![self isOpen: section])
        {
          continue;
        }
      for (VEInspectorRow *row in section.rows)
        {
          if (row.reasonAgainst != nil)
            {
              [row showValue: [self commonValueOfRow: row] exceptIn: nil];
              [self showReasonAgainstRow: row];
            }
        }
    }
}

- (void)showReasonAgainstRow:(VEInspectorRow *)row
{
  NSString *reason = nil;
  for (id target in [self targets])
    {
      reason = reason ?: row.reasonAgainst(target);
    }
  [row showReasonAgainst: reason];
}

- (void)finishTyping
{
  NSWindow *window = [_panel window];
  NSResponder *first = [window firstResponder];
  if (![first isKindOfClass: [NSView class]]
      || ![(NSView *)first isDescendantOf: _contentView])
    return;
  [window makeFirstResponder: nil];
}

/* Whoever works with the keyboard goes on where he was when the controls
 * are made anew: the names of the section or row and of its control. */
- (NSString *)pathOfFocus
{
  id focus = [[_panel window] firstResponder];
  if ([focus isKindOfClass: [NSTextView class]] && [focus isFieldEditor])
    focus = [focus delegate];
  NSString *section = [self sectionOfHeaderControl: focus];
  if (section != nil)
    return [NSString stringWithFormat: @"%@/%lu", section, (unsigned long)
      [_headers[section] indexOfObjectIdenticalTo: focus]];
  VEInspectorRow *row = [self rowOfControl: focus];
  for (NSString *name in @[ @"slider", @"field", @"popup", @"button",
                            @"upButton", @"downButton", @"removeButton" ])
    if (row != nil && [row valueForKey: name] == focus)
      return [NSString stringWithFormat: @"%@/%@", row.identifier, name];
  return nil;
}

/* An effect that was moved is found by its name, without the number of its
 * place, and at the end of the list its checkbox stands in for the arrow.
 * nil when the control is gone or can do nothing now. */
- (NSView *)controlAtPath:(NSString *)path
{
  NSString *name = [path lastPathComponent];
  NSString *owner = [path stringByDeletingLastPathComponent];
  NSControl *control = nil;
  if (_headers[owner] != nil)
    control = (NSControl *)_headers[owner][[name integerValue]];
  else
    {
      VEInspectorRow *found = [self rowNamed: owner];
      NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
      NSArray *parts = [owner componentsSeparatedByCharactersInSet: digits];
      for (VEInspectorSection *section in _sections)
        for (VEInspectorRow *row in section.rows)
          if (found == nil && [[row.identifier
                componentsSeparatedByCharactersInSet: digits]
                  isEqualToArray: parts])
            found = row;
      control = [found valueForKey: name];
      if (control != nil && ![control isEnabled])
        control = found.button;
    }
  return [control isEnabled] ? control : nil;
}

/* The rows several clips share: those of the first one that every other
 * clip has as well. */
- (NSArray<VEInspectorSection *> *)sectionsForSelection
{
  if ([_clips count] == 0)
    return [self sectionsForProject];

  NSArray<VEInspectorSection *> *sections =
    [self sectionsForClip: [_clips firstObject]];
  NSUInteger count = [_clips count];
  for (NSUInteger i = 1; i < count; i++)
    {
      NSMutableSet *names = [NSMutableSet set];
      for (VEInspectorSection *section in [self sectionsForClip: _clips[i]])
        for (VEInspectorRow *row in section.rows)
          [names addObject: row.identifier];
      for (VEInspectorSection *section in sections)
        for (VEInspectorRow *row in [[section.rows copy] autorelease])
          if (!row.sharable || ![names containsObject: row.identifier])
            [section.rows removeObjectIdenticalTo: row];
    }

  NSMutableArray *filled = [NSMutableArray array];
  for (VEInspectorSection *section in sections)
    if ([section.rows count] > 0)
      [filled addObject: section];
  return filled;
}

- (void)refresh
{
  if (_document == nil || _document.project == nil)
    return;
  NSArray<VEInspectorSection *> *sections = [self sectionsForSelection];
  NSMutableArray *parts = [NSMutableArray array];
  for (VEInspectorSection *section in sections)
    {
      [parts addObject: [NSString stringWithFormat: @"%@|%@|%d",
        section.identifier, section.title, [self isOpen: section]]];
      for (VEInspectorRow *row in section.rows)
        [parts addObject: [row structure]];
    }
  NSString *structure = [parts componentsJoinedByString: @"\n"];

  /* Controls that still fit stay, and with them the place the user is
   * typing at and the part that is scrolled into view. */
  if (![structure isEqualToString: _structure])
    {
      NSString *focus = [self pathOfFocus];
      [self forgetControls];
      ASSIGN(_sections, sections);
      ASSIGNCOPY(_structure, structure);
      [self buildControls];
      [self layoutControls];
      if (focus != nil)
        [[_panel window] makeFirstResponder: [self controlAtPath: focus]];
    }
  [self showValuesExceptIn: nil];
}

/* The value all targets share, or nil when they differ. */
- (id)commonValueOfRow:(VEInspectorRow *)row
{
  id common = nil;
  for (id target in [self targets])
    {
      id value = row.value(target);
      if (common == nil)
        common = value;
      else if ([value isKindOfClass: [NSNumber class]]
               && [common isKindOfClass: [NSNumber class]]
               && fabs([value doubleValue] - [common doubleValue]) < 1.0e-6)
        continue;
      else if (![value isEqual: common])
        return nil;
    }
  return common;
}

- (BOOL)rowIsAtDefault:(VEInspectorRow *)row
{
  if (row.defaultValue == nil || row.value == nil || !row.enabled)
    return YES;
  id value = [self commonValueOfRow: row];
  if ([value isKindOfClass: [NSNumber class]]
      && [row.defaultValue isKindOfClass: [NSNumber class]])
    return fabs([value doubleValue] - [row.defaultValue doubleValue])
             < 1.0e-6;
  return [value isEqual: row.defaultValue];
}

- (void)showValuesExceptIn:(id)control
{
  for (VEInspectorSection *section in _sections)
    {
      BOOL resettable = NO;
      for (VEInspectorRow *row in section.rows)
        {
          if (row.value != nil)
            [row showValue: [self commonValueOfRow: row] exceptIn: control];
          if (row.reasonAgainst != nil)
            {
              [self showReasonAgainstRow: row];
            }
          resettable = resettable || ![self rowIsAtDefault: row];
        }
      NSArray<NSView *> *header = _headers[section.identifier];
      if ([header count] > VEInspectorHeaderReset)
        {
          /* A row of dimmed buttons down the side says nothing. */
          [(NSButton *)header[VEInspectorHeaderReset] setEnabled: resettable];
          [header[VEInspectorHeaderReset] setHidden: !resettable];
        }
    }
}

#pragma mark - Sections

- (VEInspectorSection *)sectionNamed:(NSString *)identifier
{
  for (VEInspectorSection *section in _sections)
    if ([section.identifier isEqualToString: identifier])
      return section;
  return nil;
}

- (BOOL)isOpen:(VEInspectorSection *)section
{
  NSNumber *open = [[NSUserDefaults standardUserDefaults]
    dictionaryForKey: kOpenSectionsKey][section.identifier];
  return open != nil ? [open boolValue] : section.startsOpen;
}

- (BOOL)isSectionOpen:(NSString *)identifier
{
  VEInspectorSection *section = [self sectionNamed: identifier];
  return section != nil && [self isOpen: section];
}

- (void)setSection:(NSString *)identifier open:(BOOL)open
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *sections = [NSMutableDictionary dictionaryWithDictionary:
    [defaults dictionaryForKey: kOpenSectionsKey] ?: @{}];
  sections[identifier] = @(open);
  [defaults setObject: sections forKey: kOpenSectionsKey];
  [self refresh];
}

- (void)revealSection:(NSString *)identifier
{
  if (![self isSectionOpen: identifier])
    [self setSection: identifier open: YES];
  CGFloat top = 0.0, bottom = 0.0;
  BOOL found = NO;
  for (VEInspectorSection *section in _sections)
    {
      CGFloat y = NSMaxY([_headers[section.identifier]
                           [VEInspectorHeaderTriangle] frame]);
      if (found && section.parentIdentifier == nil)
        {
          bottom = y;
          break;
        }
      if ([section.identifier isEqualToString: identifier])
        {
          top = y;
          found = YES;
        }
    }
  if (!found)
    return;
  CGFloat height = MIN(top - bottom, NSHeight([_contentView visibleRect]));
  [_contentView scrollRectToVisible:
    NSMakeRect(0.0, top - height, NSWidth([_contentView frame]), height)];
}

- (NSString *)sectionOfHeaderControl:(id)control
{
  for (NSString *identifier in _headers)
    if ([_headers[identifier] indexOfObjectIdenticalTo: control]
        != NSNotFound)
      return identifier;
  return nil;
}

- (void)toggleSection:(id)sender
{
  NSString *identifier = [self sectionOfHeaderControl: sender];
  if (identifier == nil)
    return;
  [self finishTyping];
  /* The button goes away with the change, and is still handling the click
   * or the key that pressed it. */
  [self performSelector: @selector(toggleSectionNamed:)
             withObject: identifier
             afterDelay: 0.0];
}

- (void)toggleSectionNamed:(NSString *)identifier
{
  [self setSection: identifier open: ![self isSectionOpen: identifier]];
}

- (void)resetSection:(id)sender
{
  VEInspectorSection *section =
    [self sectionNamed: [self sectionOfHeaderControl: sender]];
  NSMutableArray<VEInspectorRow *> *changes = [NSMutableArray array];
  NSMutableArray<VECommand *> *commands = [NSMutableArray array];
  for (VEInspectorRow *row in section.rows)
    {
      if ([self rowIsAtDefault: row])
        continue;
      if (row.clipsCommand != nil)
        {
          [commands addObject:
            row.clipsCommand(_clips, row.defaultValue, nil)];
          continue;
        }
      if (row.reset != nil || row.change != nil)
        {
          [changes addObject: row];
          continue;
        }
      for (id target in [self targets])
        {
          VECommand *command = row.command(target, row.defaultValue);
          if (command != nil)
            [commands addObject: command];
        }
    }
  if ([changes count] > 0)
    for (VEClip *clip in _clips)
      [commands addObject:
        [self commandForClip: clip named: _(@"Reset") key: nil
                    mutation: ^(VEClip *target) {
                      for (VEInspectorRow *row in changes)
                        if (row.reset != nil)
                          row.reset(target);
                        else
                          row.change(target, row.defaultValue);
                    }]];
  [self runCommands: commands named: _(@"Reset")];
}

#pragma mark - Editing

- (VECommand *)commandForClip:(VEClip *)clip
                        named:(NSString *)name
                          key:(NSString *)key
                     mutation:(void (^)(VEClip *clip))mutation
{
  VEClipStateCommand *command =
    [[VEClipStateCommand alloc]
        initWithTimeline: _document.project.timeline
                  clipID: clip.uniqueID
                    name: name
                mutation: mutation];
  command.coalescingKey = key;
  return [command autorelease];
}

- (void)runCommands:(NSArray<VECommand *> *)commands named:(NSString *)name
{
  VECommand *command = [commands firstObject];
  if ([commands count] > 1)
    command = [[[VEGroupCommand alloc] initWithName: name
                                           commands: commands] autorelease];
  if (command == nil || ![_document.commandStack executeCommand: command])
    NSBeep();
  [self followChange];
}

- (void)changeClipsNamed:(NSString *)name
                mutation:(void (^)(VEClip *clip))mutation
{
  NSMutableArray *commands = [NSMutableArray array];
  for (VEClip *clip in _clips)
    [commands addObject: [self commandForClip: clip named: name key: nil
                                     mutation: mutation]];
  [self runCommands: commands named: name];
}

- (void)forgetPendingChange
{
  for (NSString *step in @[ @"showPicture", @"finishChange" ])
    [NSObject cancelPreviousPerformRequestsWithTarget: self
                                             selector: NSSelectorFromString(step)
                                               object: nil];
}

/* While a slider is held down only the picture follows. The run loop is in
 * its default mode again once the slider is let go: then the undo step is
 * complete, and the timeline and the rows catch up. */
- (void)followChange
{
  [self forgetPendingChange];
  [self performSelector: @selector(showPicture)
             withObject: nil
             afterDelay: 0.0
                inModes: @[ NSEventTrackingRunLoopMode ]];
  [self performSelector: @selector(finishChange) withObject: nil
             afterDelay: 0.0];
}

- (void)showPicture
{
  if ([_clips count] == 0)
    return;
  [_document.timelineController syncEngineWithTimeline];
  ViewerController *viewer = _document.viewerController;
  [viewer renderAtPosition: [viewer position]];
}

- (void)finishChange
{
  [self forgetPendingChange];
  [_document.commandStack endCoalescing];
  [_document.timelineController refreshAfterModelChange: self];
  [self refresh];
  ViewerController *viewer = _document.viewerController;
  if ([_clips count] > 0)
    [viewer renderAtPosition: [viewer position]];
}

- (void)valueChanged:(id)sender
{
  VEInspectorRow *row = [self rowOfControl: sender];
  if (row == nil)
    return;
  /* Leaving a field sends its action, too. */
  if (sender == row.field && ![row fieldWasEdited])
    return;

  id value = [row valueFromControl: sender];
  NSMutableArray *commands = [NSMutableArray array];
  if (value != nil
      && ([value isEqual: [self commonValueOfRow: row]]
          || (row.intercept != nil && row.intercept(value))))
    {
      [self showValuesExceptIn: nil];
      return;
    }
  if (value != nil && row.clipsCommand != nil)
    [commands addObject: row.clipsCommand(_clips, value, row.identifier)];
  else if (value != nil)
    for (id target in [self targets])
      {
        VECommand *command = row.command != nil
          ? row.command(target, value)
          : [self commandForClip: target named: row.undoName
                             key: row.identifier
                        mutation: ^(VEClip *clip) {
                          row.change(clip, value);
                        }];
        if (command != nil)
          [commands addObject: command];
      }
  if ([commands count] == 0)
    {
      /* Nothing is guessed at: the row says again what is the case. */
      NSBeep();
      [self showValuesExceptIn: nil];
      return;
    }
  [self runCommands: commands named: row.undoName];
  [self showValuesExceptIn: sender];
}

- (void)buttonPressed:(id)sender
{
  VEInspectorRow *row = [self rowOfControl: sender];
  /* The action may take the row away. */
  [[row retain] autorelease];
  [row performActionOfButton: sender];
}

#pragma mark - Notes

- (void)textDidChange:(NSNotification *)notification
{
  NSTextView *text = [notification object];
  VEInspectorRow *row = [self rowOfControl: text];
  if (row == nil)
    return;
  VECommand *command = row.command(_document.project,
                                   [row valueFromControl: text]);
  [_document.commandStack executeCommand: command];
}

/* Everything typed in one go is one step. */
- (void)textDidEndEditing:(NSNotification *)notification
{
  (void)notification;
  [_document.commandStack endCoalescing];
}

#pragma mark - Building

- (void)buildInterface
{
  /* A video clip shows more rows than fit in the window, so the rows
   * scroll instead of being cut off; the scroller gets its own strip so it
   * never covers the right edge of the rows. */
  NSSize panelSize =
    [NSScrollView frameSizeForContentSize: NSMakeSize(kInspectorWidth, 400)
                    hasHorizontalScroller: NO
                      hasVerticalScroller: YES
                               borderType: NSNoBorder];
  _panel = [[NSScrollView alloc] initWithFrame:
    NSMakeRect(0, 0, panelSize.width, panelSize.height)];
  [_panel setHasVerticalScroller: YES];
  [_panel setHasHorizontalScroller: NO];
  [_panel setAutohidesScrollers: YES];
  [_panel setVerticalLineScroll: kLineScroll];
  [_panel setBackgroundColor: [NSColor windowBackgroundColor]];
  /* The split view gives the pane less width than requested (its dividers
   * take a share), so the scroll view follows the pane's width; otherwise
   * the scroller would stick out of the pane and be cut off. */
  [_panel setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

  /* The scroll view paints the ground the rows stand on. */
  _contentView = [[NSView alloc] initWithFrame:
    NSMakeRect(0, 0, kInspectorWidth, [_panel contentSize].height)];
  [_panel setDocumentView: _contentView];
  /* Copying what is on the screen also copies what was waiting to be drawn
   * again, such as rows that just moved, and leaves pieces of them. */
  [[_panel contentView] setCopiesOnScroll: NO];

  NSClipView *clipView = [_panel contentView];
  [clipView setPostsFrameChangedNotifications: YES];
  [[NSNotificationCenter defaultCenter]
    addObserver: self
       selector: @selector(visibleAreaDidResize:)
           name: NSViewFrameDidChangeNotification
         object: clipView];
}

- (void)visibleAreaDidResize:(NSNotification *)notification
{
  (void)notification;
  [self layoutControls];
}

- (void)forgetControls
{
  for (VEInspectorSection *section in _sections)
    for (VEInspectorRow *row in section.rows)
      [row forgetControls];
  for (NSString *identifier in _headers)
    for (NSView *view in _headers[identifier])
      {
        if ([view isKindOfClass: [NSControl class]])
          [(NSControl *)view setTarget: nil];
        [view removeFromSuperview];
      }
  [_headers removeAllObjects];
  DESTROY(_structure);
}

- (NSButton *)addHeaderButtonWithTitle:(NSString *)title action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];
  [button setButtonType: NSMomentaryPushButton];
  [button setTitle: title];
  [button setTarget: self];
  [button setAction: action];
  [_contentView addSubview: button];
  return [button autorelease];
}

- (void)buildHeaderOfSection:(VEInspectorSection *)section open:(BOOL)open
{
  /* The title belongs to the triangle, which alone is a small thing to
   * aim at. */
  NSButton *triangle =
    [self addHeaderButtonWithTitle: section.title
                            action: @selector(toggleSection:)];
  [triangle setBordered: NO];
  [triangle setImage: [NSImage imageNamed: open ? @"common_ArrowDown"
                                                : @"common_ArrowRight"]];
  [triangle setImagePosition: NSImageLeft];
  [triangle setAlignment: NSLeftTextAlignment];
  [triangle setFont: section.parentIdentifier == nil
              ? [NSFont boldSystemFontOfSize: 12]
              : [NSFont systemFontOfSize: 11]];
  [triangle setToolTip: open ? _(@"Hide this section")
                             : _(@"Show this section")];

  NSMutableArray *views = [NSMutableArray arrayWithObject: triangle];
  for (VEInspectorRow *row in section.rows)
    if (row.defaultValue != nil && open)
      {
        NSButton *reset = [self addHeaderButtonWithTitle: _(@"Reset")
                                      action: @selector(resetSection:)];
        [reset setBezelStyle: [VELook pushButtonBezelStyle]];
        [[reset cell] setControlSize: NSSmallControlSize];
        [reset setFont: [NSFont systemFontOfSize:
          [NSFont systemFontSizeForControlSize: NSSmallControlSize]]];
        [reset sizeToFit];
        [reset setHidden: YES];
        [reset setToolTip:
          _(@"Set everything in this section back to how it was at first")];
        [views addObject: reset];
        break;
      }
  _headers[section.identifier] = views;
}

- (void)buildControls
{
  for (VEInspectorSection *section in _sections)
    {
      BOOL open = [self isOpen: section];
      if (section.parentIdentifier == nil
          || [self isSectionOpen: section.parentIdentifier])
        [self buildHeaderOfSection: section open: open];
      else
        open = NO;
      if (open)
        for (VEInspectorRow *row in section.rows)
          [row buildControlsInView: _contentView
                            target: self
                       valueAction: @selector(valueChanged:)
                      buttonAction: @selector(buttonPressed:)];
    }
}

/* Lays the rows out from the top of what is visible. The document view is
 * as high as they need, and as wide as what is visible, never wider: under
 * a fractional scale factor the clip view is narrower than asked for by a
 * fraction, and a document that sticks out under the scroller leaves a
 * seam there that every redisplay blends again. */
- (void)layoutControls
{
  NSClipView *clipView = [_panel contentView];
  NSRect visible = [clipView bounds];
  CGFloat width = NSWidth(visible) - 2 * kMargin;
  /* Keeps what the user was looking at in place. */
  CGFloat scrolledFromTop =
    NSHeight([_contentView frame]) - NSMaxY(visible);

  /* One column for all labels, as wide as the longest: translations can be
   * much longer than the English words. */
  CGFloat labelWidth = 0.0;
  for (VEInspectorSection *section in _sections)
    for (VEInspectorRow *row in section.rows)
      labelWidth = MAX(labelWidth, [row labelWidth]);

  /* Once to learn the height, once to place everything in it. */
  CGFloat height = 0.0;
  for (int pass = 0; pass < 2; pass++)
    {
      CGFloat y = height - kMargin;
      for (VEInspectorSection *section in _sections)
        {
          NSArray<NSView *> *header = _headers[section.identifier];
          if (header == nil)
            continue;
          BOOL first = section == [_sections firstObject];
          BOOL within = section.parentIdentifier != nil;
          if (!first)
            y -= within ? 0.0 : kSectionGap;
          y -= kHeaderHeight;
          CGFloat titleWidth = width;
          if ([header count] > VEInspectorHeaderReset)
            {
              CGFloat resetWidth =
                NSWidth([header[VEInspectorHeaderReset] frame]);
              titleWidth -= resetWidth;
              [header[VEInspectorHeaderReset] setFrame:
                NSMakeRect(kMargin + titleWidth,
                           y + floor((kHeaderHeight - kResetHeight) / 2.0),
                           resetWidth, kResetHeight)];
              titleWidth -= kResetGap;
            }
          /* No wider than the title: what a button without a border clears
           * around itself would cut into its neighbour. */
          titleWidth = MIN(titleWidth, ceil(
            [[(NSButton *)header[VEInspectorHeaderTriangle] cell]
               cellSize].width) + 4.0);
          [header[VEInspectorHeaderTriangle] setFrame:
            NSMakeRect(kMargin, y, titleWidth, kHeaderHeight)];
          y -= 6.0;
          if (![self isOpen: section])
            continue;
          VEInspectorRow *above = nil;
          for (VEInspectorRow *row in section.rows)
            {
              /* A column of check boxes ends here. */
              if (above.kind == VEInspectorRowCheckbox
                  && row.kind != VEInspectorRowCheckbox)
                y -= kCheckboxColumnGap;
              y = [row layoutBelow: y left: kMargin width: width
                        labelWidth: labelWidth];
              above = row;
            }
        }
      if (pass == 0)
        height = MAX(NSHeight(visible), kMargin - y);
    }

  [_contentView setFrameSize: NSMakeSize(NSWidth(visible), height)];
  CGFloat hidden = height - NSHeight(visible);
  [clipView scrollToPoint:
    NSMakePoint(0.0, MAX(0.0, MIN(hidden, hidden - scrolledFromTop)))];
  [_panel reflectScrolledClipView: clipView];
  [_contentView setNeedsDisplay: YES];
}

@end

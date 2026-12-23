/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESuggestionDialog.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"

static const CGFloat kWidth = 440.0;
static const CGFloat kListHeight = 110.0;

@implementation VESuggestionDialog
{
  NSWindow *_window;
  NSTextField *_textLabel;
  NSTableView *_table;
  NSPopUpButton *_popup;
  NSButton *_confirm;
  NSArray<NSString *> *_shown;
  NSMutableIndexSet *_wanted;
  NSInteger _choice;
}

@synthesize choice = _choice;

- (void)setChoice:(NSInteger)choice
{
  _choice = choice;
  [_popup selectItemAtIndex: choice];
}

- (instancetype)initWithTitle:(NSString *)title
                  choiceLabel:(NSString *)label
                      choices:(NSArray<NSString *> *)choices
                      toolTip:(NSString *)toolTip
                 confirmTitle:(NSString *)confirmTitle
{
  return [self initWithTitle: title choiceLabel: label choices: choices
                     toolTip: toolTip confirmTitle: confirmTitle more: @[]];
}

+ (CGFloat)contentWidth
{
  return kWidth - 2.0 * METRICS_CONTENT_SIDE_MARGIN;
}

- (instancetype)initWithTitle:(NSString *)title
                  choiceLabel:(NSString *)label
                      choices:(NSArray<NSString *> *)choices
                      toolTip:(NSString *)toolTip
                 confirmTitle:(NSString *)confirmTitle
                         more:(NSArray<NSView *> *)views
{
  self = [super init];
  if (self != nil)
    {
      _wanted = [NSMutableIndexSet new];
      _shown = [NSArray new];
      _window = [[NSWindow alloc]
        initWithContentRect: NSMakeRect(0, 0, kWidth, 200)
                  styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                    backing: NSBackingStoreBuffered
                      defer: YES];
      [_window setTitle: title];
      [_window setReleasedWhenClosed: NO];
      [_window setDelegate: (id)self];
      [self buildWithLabel: label choices: choices toolTip: toolTip
              confirmTitle: confirmTitle more: views];
    }
  return self;
}

- (void)dealloc
{
  [_window setDefaultButtonCell: nil];
  [_window setDelegate: nil];
  [_table setDataSource: nil];
  [_table setDelegate: nil];
  [_window release];
  [_shown release];
  [_wanted release];
  [_text release];
  [_lines release];
  [_show release];
  [_summary release];
  [_startsWanted release];
  [super dealloc];
}

- (NSTableColumn *)columnWithIdentifier:(NSString *)identifier
                                  width:(CGFloat)width
{
  NSTableColumn *column = [[[NSTableColumn alloc]
    initWithIdentifier: identifier] autorelease];
  [column setWidth: width];
  [_table addTableColumn: column];
  return column;
}

- (void)buildWithLabel:(NSString *)label
               choices:(NSArray<NSString *> *)choices
               toolTip:(NSString *)toolTip
          confirmTitle:(NSString *)confirmTitle
                  more:(NSArray<NSView *> *)views
{
  CGFloat inner = [VESuggestionDialog contentWidth];
  VEDialogLayout *layout = [[[VEDialogLayout alloc]
    initWithView: [_window contentView] left: METRICS_CONTENT_SIDE_MARGIN
      labelWidth: [VEDialogLayout widthOfLabels: @[ label ]]] autorelease];
  _textLabel = [VEDialogLayout valueLabelWithString: @"" width: inner];
  [layout addFullWidthView: _textLabel];

  NSScrollView *scroll = [[[NSScrollView alloc]
    initWithFrame: NSMakeRect(0, 0, inner, kListHeight)] autorelease];
  [scroll setHasVerticalScroller: YES];
  [scroll setBorderType: NSBezelBorder];
  NSSize size = [scroll contentSize];
  _table = [[[NSTableView alloc]
    initWithFrame: NSMakeRect(0, 0, size.width, size.height)] autorelease];
  [_table setHeaderView: nil];
  [_table setRowHeight: 20.0];
  [_table setToolTip: _(@"Select a line to see that place. Only lines with a "
                        @"check mark are used.")];
  NSButtonCell *box = [[NSButtonCell new] autorelease];
  [box setButtonType: NSSwitchButton];
  [box setTitle: @""];
  [box setImagePosition: NSImageOnly];
  NSTableColumn *on = [self columnWithIdentifier: @"on" width: 26.0];
  [on setDataCell: box];
  [on setEditable: YES];
  [[self columnWithIdentifier: @"line" width: size.width - 32.0]
    setEditable: NO];
  [_table setDataSource: (id)self];
  [_table setDelegate: (id)self];
  [scroll setDocumentView: _table];
  [layout addFullWidthView: scroll];

  _popup = [VEDialogLayout popUpButtonWithItems: choices width: 180.0];
  [_popup setTarget: self];
  [_popup setAction: @selector(changeChoice:)];
  [_popup setToolTip: toolTip];
  [layout addRowWithLabel: label controls: @[ _popup ]];
  for (NSView *view in views)
    [layout addFullWidthView: view];

  _confirm = [VEDialogLayout pushButtonWithTitle: confirmTitle target: self
                                          action: @selector(confirm:)];
  [_confirm setKeyEquivalent: @"\r"];
  [_confirm setToolTip: _(@"Changes the places with a check mark. Undo takes "
                          @"all of it back at once.")];
  NSButton *cancel = [VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                                  target: self
                                                  action: @selector(cancel:)];
  [cancel setKeyEquivalent: @"\e"];
  [layout finishInWindow: _window buttons: @[ _confirm, cancel ]];
}

- (NSWindow *)window
{
  return _window;
}

- (void)setText:(NSString *)text
{
  if (text == _text)
    return;
  [_text release];
  _text = [text copy];
  [_textLabel setStringValue: text ?: @""];
}

- (void)reload
{
  [_shown release];
  _shown = [(_lines != nil ? _lines(_choice) : @[]) copy];
  [_wanted removeAllIndexes];
  for (NSUInteger i = 0; i < [_shown count]; i++)
    if (_startsWanted == nil || _startsWanted(i))
      [_wanted addIndex: i];
  [_table reloadData];
  [self updateConfirm];
}

- (void)deliver:(void (^)(void))block
{
  [self performSelectorOnMainThread: @selector(runBlock:)
                         withObject: [[block copy] autorelease]
                      waitUntilDone: NO
                              modes: @[ NSDefaultRunLoopMode,
                                        NSModalPanelRunLoopMode ]];
}

- (void)runBlock:(void (^)(void))block
{
  block();
}

- (void)updateConfirm
{
  [_confirm setEnabled: [_wanted count] > 0];
  if (_summary != nil)
    self.text = _summary(_wanted);
}

- (void)changeChoice:(id)sender
{
  (void)sender;
  _choice = [_popup indexOfSelectedItem];
  [self reload];
}

/* The modal session looks whether it was stopped only after an event, and
 * for an event only when its wait returns. Stopped from a button that is
 * what happens; stopped from a timer, the wait of the released GNUstep goes
 * on unless another timer ends it. */
- (void)endWithCode:(NSInteger)code
{
  [NSApp stopModalWithCode: code];
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
                                       location: NSZeroPoint
                                  modifierFlags: 0
                                      timestamp: 0
                                   windowNumber: [_window windowNumber]
                                        context: nil
                                        subtype: 0 data1: 0 data2: 0]
           atStart: NO];
  [[NSRunLoop currentRunLoop] addTimer:
    [NSTimer timerWithTimeInterval: 0.05 target: [NSNull null]
                          selector: @selector(self) userInfo: nil
                           repeats: NO]
    forMode: NSModalPanelRunLoopMode];
}

- (void)confirm:(id)sender
{
  (void)sender;
  [self endWithCode: 1];
}

- (void)cancel:(id)sender
{
  (void)sender;
  [self endWithCode: 0];
}

- (BOOL)windowShouldClose:(id)sender
{
  (void)sender;
  [self endWithCode: 0];
  return NO;
}

- (NSIndexSet *)runModalForWindow:(NSWindow *)window
{
  NSRect frame = [window frame];
  [_window setFrameOrigin:
    NSMakePoint(NSMidX(frame) - NSWidth([_window frame]) / 2.0,
                MAX(NSMinY(frame), NSMinY([[window screen] visibleFrame])))];
  [self reload];
  [_window makeKeyAndOrderFront: nil];
  NSInteger code = [NSApp runModalForWindow: _window];
  [_window orderOut: nil];
  return code == 1 ? [[_wanted copy] autorelease] : nil;
}

#pragma mark - The list

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  (void)table;
  return [_shown count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  (void)table;
  if (row < 0 || row >= (NSInteger)[_shown count])
    return nil;
  return [[column identifier] isEqualToString: @"on"]
    ? (id)@([_wanted containsIndex: row]) : _shown[row];
}

- (void)tableView:(NSTableView *)table
   setObjectValue:(id)value
   forTableColumn:(NSTableColumn *)column
              row:(NSInteger)row
{
  (void)table;
  (void)column;
  if ([value boolValue])
    [_wanted addIndex: row];
  else
    [_wanted removeIndex: row];
  [self updateConfirm];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  (void)notification;
  NSInteger row = [_table selectedRow];
  if (row >= 0 && row < (NSInteger)[_shown count] && _show != nil)
    _show(row);
}

@end

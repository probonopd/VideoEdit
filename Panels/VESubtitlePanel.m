/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VESubtitlePanel.h"

#import "VideoDocument.h"
#import "VEProject.h"
#import "VESubtitle.h"
#import "VETimecode.h"
#import "VECommandStack.h"
#import "VEAssetCommands.h"
#import "TimelineController.h"
#import "ViewerController.h"
#import "VEDialogLayout.h"
#import "VEUtilityPanel.h"
#import "AppearanceMetrics.h"

static const CGFloat kPanelWidth = 520.0;
static const CGFloat kListHeight = 220.0;
static const CGFloat kTimeWidth = 90.0;
/* What a new subtitle lasts until it is given its own end. */
static const double kDefaultDuration = 2.0;

@implementation VESubtitlePanel

+ (instancetype)sharedPanel
{
  static VESubtitlePanel *shared = nil;
  if (shared == nil)
    shared = [[VESubtitlePanel alloc] init];
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil)
    [self build];
  return self;
}

- (void)dealloc
{
  [_window release];
  [super dealloc];
}

- (double)projectFPS
{
  double fps = _document.project.settings.fps;
  return fps > 0.0 ? fps : 25.0;
}

- (NSArray<VESubtitle *> *)subtitles
{
  return _document.project.subtitles ?: @[];
}

- (void)build
{
  _window = [[VEUtilityPanel alloc]
    initWithContentRect: NSMakeRect(0, 0, kPanelWidth, 380)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: YES];
  [_window setTitle: _(@"Subtitles")];
  [_window setReleasedWhenClosed: NO];
  /* A panel, so that Escape closes it; it stays when another application
   * comes to the front. */
  [_window setHidesOnDeactivate: NO];

  NSView *content = [_window contentView];
  VEDialogLayout *layout =
    [[VEDialogLayout alloc] initWithView: content
                                    left: METRICS_CONTENT_SIDE_MARGIN
                              labelWidth: 60];
  CGFloat innerWidth = kPanelWidth - METRICS_CONTENT_SIDE_MARGIN * 2;

  NSScrollView *scroll = [[NSScrollView alloc]
    initWithFrame: NSMakeRect(0, 0, innerWidth, kListHeight)];
  [scroll setHasVerticalScroller: YES];
  [scroll setAutohidesScrollers: YES];
  [scroll setBorderType: NSBezelBorder];

  NSSize listSize = [scroll contentSize];
  _tableView = [[NSTableView alloc]
    initWithFrame: NSMakeRect(0, 0, listSize.width, listSize.height)];
  [_tableView setDelegate: (id<NSTableViewDelegate>) self];
  [_tableView setDataSource: (id<NSTableViewDataSource>) self];
  [_tableView setRowHeight: 20];
  NSDictionary *titles = @{ @"start": _(@"Start"), @"end": _(@"End"),
                            @"text": _(@"Text") };
  for (NSString *name in @[ @"start", @"end", @"text" ])
    {
      BOOL isText = [name isEqualToString: @"text"];
      NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: name];
      [[column headerCell] setStringValue: titles[name]];
      [column setWidth: isText ? listSize.width - 2 * (kTimeWidth + 4.0) - 4.0
                               : kTimeWidth];
      [column setEditable: NO];
      [_tableView addTableColumn: column];
      [column release];
    }
  [scroll setDocumentView: _tableView];
  [_tableView release];
  [layout addFullWidthView: scroll];
  _emptyNote = [VEDialogLayout transparentLabelWithString:
    _(@"No subtitles yet. Type the words below and click Add at Playhead.")];
  [_emptyNote setTextColor: [NSColor secondaryLabelColor]];
  [scroll release];

  _startField = [VEDialogLayout textFieldWithWidth: 110];
  [_startField setTarget: self];
  [_startField setAction: @selector(timesEdited:)];
  _endField = [VEDialogLayout textFieldWithWidth: 110];
  [_endField setTarget: self];
  [_endField setAction: @selector(timesEdited:)];
  [layout addRowWithLabel: _(@"Start:") controls: @[ _startField,
    [VEDialogLayout labelWithString: _(@"End:")], _endField ]];

  _textField = [VEDialogLayout textFieldWithWidth: innerWidth - 70];
  [_textField setTarget: self];
  [_textField setAction: @selector(textEdited:)];
  [layout addRowWithLabel: _(@"Text:") controls: @[ _textField ]];

  /* Leaving a field takes over what was typed, like Return does. */
  for (NSTextField *field in @[ _startField, _endField, _textField ])
    [[field cell] setSendsActionOnEndEditing: YES];

  NSButton *addButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Add at Playhead")
                                 target: self
                                 action: @selector(addAtPlayhead:)];
  _removeButton =
    [VEDialogLayout pushButtonWithTitle: _(@"Remove")
                                 target: self
                                 action: @selector(removeSelected:)];
  [scroll setToolTip:
    _(@"Every subtitle with its times; choose one to change it")];
  [_startField setToolTip: _(@"When the subtitle appears")];
  [_endField setToolTip: _(@"When the subtitle disappears")];
  [_textField setToolTip: _(@"What the chosen subtitle says")];
  [addButton setToolTip:
    _(@"Adds the words above as a new subtitle that begins at the playhead")];
  [_removeButton setToolTip: _(@"Take the chosen subtitle out")];
  [layout finishInWindow: _window
                 buttons: @[ addButton, _removeButton ]];
  [content addSubview: _emptyNote];
  NSRect list = [scroll frame];
  NSSize note = [_emptyNote frame].size;
  [_emptyNote setFrameOrigin:
    NSMakePoint(floor(NSMidX(list) - note.width / 2.0),
                floor(NSMidY(list) - note.height / 2.0))];
  [layout release];
}

#pragma mark - The list

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  (void)tableView;
  return (NSInteger) [[self subtitles] count];
}

- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  (void)tableView;
  NSArray<VESubtitle *> *subtitles = [self subtitles];
  if (row < 0 || row >= (NSInteger) [subtitles count])
    return @"";
  VESubtitle *subtitle = subtitles[row];
  NSString *name = [column identifier];
  if ([name isEqualToString: @"text"])
    {
      return [subtitle.text stringByReplacingOccurrencesOfString: @"\n"
                                                      withString: @" "] ?: @"";
    }
  return [VETimecode stringFromSeconds: [name isEqualToString: @"start"]
                                          ? subtitle.startTime : subtitle.endTime
                                   fps: [self projectFPS]];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  (void)notification;
  [self showSelection];
}

- (void)showSelection
{
  NSInteger row = [_tableView selectedRow];
  NSArray<VESubtitle *> *subtitles = [self subtitles];
  BOOL chosen = row >= 0 && row < (NSInteger) [subtitles count];
  [_emptyNote setHidden: [subtitles count] > 0];
  /* A new subtitle begins at the playhead, so without one that is chosen
   * there is only its text to type. */
  [_startField setEnabled: chosen];
  [_endField setEnabled: chosen];
  [_removeButton setEnabled: chosen];
  if (!chosen)
    {
      [_textField setStringValue: @""];
      [_startField setStringValue: @""];
      [_endField setStringValue: @""];
      return;
    }
  VESubtitle *subtitle = subtitles[row];
  [_textField setStringValue: subtitle.text ?: @""];
  [_startField setStringValue:
    [VETimecode stringFromSeconds: subtitle.startTime fps: [self projectFPS]]];
  [_endField setStringValue:
    [VETimecode stringFromSeconds: subtitle.endTime fps: [self projectFPS]]];
}

- (void)reload
{
  [_tableView reloadData];
  [self showSelection];
}

#pragma mark - Changing them

/* Every change replaces the whole list in one command, which keeps undo
 * simple and the list always in the order it is shown in. */
- (void)applyList:(NSArray<VESubtitle *> *)subtitles name:(NSString *)name
{
  if (_document == nil)
    return;
  VESetSubtitlesCommand *cmd =
    [[VESetSubtitlesCommand alloc] initWithProject: _document.project
                                         subtitles: subtitles
                                              name: name];
  [_document.commandStack executeCommand: cmd];
  [cmd release];
  [_document.timelineController syncEngineWithTimeline];
  [_document.viewerController
    showTimelineAtTime: [_document.viewerController position]];
  [self reload];
}

- (NSMutableArray<VESubtitle *> *)mutableSubtitles
{
  NSMutableArray<VESubtitle *> *copy = [NSMutableArray array];
  for (VESubtitle *subtitle in [self subtitles])
    [copy addObject: [[subtitle copy] autorelease]];
  return copy;
}

- (void)addSubtitleAtTime:(double)time
{
  [self addSubtitleAtTime: time text: @""];
}

- (void)addSubtitleAtTime:(double)time text:(NSString *)text
{
  NSMutableArray<VESubtitle *> *subtitles = [self mutableSubtitles];
  VESubtitle *added = [[VESubtitle subtitleWithStart: time
                                                 end: time + kDefaultDuration
                                                text: text] autorelease];
  NSString *addedID = [[added.uniqueID copy] autorelease];
  [subtitles addObject: added];
  [self applyList: subtitles name: _(@"Add Subtitle")];

  /* A line is put down to be written: select it and wait for its words.
   * The list is sorted by time, so it is found by its ID. */
  [self selectSubtitleWithID: addedID];
  [[_textField window] makeFirstResponder: _textField];
}

- (void)selectSubtitleWithID:(NSString *)subtitleID
{
  NSArray<VESubtitle *> *shown = [self subtitles];
  for (NSUInteger row = 0; row < [shown count]; row++)
    if ([shown[row].uniqueID isEqualToString: subtitleID])
      {
        [_tableView selectRowIndexes: [NSIndexSet indexSetWithIndex: row]
                byExtendingSelection: NO];
        [_tableView scrollRowToVisible: row];
        [self showSelection];
        return;
      }
}

- (void)removeSubtitleAtIndex:(NSInteger)index
{
  NSMutableArray<VESubtitle *> *subtitles = [self mutableSubtitles];
  if (index < 0 || index >= (NSInteger) [subtitles count])
    return;
  [subtitles removeObjectAtIndex: index];
  [self applyList: subtitles name: _(@"Remove Subtitle")];
}

- (void)setText:(NSString *)text forSubtitleAtIndex:(NSInteger)index
{
  NSMutableArray<VESubtitle *> *subtitles = [self mutableSubtitles];
  if (index < 0 || index >= (NSInteger) [subtitles count])
    return;
  subtitles[index].text = text ?: @"";
  [self applyList: subtitles name: _(@"Subtitle Text")];
}

- (void)setStart:(double)start end:(double)end
    forSubtitleAtIndex:(NSInteger)index
{
  NSMutableArray<VESubtitle *> *subtitles = [self mutableSubtitles];
  if (index < 0 || index >= (NSInteger) [subtitles count]
      || start < 0.0 || end <= start)
    return;
  subtitles[index].startTime = start;
  subtitles[index].endTime = end;
  [self applyList: subtitles name: _(@"Subtitle Times")];
}

#pragma mark - What the buttons do

- (void)addAtPlayhead:(id)sender
{
  (void)sender;
  /* What was typed is meant for the new one, unless it belongs to the one
   * that is chosen. */
  NSString *typed = [_tableView selectedRow] < 0
    ? [[[_textField stringValue] copy] autorelease] : @"";
  [self addSubtitleAtTime: [_document.timelineController playheadTime]
                     text: typed];
}

- (void)removeSelected:(id)sender
{
  (void)sender;
  [self removeSubtitleAtIndex: [_tableView selectedRow]];
}

- (void)textEdited:(id)sender
{
  (void)sender;
  NSInteger row = [_tableView selectedRow];
  if (row < 0 || row >= (NSInteger) [[self subtitles] count]
      || [[_textField stringValue]
           isEqualToString: [self subtitles][row].text ?: @""])
    return;
  [self setText: [_textField stringValue] forSubtitleAtIndex: row];
}

- (void)timesEdited:(id)sender
{
  (void)sender;
  /* The fields show whole frames: only a time that was changed counts. */
  NSInteger row = [_tableView selectedRow];
  if (row < 0 || row >= (NSInteger) [[self subtitles] count])
    return;
  VESubtitle *subtitle = [self subtitles][row];
  if ([[_startField stringValue] isEqualToString:
        [VETimecode stringFromSeconds: subtitle.startTime
                                  fps: [self projectFPS]]]
      && [[_endField stringValue] isEqualToString:
        [VETimecode stringFromSeconds: subtitle.endTime
                                  fps: [self projectFPS]]])
    return;
  double start = [VETimecode secondsFromString: [_startField stringValue]
                                           fps: [self projectFPS]];
  double end = [VETimecode secondsFromString: [_endField stringValue]
                                         fps: [self projectFPS]];
  if (start < 0.0 || end < 0.0)
    {
      /* A time that is not a time leaves the subtitle alone. */
      [self showSelection];
      return;
    }
  [self setStart: start end: end forSubtitleAtIndex: row];
}

- (void)close:(id)sender
{
  (void)sender;
  [_window orderOut: nil];
}

- (void)setDocument:(VideoDocument *)document
{
  _document = document;
  [self reload];
}

- (VideoDocument *)document
{
  return _document;
}

- (void)forgetDocument:(VideoDocument *)document
{
  if (_document == nil || _document != document)
    return;
  [self setDocument: nil];
  [_window orderOut: nil];
}

- (void)showForDocument:(VideoDocument *)document
{
  [self setDocument: document];
  [_window center];
  [_window makeKeyAndOrderFront: nil];
}

- (NSWindow *)window
{
  return _window;
}

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NewProjectDialogController.h"
#import "VEProjectTemplate.h"
#import "VEProject.h"
#import "AppearanceMetrics.h"

@interface NewProjectDialogController () <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation NewProjectDialogController

- (instancetype)init
{
  self = [super initWithWindow: nil];
  if (self != nil)
    {
      _templates = [VEProjectTemplate builtInTemplates];
      _selectedTemplate = _templates.firstObject;
    }
  return self;
}

- (void)runModal
{
  [self loadWindow];
  [NSApp beginSheet: [self window]
     modalForWindow: [NSApp mainWindow]
      modalDelegate: self
     didEndSelector: @selector(sheetDidEnd:returnCode:contextInfo:)
        contextInfo: nil];
}

- (void)sheetDidEnd:(NSWindow *)sheet returnCode:(NSInteger)returnCode contextInfo:(void *)contextInfo
{
  (void)sheet;
  (void)contextInfo;
  if (returnCode == NSAlertSecondButtonReturn)
    {
      _selectedTemplate = nil;
    }
  [[self window] orderOut: nil];
}

- (void)loadWindow
{
  [super loadWindow];

  NSRect contentRect = NSMakeRect(0, 0, 520, 380);
  NSWindow *win = [[NSWindow alloc] initWithContentRect: contentRect
                                             styleMask: NSTitledWindowMask | NSClosableWindowMask
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [self setWindow: win];
  [win release];

  [[self window] setTitle: @"New Project"];

  NSView *contentView = [[self window] contentView];

  NSTextField *titleLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, 340, 480, 24)];
  titleLabel.stringValue = @"Choose a Template";
  titleLabel.font = [NSFont boldSystemFontOfSize: 16];
  titleLabel.editable = NO;
  titleLabel.bordered = NO;
  titleLabel.backgroundColor = [NSColor clearColor];
  [contentView addSubview: titleLabel];
  [titleLabel release];

  NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, 70, 480, 260)];
  [scrollView setHasVerticalScroller: YES];
  [scrollView setBorderType: NSBezelBorder];

  _tableView = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 464, 260)];
  [_tableView setDataSource: self];
  [_tableView setDelegate: self];
  [_tableView setHeaderView: nil];
  [_tableView setRowHeight: 70];

  NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"template"];
  col.width = 464;
  [_tableView addTableColumn: col];
  [col release];

  [scrollView setDocumentView: _tableView];
  [contentView addSubview: scrollView];
  [scrollView release];

  [_tableView release];

  NSButton *cancelButton = [[NSButton alloc] initWithFrame: NSMakeRect(520 - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH * 2 - METRICS_BUTTON_HORIZ_INTERSPACE, METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT + 12)];
  [cancelButton setTitle: @"Cancel"];
  [cancelButton setTarget: self];
  [cancelButton setAction: @selector(cancelAction:)];
  [cancelButton setKeyEquivalent: @"\e"];
  [contentView addSubview: cancelButton];
  [cancelButton release];

  NSButton *createButton = [[NSButton alloc] initWithFrame: NSMakeRect(520 - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH, METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT + 12)];
  [createButton setTitle: @"Create"];
  [createButton setTarget: self];
  [createButton setAction: @selector(createAction:)];
  [createButton setKeyEquivalent: @"\r"];
  [contentView addSubview: createButton];
  [createButton release];
}

- (void)cancelAction:(id)sender
{
  (void)sender;
  _selectedTemplate = nil;
  [NSApp endSheet: [self window] returnCode: NSAlertSecondButtonReturn];
}

- (void)createAction:(id)sender
{
  (void)sender;
  [NSApp endSheet: [self window] returnCode: NSAlertFirstButtonReturn];
}

- (VEProject *)createProject
{
  return [_selectedTemplate newProject];
}

#pragma mark - NSTableViewDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  (void)tableView;
  return (NSInteger)[_templates count];
}

#pragma mark - NSTableViewDelegate

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
  (void)tableView;
  (void)tableColumn;

  VEProjectTemplate *tmpl = _templates[(NSUInteger)row];

  NSView *cellView = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 464, 70)];

  NSRect thumbRect = NSMakeRect(8, 8, 80, 54);
  NSBox *thumbBox = [[NSBox alloc] initWithFrame: thumbRect];
  [thumbBox setBoxType: NSBoxCustom];
  [thumbBox setBorderWidth: 1];
  [thumbBox setBorderColor: [NSColor grayColor]];
  [thumbBox setFillColor: [NSColor darkGrayColor]];
  [thumbBox setTitlePosition: NSNoTitle];
  NSTextField *placeholder = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 16, 40, 22)];
  placeholder.stringValue = [tmpl.name substringToIndex: 1];
  placeholder.font = [NSFont boldSystemFontOfSize: 18];
  placeholder.textColor = [NSColor whiteColor];
  placeholder.editable = NO;
  placeholder.bordered = NO;
  placeholder.backgroundColor = [NSColor clearColor];
  placeholder.alignment = NSCenterTextAlignment;
  [thumbBox addSubview: placeholder];
  [placeholder release];
  [cellView addSubview: thumbBox];
  [thumbBox release];

  NSRect nameRect = NSMakeRect(100, 40, 356, 20);
  NSTextField *nameLabel = [[NSTextField alloc] initWithFrame: nameRect];
  nameLabel.stringValue = tmpl.name;
  nameLabel.font = [NSFont boldSystemFontOfSize: 14];
  nameLabel.editable = NO;
  nameLabel.bordered = NO;
  nameLabel.backgroundColor = [NSColor clearColor];
  [cellView addSubview: nameLabel];
  [nameLabel release];

  NSRect descRect = NSMakeRect(100, 16, 356, 20);
  NSTextField *descLabel = [[NSTextField alloc] initWithFrame: descRect];
  descLabel.stringValue = tmpl.templateDescription;
  descLabel.font = [NSFont systemFontOfSize: 12];
  descLabel.textColor = [NSColor secondaryLabelColor];
  descLabel.editable = NO;
  descLabel.bordered = NO;
  descLabel.backgroundColor = [NSColor clearColor];
  [cellView addSubview: descLabel];
  [descLabel release];

  NSRect infoRect = NSMakeRect(360, 40, 96, 20);
  NSTextField *infoLabel = [[NSTextField alloc] initWithFrame: infoRect];
  infoLabel.stringValue = [NSString stringWithFormat: @"%dx%d @ %.0ffps",
                           tmpl.width, tmpl.height, tmpl.fps];
  infoLabel.font = [NSFont systemFontOfSize: 10];
  infoLabel.textColor = [NSColor tertiaryLabelColor];
  infoLabel.editable = NO;
  infoLabel.bordered = NO;
  infoLabel.backgroundColor = [NSColor clearColor];
  infoLabel.alignment = NSRightTextAlignment;
  [cellView addSubview: infoLabel];
  [infoLabel release];

  return [cellView autorelease];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  (void)notification;
  NSInteger row = [_tableView selectedRow];
  if (row >= 0 && (NSUInteger)row < [_templates count])
    {
      _selectedTemplate = _templates[(NSUInteger)row];
    }
}

@end

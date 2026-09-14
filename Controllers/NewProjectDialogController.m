/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NewProjectDialogController.h"
#import "VEProjectTemplate.h"
#import "VEProject.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"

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
  /* Not calling super: NSWindowController's implementation loads a nib,
   * and there is none for this code-built window (it raises on the nil
   * nib path). */

  /* Wide enough for the name, description and format of a template row;
   * the height follows from the content. */
  const CGFloat contentWidth = 520;
  const CGFloat listHeight = 260;
  const CGFloat innerWidth = contentWidth - METRICS_CONTENT_SIDE_MARGIN * 2;

  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, listHeight)
                                             styleMask: NSTitledWindowMask | NSClosableWindowMask
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [self setWindow: win];
  [win release];
  [win setTitle: @"New Project"];

  NSView *contentView = [win contentView];
  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: contentView
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: 0];
  [layout addGroupTitle: @"Choose a Template"];

  NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, innerWidth, listHeight)];
  [scrollView setHasVerticalScroller: YES];
  [scrollView setBorderType: NSBezelBorder];
  NSSize listSize = [scrollView contentSize];

  _tableView = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, listSize.width, listSize.height)];
  [_tableView setDataSource: self];
  [_tableView setDelegate: self];
  [_tableView setHeaderView: nil];
  [_tableView setRowHeight: 70];

  NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"template"];
  col.width = listSize.width;
  [_tableView addTableColumn: col];
  [col release];

  [scrollView setDocumentView: _tableView];
  [_tableView release];
  [layout addFullWidthView: scrollView];
  [scrollView release];

  NSButton *cancelButton = [VEDialogLayout pushButtonWithTitle: @"Cancel"
                                                        target: self
                                                        action: @selector(cancelAction:)];
  [cancelButton setKeyEquivalent: @"\e"];
  NSButton *createButton = [VEDialogLayout pushButtonWithTitle: @"Create"
                                                        target: self
                                                        action: @selector(createAction:)];
  [createButton setKeyEquivalent: @"\r"];

  [layout finishInWindow: win buttons: @[createButton, cancelButton]];
  [layout release];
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
  VEProjectTemplate *tmpl = _templates[(NSUInteger)row];
  CGFloat rowWidth = [tableColumn width];
  CGFloat rowHeight = [tableView rowHeight];

  NSView *cellView = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, rowWidth, rowHeight)];

  NSRect thumbRect = NSMakeRect(METRICS_SPACE_8, METRICS_SPACE_8,
                                80, rowHeight - METRICS_SPACE_8 * 2);
  NSBox *thumbBox = [[NSBox alloc] initWithFrame: thumbRect];
  [thumbBox setBoxType: NSBoxCustom];
  [thumbBox setBorderWidth: 1];
  [thumbBox setBorderColor: [NSColor grayColor]];
  [thumbBox setFillColor: [NSColor darkGrayColor]];
  [thumbBox setTitlePosition: NSNoTitle];
  /* Each label is added before it is resized or moved, see
   * -[VEDialogLayout placeRowWithLabel:controls:x:isToggle:]. */
  NSTextField *placeholder = [VEDialogLayout transparentLabelWithString: [tmpl.name substringToIndex: 1]];
  [thumbBox addSubview: placeholder];
  placeholder.font = [NSFont boldSystemFontOfSize: 18];
  placeholder.textColor = [NSColor whiteColor];
  placeholder.alignment = NSCenterTextAlignment;
  placeholder.frame = NSMakeRect(20, 16, 40, 22);
  [cellView addSubview: thumbBox];
  [thumbBox release];

  CGFloat textX = NSMaxX(thumbRect) + METRICS_SPACE_8;
  CGFloat textRight = rowWidth - METRICS_SPACE_8;

  NSTextField *infoLabel = [VEDialogLayout transparentLabelWithString:
    [NSString stringWithFormat: @"%dx%d @ %.0ffps",
                                tmpl.width, tmpl.height, tmpl.fps]];
  [cellView addSubview: infoLabel];
  infoLabel.font = METRICS_FONT_SYSTEM_REGULAR_11;
  infoLabel.textColor = [NSColor tertiaryLabelColor];
  [infoLabel sizeToFit];
  NSSize infoSize = infoLabel.frame.size;

  NSTextField *nameLabel = [VEDialogLayout transparentLabelWithString: tmpl.name];
  [cellView addSubview: nameLabel];
  nameLabel.font = METRICS_FONT_SYSTEM_BOLD_13;
  [nameLabel sizeToFit];
  CGFloat nameHeight = NSHeight(nameLabel.frame);
  CGFloat nameY = rowHeight - METRICS_SPACE_8 - nameHeight;
  nameLabel.frame = NSMakeRect(textX, nameY,
                               textRight - infoSize.width - METRICS_SPACE_8 - textX,
                               nameHeight);

  infoLabel.frame = NSMakeRect(textRight - infoSize.width,
                               nameY + floor((nameHeight - infoSize.height) / 2),
                               infoSize.width, infoSize.height);

  NSTextField *descLabel = [VEDialogLayout transparentLabelWithString: tmpl.templateDescription ?: @""];
  [cellView addSubview: descLabel];
  descLabel.font = METRICS_FONT_SYSTEM_REGULAR_11;
  descLabel.textColor = [NSColor secondaryLabelColor];
  [descLabel sizeToFit];
  CGFloat descHeight = NSHeight(descLabel.frame);
  descLabel.frame = NSMakeRect(textX, nameY - METRICS_SPACE_8 - descHeight,
                               textRight - textX, descHeight);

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

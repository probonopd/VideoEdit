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

/* Answers before it returns: the caller needs the chosen template to
 * make the project, and there may be no window to hang a sheet on yet. */
- (void)runModal
{
  [self loadWindow];
  [[self window] center];
  [NSApp runModalForWindow: [self window]];
  [[self window] orderOut: nil];
}

- (void)loadWindow
{
  /* Not calling super: NSWindowController's implementation loads a nib,
   * and there is none for this code-built window (it raises on the nil
   * nib path). */

  /* Wide and high enough for the name, description and format of a template row;
   * the height follows from the content. */
  const CGFloat contentWidth = 520;
  const CGFloat listHeight = 156;
  const CGFloat innerWidth = contentWidth - METRICS_CONTENT_SIDE_MARGIN * 2;

  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, contentWidth, listHeight)
                                             styleMask: NSTitledWindowMask | NSClosableWindowMask
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
  [self setWindow: win];
  [win release];
  [win setTitle: _(@"New Project")];

  NSView *contentView = [win contentView];
  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: contentView
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: 0];
  [layout addGroupTitle: _(@"What will the film be shown on?")];

  NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, innerWidth, listHeight)];
  [scrollView setHasVerticalScroller: YES];
  [scrollView setBorderType: NSBezelBorder];
  NSSize listSize = [scrollView contentSize];

  _tableView = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, listSize.width, listSize.height)];
  [_tableView setDataSource: self];
  [_tableView setDelegate: self];
  [_tableView setHeaderView: nil];
  /* Two lines per template: name and format, then the description, which
   * on the same line was cut off. */
  [_tableView setRowHeight: 36];

  NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"template"];
  col.width = listSize.width;
  [[col dataCell] setWraps: YES];
  [col setEditable: NO];
  [_tableView addTableColumn: col];
  [col release];

  [_tableView setTarget: self];
  [_tableView setDoubleAction: @selector(createAction:)];
  [_tableView setToolTip:
    _(@"The shape and speed of the picture; double-click to begin")];

  [scrollView setDocumentView: _tableView];
  /* Create uses the chosen template, the first one until another is
   * clicked; the list shows which. */
  NSUInteger chosen = [_templates indexOfObjectIdenticalTo: _selectedTemplate];
  if (chosen != NSNotFound)
    [_tableView selectRowIndexes: [NSIndexSet indexSetWithIndex: chosen]
            byExtendingSelection: NO];
  [_tableView release];
  [layout addFullWidthView: scrollView];
  [scrollView release];

  NSButton *cancelButton = [VEDialogLayout pushButtonWithTitle: _(@"Cancel")
                                                        target: self
                                                        action: @selector(cancelAction:)];
  [cancelButton setKeyEquivalent: @"\e"];
  NSButton *createButton = [VEDialogLayout pushButtonWithTitle: _(@"Create")
                                                        target: self
                                                        action: @selector(createAction:)];
  [createButton setKeyEquivalent: @"\r"];
  [createButton setToolTip:
    _(@"Open an empty project with the chosen frame size and tracks")];

  [layout finishInWindow: win buttons: @[createButton, cancelButton]];
  [layout release];
}

- (void)cancelAction:(id)sender
{
  (void)sender;
  _selectedTemplate = nil;
  [NSApp stopModal];
}

- (void)createAction:(id)sender
{
  (void)sender;
  [NSApp stopModal];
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

/* Cell based: one line per template with its name, what it is for and
 * the format it makes. */
- (id)tableView:(NSTableView *)tableView
    objectValueForTableColumn:(NSTableColumn *)tableColumn
                          row:(NSInteger)row
{
  (void)tableView;
  (void)tableColumn;
  if (row < 0 || (NSUInteger)row >= [_templates count])
    return @"";
  VEProjectTemplate *tmpl = _templates[(NSUInteger)row];
  NSString *format = [NSString stringWithFormat: _(@"%@, %d x %d, %.0f fps"),
                               _(tmpl.name), tmpl.width, tmpl.height, tmpl.fps];
  return [NSString stringWithFormat: @"%@\n%@", format,
                   tmpl.templateDescription != nil
                     ? _(tmpl.templateDescription) : @""];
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

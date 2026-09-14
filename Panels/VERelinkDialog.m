/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VERelinkDialog.h"
#import "VEMediaAsset.h"
#import "AppearanceMetrics.h"

@interface VERelinkDialog ()
@property (nonatomic, retain) NSTableView *tableView;
@end

@implementation VERelinkDialog

- (instancetype)initWithAssets:(NSArray<VEMediaAsset *> *)missingAssets
{
  self = [super initWithContentRect: NSMakeRect(0, 0, 600, 400)
                        styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                          backing: NSBackingStoreBuffered
                            defer: YES];
  if (self != nil)
    {
      _missingAssets = [missingAssets copy];
      _results = [NSMutableDictionary new];
      [self setTitle: @"Locate Missing Media"];
      [self buildUI];
    }
  return self;
}

- (void)buildUI
{
  NSView *content = self.contentView;
  NSRect bounds = [content bounds];

  NSTextField *header = [[NSTextField alloc] initWithFrame:
    NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, bounds.size.height - 50, bounds.size.width - METRICS_CONTENT_SIDE_MARGIN * 2, 30)];
  header.stringValue = @"The following media files could not be found:";
  header.editable = NO;
  header.bordered = NO;
  header.backgroundColor = [NSColor controlColor];
  [content addSubview: header];
  [header release];

  NSScrollView *scroll = [[NSScrollView alloc]
    initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, 60, bounds.size.width - METRICS_CONTENT_SIDE_MARGIN * 2, bounds.size.height - 120)];
  scroll.hasVerticalScroller = YES;
  scroll.autohidesScrollers = YES;
  scroll.borderType = NSBezelBorder;

  NSTableView *tv = [[NSTableView alloc] initWithFrame: NSZeroRect];
  tv.delegate = (id<NSTableViewDelegate>)self;
  tv.dataSource = (id<NSTableViewDataSource>)self;
  tv.headerView = nil;
  tv.rowHeight = 60;
  tv.gridStyleMask = NSTableViewSolidHorizontalGridLineMask;

  NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"asset"];
  col.title = @"Missing Asset";
  [tv addTableColumn: col];
  [col release];

  scroll.documentView = tv;
  [content addSubview: scroll];
  self.tableView = tv;
  [tv release];
  [scroll release];

  NSButton *relinkAll = [[NSButton alloc]
    initWithFrame: NSMakeRect(bounds.size.width - METRICS_CONTENT_SIDE_MARGIN - 200, METRICS_CONTENT_BOTTOM_MARGIN, 200, METRICS_BUTTON_HEIGHT + 12)];
  relinkAll.title = @"Relink Matching";
  relinkAll.bezelStyle = NSRoundedBezelStyle;
  relinkAll.target = self;
  relinkAll.action = @selector(relinkMatching:);
  [content addSubview: relinkAll];
  [relinkAll release];

  NSButton *ignoreAll = [[NSButton alloc]
    initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT + 12)];
  ignoreAll.title = @"Ignore All";
  ignoreAll.bezelStyle = NSRoundedBezelStyle;
  ignoreAll.target = self;
  ignoreAll.action = @selector(ignoreAll:);
  [content addSubview: ignoreAll];
  [ignoreAll release];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv
{
  (void)tv;
  return [_missingAssets count];
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)c
                                  row:(NSInteger)row
{
  (void)c;
  VEMediaAsset *asset = _missingAssets[row];
  NSView *cell = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, tv.bounds.size.width, 60)];

  NSTextField *name = [[NSTextField alloc] initWithFrame:
    NSMakeRect(10, 32, tv.bounds.size.width - 20, 20)];
  name.stringValue = asset.name ?: @"Unknown";
  name.editable = NO;
  name.bordered = NO;
  name.backgroundColor = [NSColor controlColor];
  name.font = [NSFont boldSystemFontOfSize: 13];
  [cell addSubview: name];
  [name release];

  NSURL *url = asset.fileURL;
  NSTextField *path = [[NSTextField alloc] initWithFrame:
    NSMakeRect(10, 10, tv.bounds.size.width - 150, 16)];
  path.stringValue = url ? url.path : @"(no path)";
  path.editable = NO;
  path.bordered = NO;
  path.backgroundColor = [NSColor controlColor];
  path.textColor = [NSColor secondaryLabelColor];
  path.font = [NSFont systemFontOfSize: 11];
  [cell addSubview: path];
  [path release];

  NSButton *locate = [[NSButton alloc] initWithFrame:
    NSMakeRect(tv.bounds.size.width - 130, 15, 120, 24)];
  locate.title = @"Locate File";
  locate.bezelStyle = NSRoundedBezelStyle;
  locate.target = self;
  locate.tag = row;
  locate.action = @selector(locateFile:);
  [cell addSubview: locate];
  [locate release];

  return [cell autorelease];
}

- (CGFloat)tableView:(NSTableView *)tv heightOfRow:(NSInteger)row
{
  (void)tv;
  (void)row;
  return 60;
}

- (void)locateFile:(id)sender
{
  NSInteger row = [sender tag];
  if (row < 0 || row >= (NSInteger)[_missingAssets count])
    return;
  VEMediaAsset *asset = _missingAssets[row];

  NSOpenPanel *panel = [NSOpenPanel openPanel];
  panel.canChooseFiles = YES;
  panel.canChooseDirectories = NO;
  panel.allowsMultipleSelection = NO;
  panel.message = @"Locate the missing media file";

  [panel beginSheetModalForWindow: self completionHandler:
    ^(NSInteger result) {
      if (result == NSOKButton && panel.URL != nil)
        {
          [_results setObject: @(VERelinkResultLocateFile) forKey: asset.uniqueID];
          [self.tableView reloadData];
          if ([self.relinkDelegate respondsToSelector:
                 @selector(relinkDialog:didRelinkAsset:toURL:)])
            [self.relinkDelegate relinkDialog: self didRelinkAsset: asset toURL: panel.URL];
        }
    }];
}

- (void)relinkMatching:(id)sender
{
  (void)sender;
  for (VEMediaAsset *asset in _missingAssets)
    {
      NSString *filename = [asset.fileURL lastPathComponent];
      if (filename == nil)
        continue;

      NSString *dir = [@"~" stringByExpandingTildeInPath];
      NSArray *contents = [[NSFileManager defaultManager]
                             contentsOfDirectoryAtPath: dir error: nil];
      for (NSString *entry in contents)
        {
          if ([entry isEqualToString: filename])
            {
              NSURL *found = [NSURL fileURLWithPath: [dir stringByAppendingPathComponent: entry]];
              [_results setObject: @(VERelinkResultRelinkMatching) forKey: asset.uniqueID];
              if ([self.relinkDelegate respondsToSelector:
                     @selector(relinkDialog:didRelinkAsset:toURL:)])
                [self.relinkDelegate relinkDialog: self didRelinkAsset: asset toURL: found];
              break;
            }
        }
    }
  [self.tableView reloadData];
}

- (void)ignoreAll:(id)sender
{
  (void)sender;
  for (VEMediaAsset *asset in _missingAssets)
    {
      [_results setObject: @(VERelinkResultIgnore) forKey: asset.uniqueID];
      if ([self.relinkDelegate respondsToSelector:
             @selector(relinkDialogDidIgnoreAsset:asset:)])
        [self.relinkDelegate relinkDialogDidIgnoreAsset: self asset: asset];
    }
  [self.tableView reloadData];
}

- (NSDictionary<NSString *, NSNumber *> *)results
{
  return _results;
}

- (void)runModal
{
  [self center];
  [self makeKeyAndOrderFront: nil];
  [NSApp runModalForWindow: self];
}

- (void)close
{
  if ([NSApp modalWindow] == self)
    [NSApp stopModal];
  [super close];
}

+ (void)presentWithAssets:(NSArray<VEMediaAsset *> *)missingAssets
                delegate:(id<VERelinkDialogDelegate>)delegate
{
  if ([missingAssets count] == 0)
    return;

  VERelinkDialog *dialog = [[VERelinkDialog alloc]
                             initWithAssets: missingAssets];
  dialog.relinkDelegate = delegate;
  [dialog runModal];
  [dialog close];
  [dialog release];
}

@end

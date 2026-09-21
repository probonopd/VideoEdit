/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VERelinkDialog.h"
#import "VEMediaAsset.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"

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
      /* +presentWithAssets:delegate: owns the dialog and releases it after
       * the modal session; closing must not free it a second time. */
      [self setReleasedWhenClosed: NO];
      [self buildUI];
    }
  return self;
}

- (void)buildUI
{
  const CGFloat listHeight = 240;
  NSView *content = self.contentView;
  CGFloat innerWidth = NSWidth([content bounds]) - METRICS_CONTENT_SIDE_MARGIN * 2;

  VEDialogLayout *layout = [[VEDialogLayout alloc] initWithView: content
                                                            left: METRICS_CONTENT_SIDE_MARGIN
                                                      labelWidth: 0];
  [layout addCaption: [VEDialogLayout labelWithString:
    @"The following media files could not be found:"]];

  NSScrollView *scroll = [[NSScrollView alloc]
    initWithFrame: NSMakeRect(0, 0, innerWidth, listHeight)];
  scroll.hasVerticalScroller = YES;
  /* A permanent scroller keeps the row width, and so the Locate button,
   * inside the visible area. */
  scroll.autohidesScrollers = NO;
  scroll.borderType = NSBezelBorder;
  NSSize listSize = [scroll contentSize];

  NSTableView *tv = [[NSTableView alloc]
    initWithFrame: NSMakeRect(0, 0, listSize.width, listSize.height)];
  tv.delegate = (id<NSTableViewDelegate>)self;
  tv.dataSource = (id<NSTableViewDataSource>)self;
  tv.headerView = nil;
  tv.rowHeight = 60;
  tv.gridStyleMask = NSTableViewSolidHorizontalGridLineMask;

  NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"asset"];
  col.title = @"Missing Asset";
  col.width = listSize.width;
  [tv addTableColumn: col];
  [col release];

  scroll.documentView = tv;
  self.tableView = tv;
  [tv release];
  [layout addFullWidthView: scroll];
  [scroll release];

  NSButton *doneButton = [VEDialogLayout pushButtonWithTitle: @"Done"
                                                      target: self
                                                      action: @selector(done:)];
  [doneButton setKeyEquivalent: @"\r"];
  NSButton *ignoreAll = [VEDialogLayout pushButtonWithTitle: @"Ignore All"
                                                     target: self
                                                     action: @selector(ignoreAll:)];
  NSButton *relinkMatching = [VEDialogLayout pushButtonWithTitle: @"Locate Folder..."
                                                          target: self
                                                          action: @selector(relinkMatching:)];

  [layout finishInWindow: self buttons: @[doneButton, ignoreAll]];
  [VEDialogLayout placeAlternateButton: relinkMatching inView: content];
  [layout release];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv
{
  (void)tv;
  return [_missingAssets count];
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)c
                                  row:(NSInteger)row
{
  VEMediaAsset *asset = _missingAssets[row];
  CGFloat rowWidth = [c width];
  CGFloat rowHeight = [tv rowHeight];
  NSView *cell = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, rowWidth, rowHeight)];

  NSButton *locate = [VEDialogLayout pushButtonWithTitle: @"Locate File..."
                                                  target: self
                                                  action: @selector(locateFile:)];
  locate.tag = row;
  /* Each view is added before it is resized or moved, see
   * -[VEDialogLayout placeRowWithLabel:controls:x:isToggle:]. */
  [cell addSubview: locate];
  [locate setFrameOrigin: NSMakePoint(rowWidth - METRICS_SPACE_8 - NSWidth([locate frame]),
                                      floor((rowHeight - NSHeight([locate frame])) / 2))];

  CGFloat textWidth = NSMinX([locate frame]) - METRICS_SPACE_12 - METRICS_SPACE_8;

  NSTextField *name = [VEDialogLayout transparentLabelWithString: asset.name ?: @"Unknown"];
  [cell addSubview: name];
  name.font = METRICS_FONT_SYSTEM_BOLD_13;
  [name sizeToFit];

  NSURL *url = asset.fileURL;
  NSTextField *path = [VEDialogLayout transparentLabelWithString: url ? url.path : @"(no path)"];
  [cell addSubview: path];
  path.font = METRICS_FONT_SYSTEM_REGULAR_11;
  path.textColor = [NSColor secondaryLabelColor];
  [path sizeToFit];
  /* Both the volume and the file name matter when locating media. */
  [[path cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];

  CGFloat nameHeight = NSHeight([name frame]);
  CGFloat pathHeight = NSHeight([path frame]);
  CGFloat pathY = floor((rowHeight - nameHeight - METRICS_SPACE_8 - pathHeight) / 2);
  [path setFrame: NSMakeRect(METRICS_SPACE_8, pathY, textWidth, pathHeight)];
  [name setFrame: NSMakeRect(METRICS_SPACE_8, pathY + pathHeight + METRICS_SPACE_8,
                             textWidth, nameHeight)];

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

+ (NSDictionary<NSString *, NSURL *> *)
    matchesForAssets:(NSArray<VEMediaAsset *> *)assets
            inFolder:(NSURL *)folder
{
  NSMutableDictionary<NSString *, NSURL *> *matches =
    [NSMutableDictionary dictionary];
  NSString *root = [folder path];
  if (root == nil || [assets count] == 0)
    return matches;

  /* The names that are being looked for, so the folder is walked once. */
  NSMutableDictionary<NSString *, NSString *> *wanted =
    [NSMutableDictionary dictionary];
  for (VEMediaAsset *asset in assets)
    {
      NSString *name = [[asset.fileURL path] lastPathComponent];
      if (name == nil)
        name = asset.name;
      if (name != nil)
        wanted[name] = asset.uniqueID;
    }

  NSDirectoryEnumerator *walker =
    [[NSFileManager defaultManager] enumeratorAtPath: root];
  for (NSString *entry in walker)
    {
      NSString *assetID = wanted[[entry lastPathComponent]];
      if (assetID == nil || matches[assetID] != nil)
        continue;
      matches[assetID] = [NSURL fileURLWithPath:
        [root stringByAppendingPathComponent: entry]];
    }
  return matches;
}

/* One folder for the whole set: everything that is found in it under its
 * old name is relinked, everything else stays missing. */
- (void)relinkMatching:(id)sender
{
  (void)sender;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  panel.canChooseFiles = NO;
  panel.canChooseDirectories = YES;
  panel.allowsMultipleSelection = NO;
  panel.message = @"Choose the folder the media was moved to";

  [panel beginSheetModalForWindow: self completionHandler:
    ^(NSInteger result) {
      if (result != NSOKButton || panel.URL == nil)
        return;
      NSDictionary<NSString *, NSURL *> *matches =
        [VERelinkDialog matchesForAssets: _missingAssets
                                inFolder: panel.URL];
      for (VEMediaAsset *asset in _missingAssets)
        {
          NSURL *found = matches[asset.uniqueID];
          if (found == nil)
            continue;
          [_results setObject: @(VERelinkResultRelinkMatching)
                       forKey: asset.uniqueID];
          if ([self.relinkDelegate respondsToSelector:
                 @selector(relinkDialog:didRelinkAsset:toURL:)])
            [self.relinkDelegate relinkDialog: self
                               didRelinkAsset: asset
                                        toURL: found];
        }
      [self.tableView reloadData];
    }];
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

- (void)done:(id)sender
{
  (void)sender;
  [self close];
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

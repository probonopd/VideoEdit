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
      [self setTitle: _(@"Locate Missing Media")];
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
    _(@"The following media files could not be found:")]];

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
  tv.rowHeight = 22;
  tv.gridStyleMask = NSTableViewSolidHorizontalGridLineMask;

  NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"asset"];
  col.title = _(@"Missing Asset");
  col.width = listSize.width;
  [tv addTableColumn: col];
  [col release];

  scroll.documentView = tv;
  self.tableView = tv;
  [tv release];
  [layout addFullWidthView: scroll];
  [scroll release];

  NSButton *doneButton = [VEDialogLayout pushButtonWithTitle: _(@"Done")
                                                      target: self
                                                      action: @selector(done:)];
  [doneButton setKeyEquivalent: @"\r"];
  NSButton *ignoreAll = [VEDialogLayout pushButtonWithTitle: _(@"Ignore All")
                                                     target: self
                                                     action: @selector(ignoreAll:)];
  NSButton *relinkMatching = [VEDialogLayout pushButtonWithTitle: _(@"Locate Folder...")
                                                          target: self
                                                          action: @selector(relinkMatching:)];
  NSButton *locateFile = [VEDialogLayout pushButtonWithTitle: _(@"Locate File...")
                                                      target: self
                                                      action: @selector(locateFile:)];

  [relinkMatching setToolTip:
    _(@"Look for all missing files in a folder and in what is inside it")];
  [locateFile setToolTip: _(@"Show where the chosen file is now")];
  [ignoreAll setToolTip:
    _(@"Go on without these files; their clips stay empty until the files "
      @"are found")];
  [layout finishInWindow: self buttons: @[doneButton, ignoreAll, locateFile]];
  [VEDialogLayout placeAlternateButton: relinkMatching inView: content];
  [layout release];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv
{
  (void)tv;
  return [_missingAssets count];
}

/* Cell based on purpose: this list has to show up on every GNUstep
 * version, and one line per file is all it has to say. */
- (id)tableView:(NSTableView *)tv
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  (void)tv;
  (void)column;
  if (row < 0 || row >= (NSInteger)[_missingAssets count])
    return @"";
  VEMediaAsset *asset = _missingAssets[row];
  NSString *name = asset.name ?: [[asset.fileURL path] lastPathComponent];
  NSString *state = [_results objectForKey: asset.uniqueID] != nil
    ? @"found" : @"missing";
  return [NSString stringWithFormat: @"%@  -  %@  (%@)",
                   name ?: @"Unknown",
                   [asset.fileURL path] ?: @"(no path)", state];
}

/* Acts on the row the user picked in the list. */
- (void)locateFile:(id)sender
{
  (void)sender;
  NSInteger row = [self.tableView selectedRow];
  if (row < 0 || row >= (NSInteger)[_missingAssets count])
    return;
  VEMediaAsset *asset = _missingAssets[row];

  NSOpenPanel *panel = [NSOpenPanel openPanel];
  panel.canChooseFiles = YES;
  panel.canChooseDirectories = NO;
  panel.allowsMultipleSelection = NO;
  panel.message = [NSString stringWithFormat: _(@"Locate %@"),
                            asset.name ?: @"the missing media file"];

  [panel beginSheetModalForWindow: self completionHandler:
    ^(NSInteger result) {
      if (result == NSOKButton && panel.URL != nil)
        {
          [_results setObject: @(VERelinkResultLocateFile)
                       forKey: asset.uniqueID];
          [self.tableView reloadData];
          if ([self.relinkDelegate respondsToSelector:
                 @selector(relinkDialog:didRelinkAsset:toURL:)])
            [self.relinkDelegate relinkDialog: self
                               didRelinkAsset: asset
                                        toURL: panel.URL];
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
  panel.message = _(@"Choose the folder the media was moved to");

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

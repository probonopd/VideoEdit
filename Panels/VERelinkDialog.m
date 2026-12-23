/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VERelinkDialog.h"
#import "VEMediaAsset.h"
#import "AppearanceMetrics.h"
#import "VEDialogLayout.h"
#import "VEErrorPanel.h"
#import "VEImportQueue.h"
#import "VEProbeWorker.h"
#import "VEEffectCatalog.h"

/* Seconds two versions of the same recording may differ: containers round
 * the length each in their own way. */
static const double kSameLength = 0.5;

@interface VERelinkDialog ()
@property (nonatomic, retain) NSTableView *tableView;
@end

@implementation VERelinkDialog

- (instancetype)initWithAssets:(NSArray<VEMediaAsset *> *)missingAssets
{
  self = [super initWithContentRect: NSMakeRect(0, 0, 680, 400)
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
  [self showResults];
  [scroll setToolTip:
    _(@"Choose the file that Locate File is to look for")];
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

  [doneButton setToolTip:
    _(@"Close this list. Files that are still missing can be located later: "
      @"choose Locate Missing Media in the Clip menu")];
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
  NSString *path = [asset.fileURL path];
  NSString *name = asset.name ?: [path lastPathComponent];
  NSString *folder = [path stringByDeletingLastPathComponent];
  return [NSString stringWithFormat:
    [self isFound: asset] ? _(@"%@  -  found in %@") : _(@"%@  -  was in %@"),
    name, folder];
}

- (BOOL)isFound:(VEMediaAsset *)asset
{
  return _results[asset.uniqueID] != nil
    && [_results[asset.uniqueID] integerValue] != VERelinkResultIgnore;
}

/* The next file that has to be located is chosen already. */
- (void)showResults
{
  [self.tableView reloadData];
  for (NSUInteger row = 0; row < [_missingAssets count]; row++)
    if (![self isFound: _missingAssets[row]])
      {
        [self.tableView selectRowIndexes: [NSIndexSet indexSetWithIndex: row]
                    byExtendingSelection: NO];
        [self.tableView scrollRowToVisible: row];
        return;
      }
}

+ (BOOL)isLookupTable:(NSURL *)url
{
  return [[VEEffectCatalog lookupTableFileTypes]
    containsObject: [[[url path] pathExtension] lowercaseString]];
}

/* nil when the file can take the place of the asset. */
+ (NSString *)reasonAgainstURL:(NSURL *)url forAsset:(VEMediaAsset *)asset
{
  if ([self isLookupTable: asset.fileURL])
    return [self isLookupTable: url] ? nil
      : _(@"The missing file is a LUT; this one is not.");
  VEMediaAsset *chosen = [[VEMediaAsset new] autorelease];
  chosen.fileURL = url;
  VEProbeWorker *probe = [[VEProbeWorker new] autorelease];
  NSError *error = nil;
  if (![probe probeAsset: chosen error: &error])
    return [error localizedDescription];
  if (chosen.mediaType == asset.mediaType)
    return nil;
  switch (asset.mediaType)
    {
    case VEMediaTypeAudio:
      return _(@"The missing file is a sound; this one is not.");
    case VEMediaTypeImage:
      return _(@"The missing file is a photo; this one is not.");
    default:
      return _(@"The missing file is a film; this one is not.");
    }
}

/* Where the search starts: as near to the old place as there still is
 * anything. */
static NSString *NearestFolder(VEMediaAsset *asset)
{
  NSString *folder = [asset.fileURL path];
  do
    folder = [folder stringByDeletingLastPathComponent];
  while ([folder length] > 1
         && ![[NSFileManager defaultManager] fileExistsAtPath: folder]);
  return folder;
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
                            asset.name ?: [[asset.fileURL path]
                                            lastPathComponent]];
  [panel setDirectory: NearestFolder(asset)];

  [panel beginSheetModalForWindow: self completionHandler:
    ^(NSInteger result) {
      if (result == NSOKButton && panel.URL != nil)
        {
          NSString *reason = [VERelinkDialog reasonAgainstURL: panel.URL
                                                     forAsset: asset];
          if (reason != nil)
            {
              [VEErrorPanel presentMessage: [NSString stringWithFormat:
                _(@"%@ does not fit here."), [[panel.URL path]
                                               lastPathComponent]]
                               explanation: reason detail: nil];
              return;
            }
          [_results setObject: @(VERelinkResultLocateFile)
                       forKey: asset.uniqueID];
          if ([self.relinkDelegate respondsToSelector:
                 @selector(relinkDialog:didRelinkAsset:toURL:)])
            [self.relinkDelegate relinkDialog: self
                               didRelinkAsset: asset
                                        toURL: panel.URL];
          [self showResults];
        }
    }];
}

/* Whether the file holds what the asset held, for one that was saved anew
 * and so has another size. */
static BOOL SameMedia(VEMediaAsset *asset, NSURL *url)
{
  if ([VERelinkDialog isLookupTable: asset.fileURL])
    return YES;
  VEMediaAsset *found = [[VEMediaAsset new] autorelease];
  found.fileURL = url;
  VEProbeWorker *probe = [[VEProbeWorker new] autorelease];
  return [probe probeAsset: found error: NULL]
    && found.mediaType == asset.mediaType
    && fabs(found.durationSeconds - asset.durationSeconds) <= kSameLength
    && found.width == asset.width && found.height == asset.height;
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
  NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *places =
    [NSMutableDictionary dictionary];
  for (VEMediaAsset *asset in assets)
    places[[[asset.fileURL path] lastPathComponent]] = [NSMutableArray array];
  for (NSString *entry in [VEImportQueue filesInFolder: root])
    [places[[entry lastPathComponent]] addObject: entry];

  NSFileManager *fm = [NSFileManager defaultManager];
  for (VEMediaAsset *asset in assets)
    {
      NSArray<NSString *> *candidates =
        [places[[[asset.fileURL path] lastPathComponent]]
          sortedArrayUsingComparator:
            ^NSComparisonResult(NSString *a, NSString *b) {
              return [@([[a pathComponents] count])
                       compare: @([[b pathComponents] count])];
            }];
      NSURL *match = nil;
      for (NSString *entry in candidates)
        {
          NSString *path = [root stringByAppendingPathComponent: entry];
          long long size = [[fm attributesOfItemAtPath:
            [path stringByResolvingSymlinksInPath] error: NULL] fileSize];
          if (asset.fileSizeBytes > 0 && size == asset.fileSizeBytes)
            {
              match = [NSURL fileURLWithPath: path];
              break;
            }
        }
      for (NSString *entry in match == nil ? candidates : @[])
        {
          NSURL *url = [NSURL fileURLWithPath:
            [root stringByAppendingPathComponent: entry]];
          if (SameMedia(asset, url))
            {
              match = url;
              break;
            }
        }
      if (match != nil)
        matches[asset.uniqueID] = match;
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
  [panel setDirectory: NearestFolder([_missingAssets firstObject])];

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
      [self showResults];
      if ([matches count] == 0)
        [VEErrorPanel presentMessage:
          _(@"None of the missing files is in this folder.")
                         explanation:
          _(@"Files are found by their name and by what is in them. A file "
            @"that has another name now can be shown with Locate File.")
                              detail: nil];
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
  [self close];
}

/* Escape leaves the list as Done does, wherever the keyboard focus is. */
- (void)sendEvent:(NSEvent *)event
{
  if ([event type] == NSKeyDown
      && [[event charactersIgnoringModifiers] isEqualToString: @"\033"])
    [self done: nil];
  else
    [super sendEvent: event];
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

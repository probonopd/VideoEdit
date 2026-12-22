/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEMediaBrowserView.h"

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"
#import "VEThumbnailCache.h"
#import "VEWaveformCache.h"

NSString * const VEMediaBrowserAssetsPasteboardType =
  @"org.gnustep.videomedia.browser-assets";

static const CGFloat kTopBarHeight = 30.0;
static const CGFloat kActivityHeight = 44.0;
/* How many bars the picture of a sound is made of. */
static const NSUInteger kSoundBars = 38;
/* Between these the cells fill the width, two beside each other at the
 * browser's usual width. */
static const CGFloat kMinCellWidth = 104.0;
static const CGFloat kMaxCellWidth = 150.0;
static const CGFloat kThumbHeight = 88.0;
static const CGFloat kCellGap = 10.0;
static const CGFloat kGridMargin = 8.0;
static const CGFloat kDragThreshold = 4.0;
static const CGFloat kDragImageWidth = 80.0;

/* Sort orders, as the tags of the sort popup's items; View > Sort By
 * uses the same numbers. */
typedef NS_ENUM(NSInteger, VEBrowserSort)
{
  VEBrowserSortName = 0,
  VEBrowserSortKind = 1,
  VEBrowserSortDuration = 2,
  VEBrowserSortDate = 3,
  VEBrowserSortSize = 4
};

/* One grid cell; a plain struct-like helper so the drawing loop stays
 * readable without heavyweight per-clip GUI objects (SPEC 33). */
@interface VEBrowserCellFrame : NSObject
@property (nonatomic, assign) NSRect thumbRect;
@property (nonatomic, assign) NSRect wholeRect;
@property (nonatomic, assign) NSInteger assetIndex;
@end

@implementation VEBrowserCellFrame
@end

@implementation VEMediaBrowserView
{
  NSArray<VEMediaAsset *> *_assets;         // as provided by the model
  NSArray<VEMediaAsset *> *_displayed;      // filtered + sorted
  NSMutableArray<NSString *> *_selectedIDs; // display-order semantics
  NSInteger _anchorIndex;

  NSSearchField *_searchField;
  NSPopUpButton *_sortButton;

  /* Shown while files are imported, otherwise hidden. */
  NSTextField *_activityLabel;
  NSProgressIndicator *_activityBar;
  NSButton *_stopButton;
  /* Shown while there is no media at all. */
  NSButton *_importButton;

  NSSet<NSString *> *_usedIDs;
  NSMutableSet<NSString *> *_missingIDs;    // files that are not there

  NSMutableDictionary<NSString *, NSImage *> *_thumbnailCache;
  NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *_soundBars;
  BOOL _dragArmed;
  NSPoint _mouseDownPoint;

  /* Drag reorder state */
  BOOL _reorderDragActive;
  NSInteger _reorderInsertionIndex;
  NSInteger _reorderSourceIndex;
}

@synthesize delegate = _delegate;

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil)
    {
      _assets = [[NSArray alloc] init];
      _displayed = [[NSArray alloc] init];
      _selectedIDs = [[NSMutableArray alloc] init];
      _usedIDs = [[NSSet alloc] init];
      _missingIDs = [[NSMutableSet alloc] init];
      _thumbnailCache = [[NSMutableDictionary alloc] init];
      _soundBars = [[NSMutableDictionary alloc] init];
      [self registerForDraggedTypes: @[ VEMediaBrowserAssetsPasteboardType, NSFilenamesPboardType, @"public.png", @"public.jpeg", @"public.gif", @"public.tiff", @"public.image" ]];
      [self buildInterface];
    }
  return self;
}

- (void)dealloc
{
  [_assets release];
  [_displayed release];
  [_selectedIDs release];
  [_usedIDs release];
  [_missingIDs release];
  [_thumbnailCache release];
  [_soundBars release];
  [super dealloc];
}

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

#pragma mark - Interface

- (void)buildInterface
{
  _searchField = [[NSSearchField alloc]
    initWithFrame: NSMakeRect(kGridMargin, 5, 150, 20)];
  [_searchField setTarget: self];
  [_searchField setAction: @selector(filterChanged:)];
  [_searchField setContinuous: YES];
  [_searchField setPlaceholderString: _(@"Search media")];
  [_searchField setToolTip: _(@"Filter the library by name")];
  [_searchField setAutoresizingMask: NSViewMaxXMargin];
  [self addSubview: _searchField];
  [_searchField release];

  _sortButton = [[NSPopUpButton alloc]
    initWithFrame: NSMakeRect(0, 4, 110, 22) pullsDown: NO];
  NSArray *sorts = @[ @[ _(@"Name"), @(VEBrowserSortName) ],
                      @[ _(@"Kind"), @(VEBrowserSortKind) ],
                      @[ _(@"Duration"), @(VEBrowserSortDuration) ],
                      @[ _(@"Date Added"), @(VEBrowserSortDate) ],
                      @[ _(@"Size"), @(VEBrowserSortSize) ] ];
  for (NSArray *sort in sorts)
    {
      [_sortButton addItemWithTitle: sort[0]];
      [[_sortButton lastItem] setTag: [sort[1] integerValue]];
    }
  [_sortButton selectItemWithTag: VEBrowserSortName];
  [_sortButton setFont: [NSFont systemFontOfSize: 10]];
  [_sortButton setTarget: self];
  [_sortButton setAction: @selector(filterChanged:)];
  [_sortButton setToolTip: _(@"Sort order")];
  [_sortButton setAutoresizingMask: NSViewMinXMargin];
  [self addSubview: _sortButton];
  [_sortButton release];

  _activityLabel = [[NSTextField alloc]
    initWithFrame: NSMakeRect(kGridMargin, kTopBarHeight + 4, 100, 14)];
  [_activityLabel setEditable: NO];
  [_activityLabel setSelectable: NO];
  [_activityLabel setBordered: NO];
  [_activityLabel setDrawsBackground: NO];
  [_activityLabel setFont: [NSFont systemFontOfSize: 10]];
  [[_activityLabel cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
  [_activityLabel setHidden: YES];
  [self addSubview: _activityLabel];
  [_activityLabel release];

  _activityBar = [[NSProgressIndicator alloc]
    initWithFrame: NSMakeRect(kGridMargin, kTopBarHeight + 24, 100, 12)];
  [_activityBar setIndeterminate: NO];
  [_activityBar setMinValue: 0.0];
  [_activityBar setMaxValue: 1.0];
  [_activityBar setHidden: YES];
  [self addSubview: _activityBar];
  [_activityBar release];

  _stopButton = [[self smallButtonWithTitle: _(@"Stop")] retain];
  [_stopButton setToolTip:
    _(@"Leave out the files that have not been imported yet")];
  [_stopButton setHidden: YES];
  [self addSubview: _stopButton];
  [_stopButton release];

  /* Up the responder chain, to whoever File > Import Media goes to. */
  _importButton = [[self smallButtonWithTitle: _(@"Import Media...")] retain];
  [_importButton setTarget: nil];
  [_importButton setAction: @selector(importMedia:)];
  [_importButton setToolTip:
    _(@"Choose films, photos and sound, or a folder full of them")];
  [_importButton setHidden: YES];
  [self addSubview: _importButton];
  [_importButton release];

  [self layoutHorizontalControls];
}

- (NSButton *)smallButtonWithTitle:(NSString *)title
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 60, 20)];
  [button setTitle: title];
  [button setBezelStyle: NSRoundedBezelStyle];
  [button setFont: [NSFont systemFontOfSize: 11]];
  NSRect frame = [button frame];
  frame.size.width = ceil([title sizeWithAttributes:
    @{ NSFontAttributeName: [button font] }].width) + 30.0;
  [button setFrame: frame];
  return [button autorelease];
}

- (void)layoutHorizontalControls
{
  CGFloat width = self.bounds.size.width;
  NSRect sortFrame = _sortButton.frame;
  sortFrame.origin.x = width - kGridMargin - sortFrame.size.width;
  _sortButton.frame = sortFrame;

  NSRect searchFrame = _searchField.frame;
  searchFrame.size.width = MIN(190.0,
                               sortFrame.origin.x - kGridMargin * 3.0);
  if (searchFrame.size.width < 80)
    searchFrame.size.width = 80;
  _searchField.frame = searchFrame;

  NSRect stop = [_stopButton frame];
  stop.origin = NSMakePoint(width - kGridMargin - NSWidth(stop),
                            kTopBarHeight + 20);
  [_stopButton setFrame: stop];
  [_activityLabel setFrame: NSMakeRect(kGridMargin, kTopBarHeight + 3,
                                       width - 2 * kGridMargin, 15)];
  [_activityBar setFrame:
    NSMakeRect(kGridMargin, kTopBarHeight + 24,
               NSMinX(stop) - 2 * kGridMargin, 12)];
  [self layoutImportButton];
}

- (void)layoutImportButton
{
  [_importButton setHidden: [_assets count] > 0 || [self isActive]];
  NSRect frame = [_importButton frame];
  frame.origin = NSMakePoint(
    floor((NSWidth(self.bounds) - NSWidth(frame)) / 2),
    NSMaxY([self emptyMessageRect]) + 12);
  [_importButton setFrame: frame];
}

#pragma mark - Activity

- (BOOL)isActive
{
  return _activityLabel != nil && ![_activityLabel isHidden];
}

- (NSString *)activityText
{
  return [self isActive] ? [_activityLabel stringValue] : nil;
}

- (void)setActivityStopTarget:(id)target action:(SEL)action
{
  [_stopButton setTarget: target];
  [_stopButton setAction: action];
}

- (void)showActivity:(NSString *)text fraction:(double)fraction
{
  BOOL wasActive = [self isActive];
  BOOL active = text != nil;
  if (active)
    {
      [_activityLabel setStringValue: text];
      [_activityLabel setToolTip: text];
      [_activityBar setDoubleValue: fraction];
    }
  if (active == wasActive)
    return;
  [_activityLabel setHidden: !active];
  [_activityBar setHidden: !active];
  [_stopButton setHidden: !active];
  [self reloadData];
}

/* Where the grid begins. */
- (CGFloat)gridTop
{
  return kTopBarHeight + ([self isActive] ? kActivityHeight : 0.0)
         + kGridMargin;
}

/* GNUstep's -setFrame: (used by NSSplitView) changes the size without
 * going through -setFrameSize:, but both paths end up here, so the search
 * field and sort button can never be left overlapping after a resize. */
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  [super resizeSubviewsWithOldSize: oldSize];
  [self layoutHorizontalControls];
  [self renewToolTips];
}

#pragma mark - Public API

- (void)setAssets:(NSArray<VEMediaAsset *> *)assets
{
  [_assets release];
  _assets = [assets copy] ?: [@[] retain];
  [self reloadData];
}

- (NSArray<VEMediaAsset *> *)selectedAssets
{
  NSMutableArray *selected = [NSMutableArray array];
  for (VEMediaAsset *asset in _displayed)
    if ([_selectedIDs containsObject: asset.uniqueID])
      [selected addObject: asset];
  return selected;
}

- (void)setUsedAssetIDs:(NSSet<NSString *> *)assetIDs
{
  if ([_usedIDs isEqualToSet: assetIDs])
    return;
  [_usedIDs release];
  _usedIDs = [assetIDs copy];
  [self setNeedsDisplay: YES];
}

- (void)selectAssets:(NSArray<VEMediaAsset *> *)assets
{
  [_selectedIDs removeAllObjects];
  for (VEMediaAsset *asset in assets)
    if ([_displayed containsObject: asset])
      [_selectedIDs addObject: asset.uniqueID];
  VEMediaAsset *first = [[self selectedAssets] firstObject];
  if (first != nil)
    [self scrollRectToVisible:
      [[self cellFrameForIndex: [_displayed indexOfObject: first]] wholeRect]];
  [self notifySelectionChanged];
  [self setNeedsDisplay: YES];
}

- (void)reloadData
{
  [_missingIDs removeAllObjects];
  for (VEMediaAsset *asset in _assets)
    if (asset.fileURL != nil && ![asset fileExists])
      [_missingIDs addObject: asset.uniqueID];
  /* A sound may have been read since. */
  [_soundBars removeAllObjects];

  [self reapplyFilterAndSort];
  [self resizeToContent];
  [self layoutImportButton];
  [self setNeedsDisplay: YES];
}

/* Grows the view height to fit every row so enclosing scroll views can
 * scroll the whole library; the width stays under the owner's control. */
- (void)resizeToContent
{
  NSInteger rows = [self rowCount];
  CGFloat height = [self gridTop] + rows * (kThumbHeight + 34
                                                         + kCellGap);
  NSRect frame = self.frame;
  frame.size.height = MAX(height, NSHeight(self.superview.bounds) > 0
                                   ? self.superview.bounds.size.height
                                   : height);
  [super setFrameSize: frame.size];
  [self renewToolTips];
}

#pragma mark - Filter and sort

- (void)filterChanged:(id)sender
{
  (void) sender;
  [self reapplyFilterAndSort];
  [self resizeToContent];
  [self setNeedsDisplay: YES];
}

- (NSInteger)sortTag
{
  return [[_sortButton selectedItem] tag];
}

- (void)setSortByTag:(NSInteger)tag
{
  if ([_sortButton indexOfItemWithTag: tag] < 0)
    return;
  [_sortButton selectItemWithTag: tag];
  [self reapplyFilterAndSort];
  [self resizeToContent];
  [self setNeedsDisplay: YES];
}

- (void)reapplyFilterAndSort
{
  NSString *needle = [_searchField.stringValue lowercaseString];
  NSMutableArray *filtered = [NSMutableArray array];
  for (VEMediaAsset *asset in _assets)
    {
      if (needle.length == 0
          || [[asset.name lowercaseString] containsString: needle])
        [filtered addObject: asset];
    }

  VEBrowserSort mode = (VEBrowserSort)[[_sortButton selectedItem] tag];
  NSArray *sorted =
    [filtered sortedArrayUsingComparator:^NSComparisonResult(
      VEMediaAsset *a, VEMediaAsset *b)
    {
      switch (mode)
        {
          case VEBrowserSortKind:
            return [@(a.mediaType) compare: @(b.mediaType)];
          case VEBrowserSortDuration:
            return [@(a.durationSeconds) compare: @(b.durationSeconds)];
          case VEBrowserSortDate:
            return [b.creationDate compare: a.creationDate];
          case VEBrowserSortSize:
            return [@(b.fileSizeBytes) compare: @(a.fileSizeBytes)];
          case VEBrowserSortName:
            break;
        }
      return [a.name compare: b.name
                      options: NSCaseInsensitiveSearch];
    }];

  [_displayed release];
  _displayed = [sorted retain];

  /* Keep whatever selection still resolves; the library rarely reorders
   * under the user's fingers without an explicit model change. */
  NSMutableArray *kept = [NSMutableArray array];
  for (VEMediaAsset *asset in _displayed)
    if ([_selectedIDs containsObject: asset.uniqueID])
      [kept addObject: asset.uniqueID];
  [_selectedIDs setArray: kept];
}

#pragma mark - Geometry

- (NSInteger)columnsForWidth:(CGFloat)width
{
  CGFloat usable = width - 2 * kGridMargin;
  NSInteger columns = (NSInteger) ((usable + kCellGap)
                                   / (kMinCellWidth + kCellGap));
  return MAX(columns, 1);
}

- (CGFloat)cellWidth
{
  CGFloat width = NSWidth(self.bounds);
  NSInteger columns = [self columnsForWidth: width];
  CGFloat each = floor((width - 2 * kGridMargin + kCellGap) / columns)
                 - kCellGap;
  return MAX(kMinCellWidth, MIN(each, kMaxCellWidth));
}

- (NSInteger)rowCount
{
  NSInteger columns = [self columnsForWidth: self.bounds.size.width];
  return ([_displayed count] + columns - 1) / columns;
}

- (VEBrowserCellFrame *)cellFrameForIndex:(NSInteger)index
{
  NSInteger columns = [self columnsForWidth: self.bounds.size.width];
  NSInteger row = index / columns;
  NSInteger column = index % columns;
  NSRect whole = NSMakeRect(kGridMargin
                              + column * ([self cellWidth] + kCellGap),
                            [self gridTop] + row * (kThumbHeight + 34 + kCellGap),
                            [self cellWidth], kThumbHeight + 34);
  VEBrowserCellFrame *cell = [[VEBrowserCellFrame alloc] init];
  cell.wholeRect = whole;
  cell.thumbRect = NSMakeRect(whole.origin.x, whole.origin.y,
                              [self cellWidth], kThumbHeight);
  cell.assetIndex = index;
  [cell autorelease];
  return cell;
}

- (NSInteger)displayIndexAtPoint:(NSPoint)p
{
  NSInteger columns = [self columnsForWidth: self.bounds.size.width];
  CGFloat relX = p.x - kGridMargin;
  CGFloat relY = p.y - [self gridTop];
  if (relX < 0 || relY < 0)
    return -1;
  NSInteger column = (NSInteger) (relX / ([self cellWidth] + kCellGap));
  NSInteger row = (NSInteger) (relY / (kThumbHeight + 34 + kCellGap));
  if (column >= columns)
    return -1;
  CGFloat inCellX = relX - column * ([self cellWidth] + kCellGap);
  CGFloat inCellY = relY - row * (kThumbHeight + 34 + kCellGap);
  if (inCellX > [self cellWidth] || inCellY > kThumbHeight + 34)
    return -1;
  NSInteger index = row * columns + column;
  return index < (NSInteger) [_displayed count] ? index : -1;
}

#pragma mark - Thumbnails

- (NSImage *)thumbnailForAsset:(VEMediaAsset *)asset
{
  if (asset.uniqueID == nil)
    return nil;
  NSImage *cached = _thumbnailCache[asset.uniqueID];
  if (cached != nil)
    return cached;
  NSImage *image = [[VEThumbnailCache sharedCache]
                    thumbnailForAsset: asset size: NSMakeSize(320, 180)];
  if (image == nil)
    return nil;
  _thumbnailCache[asset.uniqueID] = image;
  return image;
}

#pragma mark - Drawing

- (NSString *)emptyMessage
{
  if ([self isActive] && _assets.count == 0)
    return @"";
  return _assets.count == 0
    ? _(@"No media yet. Drag films, photos and music here, or import them.")
    : _(@"Nothing matches the current search.");
}

- (NSDictionary *)emptyMessageAttributes
{
  NSMutableParagraphStyle *style =
    [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
  [style setAlignment: NSCenterTextAlignment];
  [style setLineBreakMode: NSLineBreakByWordWrapping];
  return @{
    NSFontAttributeName: [NSFont systemFontOfSize: 12],
    NSForegroundColorAttributeName:
      [NSColor colorWithCalibratedWhite: 0.5 alpha: 1.0],
    NSParagraphStyleAttributeName: style
  };
}

/* The message wraps inside the margins and sits in the middle: drawn on
 * one line from the centre it ran out of the browser at both ends, in
 * German even at its usual width. */
- (NSRect)emptyMessageRect
{
  CGFloat width = NSWidth(self.bounds) - 2 * kGridMargin;
  /* Measured by the text system: -boundingRectWithSize:options:attributes:
   * returns the height of a single line here, however narrow the width. */
  NSTextStorage *storage = [[NSTextStorage alloc]
    initWithString: [self emptyMessage]
        attributes: [self emptyMessageAttributes]];
  NSLayoutManager *layout = [[NSLayoutManager alloc] init];
  NSTextContainer *container = [[NSTextContainer alloc]
    initWithContainerSize: NSMakeSize(width, CGFLOAT_MAX)];
  [container setLineFragmentPadding: 0.0];
  [layout addTextContainer: container];
  [storage addLayoutManager: layout];
  [layout glyphRangeForTextContainer: container];
  CGFloat height = ceil(NSHeight([layout usedRectForTextContainer: container]));
  [container release];
  [layout release];
  [storage release];
  return NSMakeRect(kGridMargin,
                    floor((NSHeight(self.bounds) - height) / 2),
                    width, height);
}

- (void)drawRect:(NSRect)dirtyRect
{
  [[NSColor colorWithCalibratedWhite: 0.97 alpha: 1.0] setFill];
  NSRectFill(self.bounds);

  if ([_displayed count] == 0)
    {
      [[self emptyMessage] drawInRect: [self emptyMessageRect]
                       withAttributes: [self emptyMessageAttributes]];
      return;
    }

  NSInteger columns = [self columnsForWidth: self.bounds.size.width];
  NSInteger firstRow = MAX(0, (NSInteger) ((dirtyRect.origin.y
                                            - [self gridTop])
                                           / (kThumbHeight + 34
                                              + kCellGap)) - 1);
  NSInteger lastRow = MIN([self rowCount] - 1,
                          firstRow + (NSInteger) (dirtyRect.size.height
                                                  / (kThumbHeight + 34
                                                     + kCellGap)) + 3);

  for (NSInteger row = firstRow; row <= lastRow; row++)
    {
      for (NSInteger column = 0; column < columns; column++)
        {
          NSInteger index = row * columns + column;
          if (index >= (NSInteger) [_displayed count])
            break;
          [self drawCellAtIndex: index];
        }
    }

  if (_reorderDragActive)
    [self drawInsertionIndicator];
}

- (void)drawCellAtIndex:(NSInteger)index
{
  VEMediaAsset *asset = _displayed[index];
  VEBrowserCellFrame *cell = [self cellFrameForIndex: index];
  NSRect thumb = cell.thumbRect;
  BOOL selected = [_selectedIDs containsObject: asset.uniqueID];

  NSRect thumbBack = thumb;
  [[NSColor colorWithCalibratedWhite: selected ? 0.72 : 0.85
                               alpha: 1.0] setFill];
  NSBezierPath *thumbPath =
    [NSBezierPath bezierPathWithRoundedRect: thumbBack
                                      xRadius: 4 yRadius: 4];
  [thumbPath fill];

   NSImage *thumbnail = [self thumbnailForAsset: asset];
   if (thumbnail != nil && [thumbnail isValid])
     {
       /* Aspect-fit inside the thumb box, centered. */
       NSSize imageSize = thumbnail.size;
       if (imageSize.width > 0 && imageSize.height > 0)
         {
           CGFloat scale = MIN(thumb.size.width / imageSize.width,
                               thumb.size.height / imageSize.height);
           NSSize drawSize = NSMakeSize(imageSize.width * scale,
                                        imageSize.height * scale);
           NSRect drawRect = NSMakeRect(
             thumb.origin.x + (thumb.size.width - drawSize.width) / 2,
             thumb.origin.y + (thumb.size.height - drawSize.height) / 2,
             drawSize.width, drawSize.height);
           @try {
             [thumbnail drawInRect: drawRect
                         fromRect: NSZeroRect
                        operation: NSCompositeSourceOver
                         fraction: 1.0];
           } @catch (NSException *exc) {
             /* BadPixmap or other X11 error - draw placeholder instead */
             thumbnail = nil;
           }
         }
     }
  else
    {
      if (asset.mediaType != VEMediaTypeAudio
          || ![self drawSoundOfAsset: asset inRect: thumb])
        [self drawSignForType: asset.mediaType inRect: thumb];
    }

  if ([_usedIDs containsObject: asset.uniqueID])
    [self drawUsedSignInRect: thumb];

  if (selected)
    {
      [[NSColor colorWithCalibratedRed: 0.15 green: 0.4 blue: 0.85
                                 alpha: 1.0] setStroke];
      NSBezierPath *outline = [NSBezierPath
        bezierPathWithRoundedRect: NSInsetRect(thumb, 1, 1)
                            xRadius: 4 yRadius: 4];
      [outline setLineWidth: 2.0];
      [outline stroke];
    }

  NSDictionary *nameAttrs = @{
    NSFontAttributeName: [NSFont systemFontOfSize: 10],
    NSForegroundColorAttributeName: [NSColor blackColor]
  };
  CGFloat nameWidth = [self cellWidth] - 4;
  NSString *name = [self truncated: asset.name toWidth: nameWidth
                        attributes: nameAttrs];
  [name drawAtPoint: NSMakePoint(thumb.origin.x + 2,
                                 NSMaxY(thumb) + 2)
      withAttributes: nameAttrs];

  NSDictionary *metaAttrs = @{
    NSFontAttributeName: [NSFont systemFontOfSize: 9],
    NSForegroundColorAttributeName:
      [_missingIDs containsObject: asset.uniqueID]
        ? [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1.0]
        : [NSColor colorWithCalibratedWhite: 0.4 alpha: 1.0]
  };
  NSString *meta = [self truncated: [self metaLineForAsset: asset]
                           toWidth: nameWidth
                        attributes: metaAttrs];
  [meta drawAtPoint: NSMakePoint(thumb.origin.x + 2,
                                 NSMaxY(thumb) + 15)
      withAttributes: metaAttrs];
}

- (NSString *)truncated:(NSString *)text toWidth:(CGFloat)maxWidth
             attributes:(NSDictionary *)attributes
{
  if ([text sizeWithAttributes: attributes].width <= maxWidth)
    return text;
  NSString *result = text;
  while ([result length] > 1)
    {
      result = [result substringToIndex: [result length] - 1];
      NSString *candidate = [result stringByAppendingString:
                                      @"\u2026"];
      if ([candidate sizeWithAttributes: attributes].width <= maxWidth)
        return candidate;
    }
  return @"";
}

- (NSString *)kindOfAsset:(VEMediaAsset *)asset
{
  switch (asset.mediaType)
    {
      case VEMediaTypeAudio:
        return _(@"Sound");
      case VEMediaTypeImage:
        return _(@"Photo");
      case VEMediaTypeVideo:
        break;
    }
  return _(@"Video");
}

- (NSString *)durationOfAsset:(VEMediaAsset *)asset
{
  long seconds = lround(asset.durationSeconds);
  if (seconds >= 3600)
    return [NSString stringWithFormat: @"%ld:%02ld:%02ld", seconds / 3600,
                     seconds / 60 % 60, seconds % 60];
  return [NSString stringWithFormat: @"%ld:%02ld", seconds / 60, seconds % 60];
}

- (NSString *)metaLineForAsset:(VEMediaAsset *)asset
{
  if ([_missingIDs containsObject: asset.uniqueID])
    return _(@"File not found");
  NSString *line = [self kindOfAsset: asset];
  if (asset.mediaType != VEMediaTypeImage)
    line = [line stringByAppendingFormat: @" %@",
                 [self durationOfAsset: asset]];
  if (asset.mediaType != VEMediaTypeAudio)
    line = [line stringByAppendingFormat: @" %dx%d", asset.width,
                 asset.height];
  return line;
}

/* The louder of every stretch, for the picture of a sound. Read once: the
 * file with the peaks of a long song is large. */
- (NSArray<NSNumber *> *)soundBarsForAsset:(VEMediaAsset *)asset
{
  if (asset.uniqueID == nil)
    return nil;
  NSArray<NSNumber *> *bars = _soundBars[asset.uniqueID];
  if (bars != nil)
    return bars;

  NSMutableArray<NSNumber *> *loudest = [NSMutableArray array];
  NSData *data = [[VEWaveformCache sharedCache] waveformDataForAsset: asset];
  NSArray<NSNumber *> *peaks = data == nil ? nil
    : [NSPropertyListSerialization propertyListWithData: data
                                                options: NSPropertyListImmutable
                                                 format: NULL
                                                  error: NULL][@"peaks"];
  NSUInteger count = [peaks count];
  for (NSUInteger bar = 0; count >= kSoundBars && bar < kSoundBars; bar++)
    {
      double loud = 0.0;
      for (NSUInteger i = bar * count / kSoundBars;
           i < (bar + 1) * count / kSoundBars; i++)
        loud = MAX(loud, [peaks[i] doubleValue]);
      [loudest addObject: @(loud)];
    }
  _soundBars[asset.uniqueID] = loudest;
  return loudest;
}

/* NO while the sound has not been read yet. */
- (BOOL)drawSoundOfAsset:(VEMediaAsset *)asset inRect:(NSRect)thumb
{
  NSArray<NSNumber *> *bars = [self soundBarsForAsset: asset];
  if ([bars count] == 0)
    return NO;
  double loudest = [[bars valueForKeyPath: @"@max.doubleValue"] doubleValue];
  [[NSColor colorWithCalibratedRed: 0.25 green: 0.55 blue: 0.32
                             alpha: 1.0] setFill];
  CGFloat step = (NSWidth(thumb) - 8.0) / [bars count];
  for (NSUInteger i = 0; i < [bars count]; i++)
    {
      /* Relative to the loudest: a quiet recording is still a sound. */
      double part = loudest > 0.0 ? [bars[i] doubleValue] / loudest : 0.0;
      CGFloat height = MAX(2.0, part * (NSHeight(thumb) - 24.0));
      NSRectFill(NSMakeRect(NSMinX(thumb) + 4.0 + i * step,
                            NSMidY(thumb) - height / 2.0,
                            step - 1.0, height));
    }
  return YES;
}

/* Drawn rather than written: the fonts here have no signs for this. */
- (void)drawSignForType:(VEMediaType)type inRect:(NSRect)thumb
{
  CGFloat x = NSMidX(thumb), y = NSMidY(thumb);
  NSColor *grey = [NSColor colorWithCalibratedWhite: 0.55 alpha: 1.0];
  [grey set];
  NSBezierPath *path = [NSBezierPath bezierPath];
  if (type == VEMediaTypeAudio)
    {
      /* Two notes under a beam. */
      [path appendBezierPathWithOvalInRect: NSMakeRect(x - 16, y + 8, 11, 9)];
      [path appendBezierPathWithOvalInRect: NSMakeRect(x + 5, y + 4, 11, 9)];
      [path appendBezierPathWithRect: NSMakeRect(x - 7, y - 14, 2, 27)];
      [path appendBezierPathWithRect: NSMakeRect(x + 14, y - 18, 2, 27)];
      [path moveToPoint: NSMakePoint(x - 7, y - 14)];
      [path lineToPoint: NSMakePoint(x + 16, y - 18)];
      [path lineToPoint: NSMakePoint(x + 16, y - 12)];
      [path lineToPoint: NSMakePoint(x - 7, y - 8)];
      [path closePath];
      [path fill];
      return;
    }
  NSRect frame = NSMakeRect(x - 22, y - 16, 44, 32);
  NSBezierPath *outline =
    [NSBezierPath bezierPathWithRoundedRect: frame xRadius: 3 yRadius: 3];
  [outline setLineWidth: 2.0];
  [outline stroke];
  if (type == VEMediaTypeImage)
    {
      /* A hill under the sun. */
      [path moveToPoint: NSMakePoint(NSMinX(frame) + 4, NSMaxY(frame) - 4)];
      [path lineToPoint: NSMakePoint(x - 4, y - 4)];
      [path lineToPoint: NSMakePoint(NSMaxX(frame) - 4, NSMaxY(frame) - 4)];
      [path closePath];
      [path appendBezierPathWithOvalInRect: NSMakeRect(x + 8, y - 11, 8, 8)];
    }
  else
    {
      /* The sign for playing. */
      [path moveToPoint: NSMakePoint(x - 6, y - 9)];
      [path lineToPoint: NSMakePoint(x + 9, y)];
      [path lineToPoint: NSMakePoint(x - 6, y + 9)];
      [path closePath];
    }
  [path fill];
}

/* A tick in the corner says that the film uses this. */
- (void)drawUsedSignInRect:(NSRect)thumb
{
  NSRect disc = NSMakeRect(NSMaxX(thumb) - 20, NSMinY(thumb) + 4, 16, 16);
  [[NSColor whiteColor] set];
  [[NSBezierPath bezierPathWithOvalInRect: NSInsetRect(disc, -1, -1)] fill];
  [[NSColor colorWithCalibratedRed: 0.16 green: 0.55 blue: 0.24
                             alpha: 1.0] set];
  [[NSBezierPath bezierPathWithOvalInRect: disc] fill];
  [[NSColor whiteColor] set];
  NSBezierPath *tick = [NSBezierPath bezierPath];
  [tick setLineWidth: 2.0];
  [tick moveToPoint: NSMakePoint(NSMinX(disc) + 4, NSMinY(disc) + 8.5)];
  [tick lineToPoint: NSMakePoint(NSMinX(disc) + 7, NSMinY(disc) + 11.5)];
  [tick lineToPoint: NSMakePoint(NSMinX(disc) + 12, NSMinY(disc) + 5)];
  [tick stroke];
}

#pragma mark - Tool tips

- (NSString *)toolTipForAsset:(VEMediaAsset *)asset
{
  NSString *use = [_missingIDs containsObject: asset.uniqueID]
    ? _(@"The file was moved, renamed or deleted.")
    : ([_usedIDs containsObject: asset.uniqueID]
         ? _(@"Used in the film.")
         : _(@"Not used in the film yet. Double-click to add it."));
  NSString *kind = asset.mediaType == VEMediaTypeImage
    ? [NSString stringWithFormat: @"%@, %dx%d", [self kindOfAsset: asset],
                asset.width, asset.height]
    : (asset.mediaType == VEMediaTypeAudio
         ? [NSString stringWithFormat: @"%@, %@", [self kindOfAsset: asset],
                     [self durationOfAsset: asset]]
         : [NSString stringWithFormat: @"%@, %@, %dx%d",
                     [self kindOfAsset: asset], [self durationOfAsset: asset],
                     asset.width, asset.height]);
  return [@[ asset.name ?: @"", kind, use, asset.fileURL.path ?: @"" ]
           componentsJoinedByString: @"\n"];
}

/* One area for every file; the owner is asked when the pointer rests. */
- (void)renewToolTips
{
  [self removeAllToolTips];
  for (NSUInteger i = 0; i < [_displayed count]; i++)
    [self addToolTipRect: [[self cellFrameForIndex: i] wholeRect]
                   owner: self
                userData: NULL];
}

- (NSString *)view:(NSView *)view
  stringForToolTip:(NSToolTipTag)tag
             point:(NSPoint)point
          userData:(void *)data
{
  (void)view;
  (void)tag;
  (void)data;
  NSInteger index = [self displayIndexAtPoint: point];
  return index < 0 ? nil : [self toolTipForAsset: _displayed[index]];
}

- (void)drawInsertionIndicator
{
  if (_reorderInsertionIndex < 0)
    return;

  NSInteger columns = [self columnsForWidth: self.bounds.size.width];
  NSInteger row = _reorderInsertionIndex / columns;
  NSInteger column = _reorderInsertionIndex % columns;

  CGFloat x;
  if (column == 0 && row == 0 && _reorderInsertionIndex == 0)
    {
      x = kGridMargin + 2;
    }
  else if (column == 0)
    {
      x = kGridMargin + [self cellWidth] + kCellGap / 2;
    }
  else
    {
      x = kGridMargin + (column - 1) * ([self cellWidth] + kCellGap)
          + [self cellWidth] + kCellGap / 2;
    }

  CGFloat y = [self gridTop]
              + row * (kThumbHeight + 34 + kCellGap);

  [[NSColor colorWithCalibratedRed: 0.15 green: 0.4 blue: 0.85
                             alpha: 1.0] setStroke];
  [NSBezierPath setDefaultLineWidth: 2.0];
  [NSBezierPath strokeLineFromPoint: NSMakePoint(x, y - 4)
                             toPoint: NSMakePoint(x, y + kThumbHeight + 30)];
}

#pragma mark - Mouse handling

- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder: self];

  NSPoint p = [self convertPoint: event.locationInWindow fromView: nil];
  _mouseDownPoint = p;
  _dragArmed = NO;

  NSInteger index = [self displayIndexAtPoint: p];
  BOOL extend = (event.modifierFlags & (NSShiftKeyMask | NSCommandKeyMask))
                != 0;

  if (index < 0)
    {
      [_selectedIDs removeAllObjects];
      [self notifySelectionChanged];
      [self setNeedsDisplay: YES];
      return;
    }

  VEMediaAsset *asset = _displayed[index];
  if (event.clickCount == 2)
    {
      if (![_selectedIDs containsObject: asset.uniqueID])
        {
          [_selectedIDs removeAllObjects];
          [_selectedIDs addObject: asset.uniqueID];
        }
      [self notifySelectionChanged];
      if (_delegate
          && [_delegate respondsToSelector:
                @selector(mediaBrowserDidRequestAddToTimeline:)])
        [_delegate mediaBrowserDidRequestAddToTimeline: self];
      return;
    }

  if (extend)
    {
      if ([_selectedIDs containsObject: asset.uniqueID])
        [_selectedIDs removeObject: asset.uniqueID];
      else
        [_selectedIDs addObject: asset.uniqueID];
      _anchorIndex = index;
    }
  else if (![_selectedIDs containsObject: asset.uniqueID])
    {
      [_selectedIDs removeAllObjects];
      [_selectedIDs addObject: asset.uniqueID];
      _anchorIndex = index;
    }
  else
    _dragArmed = YES;           // selection drag may follow

  [self notifySelectionChanged];
  [self setNeedsDisplay: YES];
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint p = [self convertPoint: event.locationInWindow fromView: nil];
  if (!_dragArmed
      && (fabs(p.x - _mouseDownPoint.x) < kDragThreshold
          && fabs(p.y - _mouseDownPoint.y) < kDragThreshold))
    return;

  NSArray<VEMediaAsset *> *selected = [self selectedAssets];
  if ([selected count] == 0)
    return;

  _dragArmed = YES;
  NSPasteboard *board = [NSPasteboard pasteboardWithName: NSDragPboard];
  [board declareTypes: @[ VEMediaBrowserAssetsPasteboardType ]
                owner: self];
  [self writeAssets: selected toPasteboard: board];

  NSImage *image = [self dragImageForAssets: selected];
  /* Beside the pointer, so that the marker in the timeline is seen. */
  [self dragImage: image
               at: NSMakePoint(p.x + 8, p.y + [image size].height + 8)
           offset: NSZeroSize
            event: event
       pasteboard: board
           source: self
        slideBack: NO];
  /* The drag is over when this returns. */
  _dragArmed = NO;
}

/* For sound, which has no picture: a bar in the grey of a selection. */
- (NSImage *)plainDragImage
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithBitmapDataPlanes: NULL
                  pixelsWide: (NSInteger)kDragImageWidth
                  pixelsHigh: 24
               bitsPerSample: 8
             samplesPerPixel: 3
                    hasAlpha: NO
                    isPlanar: NO
              colorSpaceName: NSCalibratedRGBColorSpace
                 bytesPerRow: 0
                bitsPerPixel: 0] autorelease];
  memset([rep bitmapData], 0x80, [rep bytesPerRow] * [rep pixelsHigh]);
  NSImage *image = [[[NSImage alloc]
    initWithSize: NSMakeSize(kDragImageWidth, 24)] autorelease];
  [image addRepresentation: rep];
  return image;
}

/* What hangs at the pointer: the picture of the first medium, small. */
- (NSImage *)dragImageForAssets:(NSArray<VEMediaAsset *> *)assets
{
  NSImage *picture = [self thumbnailForAsset: [assets firstObject]];
  NSImage *image = [[picture copy] autorelease];
  NSSize size = [image size];
  if (image == nil || size.width <= 0 || size.height <= 0)
    return [self plainDragImage];
  [image setScalesWhenResized: YES];
  [image setSize: NSMakeSize(kDragImageWidth,
                             kDragImageWidth * size.height / size.width)];
  return image;
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)isLocal
{
  (void) isLocal;
  return NSDragOperationCopy | NSDragOperationMove;
}

- (void)writeAssets:(NSArray<VEMediaAsset *> *)assets
       toPasteboard:(NSPasteboard *)board
{
  NSMutableArray *payload = [NSMutableArray array];
  NSMutableArray *filenames = [NSMutableArray array];
  for (VEMediaAsset *asset in assets)
    {
      [payload addObject: [asset serializedRepresentation]];
      if (asset.fileURL.path != nil)
        [filenames addObject: asset.fileURL.path];
    }
  [board setPropertyList: payload
                 forType: VEMediaBrowserAssetsPasteboardType];
  if ([filenames count] > 0)
    [board setPropertyList: filenames forType: NSFilenamesPboardType];
}

#pragma mark - Drop target (import by drag-and-drop + local reorder)

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
{
  /* What comes from here is here already; its files must not be imported
   * a second time. */
  if ([sender draggingSource] == self)
    return NSDragOperationNone;
  if ([sender.draggingPasteboard.types containsObject: NSFilenamesPboardType])
    return NSDragOperationCopy;
  NSArray *types = sender.draggingPasteboard.types;
  if ([types containsObject: @"public.png"]
      || [types containsObject: @"public.jpeg"]
      || [types containsObject: @"public.gif"]
      || [types containsObject: @"public.tiff"]
      || [types containsObject: @"public.image"])
    return NSDragOperationCopy;
  if ([sender.draggingPasteboard.types
        containsObject: VEMediaBrowserAssetsPasteboardType])
    {
      _reorderDragActive = YES;
      _reorderSourceIndex = [self displayIndexAtPoint:
                              [self convertPoint: sender.draggingLocation
                                      fromView: nil]];
      return NSDragOperationMove;
    }
  return NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id <NSDraggingInfo>)sender
{
  if ([sender draggingSource] == self)
    return NSDragOperationNone;
  if ([sender.draggingPasteboard.types containsObject: NSFilenamesPboardType])
    return NSDragOperationCopy;

  NSArray *types = sender.draggingPasteboard.types;
  if ([types containsObject: @"public.png"]
      || [types containsObject: @"public.jpeg"]
      || [types containsObject: @"public.gif"]
      || [types containsObject: @"public.tiff"]
      || [types containsObject: @"public.image"])
    return NSDragOperationCopy;

  if (!_reorderDragActive)
    return NSDragOperationNone;

  NSPoint p = [self convertPoint: sender.draggingLocation fromView: nil];
  NSInteger index = [self displayIndexAtPoint: p];

  if (index < 0)
    index = (NSInteger)[_displayed count];

  _reorderInsertionIndex = index;
  [self setNeedsDisplay: YES];
  return NSDragOperationMove;
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
{
  (void) sender;
  _reorderDragActive = NO;
  [self setNeedsDisplay: YES];
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)sender
{
  if ([sender.draggingPasteboard.types
        containsObject: NSFilenamesPboardType])
    {
      NSArray *files = [sender.draggingPasteboard
        propertyListForType: NSFilenamesPboardType];
      if (![files isKindOfClass: [NSArray class]])
        return NO;

      NSMutableArray *urls = [NSMutableArray array];
      for (NSString *path in (NSArray *) files)
        [urls addObject: [NSURL fileURLWithPath: path]];

      if ([urls count] > 0 && _delegate
          && [_delegate respondsToSelector:
                @selector(mediaBrowser:didDropFiles:)])
        [_delegate mediaBrowser: self didDropFiles: urls];
      return YES;
    }

  NSData *fileURLData = nil;
  if ([[sender.draggingPasteboard types] containsObject: @"public.file-url"])
    fileURLData = [sender.draggingPasteboard dataForType: @"public.file-url"];

  if (fileURLData)
    {
      NSString *urlString = [[[NSString alloc] initWithData: fileURLData
                                                   encoding: NSUTF8StringEncoding] autorelease];
      if ([urlString isKindOfClass: [NSString class]] && [urlString length] > 0)
        {
          NSURL *url = [NSURL URLWithString: urlString];
          if (url && _delegate
              && [_delegate respondsToSelector: @selector(mediaBrowser:didDropFiles:)])
            [_delegate mediaBrowser: self didDropFiles: @[ url ]];
          return YES;
        }
    }

  NSArray *types = sender.draggingPasteboard.types;
  if ([types containsObject: @"public.png"]
      || [types containsObject: @"public.jpeg"]
      || [types containsObject: @"public.gif"]
      || [types containsObject: @"public.tiff"]
      || [types containsObject: @"public.image"])
    {
      NSString *pasteboardType = nil;
      NSString *extension = @"png";
      if ([types containsObject: @"public.png"])
        {
          pasteboardType = @"public.png";
          extension = @"png";
        }
      else if ([types containsObject: @"public.jpeg"])
        {
          pasteboardType = @"public.jpeg";
          extension = @"jpg";
        }
      else if ([types containsObject: @"public.gif"])
        {
          pasteboardType = @"public.gif";
          extension = @"gif";
        }
      else if ([types containsObject: @"public.tiff"])
        {
          pasteboardType = @"public.tiff";
          extension = @"tiff";
        }
      else
        {
          pasteboardType = @"public.image";
          extension = @"png";
        }

      NSData *imageData = [sender.draggingPasteboard dataForType: pasteboardType];
      if (!imageData)
        return NO;

      if (_delegate && [_delegate respondsToSelector: @selector(mediaBrowser:didDropData:withExtension:)])
        [_delegate mediaBrowser: self didDropData: imageData withExtension: extension];
      return YES;
    }

  if (_reorderDragActive
      && [_delegate
            respondsToSelector:
              @selector(mediaBrowser:requestReorderOfAsset:fromIndex:toIndex:)])
    {
      if (_reorderSourceIndex >= 0
          && _reorderSourceIndex < (NSInteger)[_displayed count])
        {
          VEMediaAsset *asset = _displayed[_reorderSourceIndex];
          [_delegate mediaBrowser: self
              requestReorderOfAsset: asset
                          fromIndex: _reorderSourceIndex
                            toIndex: _reorderInsertionIndex];
        }
      return YES;
    }

  return NO;
}

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
{
  (void) sender;
  _reorderDragActive = NO;
  [self setNeedsDisplay: YES];
}

#pragma mark - Context menu

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  NSPoint p = [self convertPoint: event.locationInWindow fromView: nil];
  NSInteger index = [self displayIndexAtPoint: p];
  if (index >= 0
      && ![_selectedIDs containsObject: _displayed[index].uniqueID])
    {
      [_selectedIDs removeAllObjects];
      [_selectedIDs addObject: _displayed[index].uniqueID];
      [self notifySelectionChanged];
      [self setNeedsDisplay: YES];
    }

  NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
  [menu setAutoenablesItems: NO];
  if (index < 0)
    {
      [self addItemTo: menu title: _(@"Import Media...")
               action: @selector(importMedia:) target: nil enabled: YES];
      return menu;
    }
  NSArray<VEMediaAsset *> *selected = [self selectedAssets];
  BOOL one = [selected count] == 1;
  [self addItemTo: menu title: _(@"Add to Film")
           action: @selector(addAction:) target: self enabled: YES];
  [menu addItem: [NSMenuItem separatorItem]];
  [self addItemTo: menu title: _(@"Rename...")
           action: @selector(renameAction:) target: self enabled: one];
  [self addItemTo: menu title: _(@"Show in Folder")
           action: @selector(showInFolderAction:) target: self
          enabled: one && ![_missingIDs containsObject:
                              [[selected firstObject] uniqueID]]];
  if ([_missingIDs count] > 0)
    [self addItemTo: menu title: _(@"Locate Missing Media...")
             action: @selector(locateAction:) target: self enabled: YES];
  [menu addItem: [NSMenuItem separatorItem]];
  [self addItemTo: menu title: _(@"Remove from Project")
           action: @selector(removeAction:) target: self enabled: YES];
  return menu;
}

- (void)addItemTo:(NSMenu *)menu
            title:(NSString *)title
           action:(SEL)action
           target:(id)target
          enabled:(BOOL)enabled
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: title
                                                action: action
                                         keyEquivalent: @""];
  [item setTarget: target];
  [item setEnabled: enabled];
  [menu addItem: item];
  [item release];
}

- (void)showInFolderAction:(id)sender
{
  (void)sender;
  NSString *path = [[[[self selectedAssets] firstObject] fileURL] path];
  if (path != nil)
    [[NSWorkspace sharedWorkspace] selectFile: path
                     inFileViewerRootedAtPath: @""];
}

- (void)locateAction:(id)sender
{
  (void)sender;
  if ([_delegate respondsToSelector:
         @selector(mediaBrowserDidRequestMissingMedia:)])
    [_delegate mediaBrowserDidRequestMissingMedia: self];
}

- (void)addAction:(id)sender
{
  (void) sender;
  if (_delegate
      && [_delegate respondsToSelector:
            @selector(mediaBrowserDidRequestAddToTimeline:)])
    [_delegate mediaBrowserDidRequestAddToTimeline: self];
}

- (void)renameAction:(id)sender
{
  (void) sender;
  NSArray *selected = [self selectedAssets];
  if ([selected count] != 1)
    return;
  if (_delegate
      && [_delegate respondsToSelector:
            @selector(mediaBrowser:requestRenameOfAsset:)])
    [_delegate mediaBrowser: self requestRenameOfAsset:
                                     selected.firstObject];
}

- (void)removeAction:(id)sender
{
  (void) sender;
  NSArray *selected = [self selectedAssets];
  if ([selected count] == 0)
    return;
  if (_delegate
      && [_delegate respondsToSelector:
            @selector(mediaBrowser:requestRemovalOfAssets:)])
    [_delegate mediaBrowser: self requestRemovalOfAssets: selected];
}

#pragma mark - Keyboard

/* The browser can be used without a mouse (SPEC 41): arrows walk the
 * grid, shift extends the choice, Return adds, Delete removes and F2
 * renames, as in file managers. */
- (void)keyDown:(NSEvent *)event
{
  NSString *characters = [event charactersIgnoringModifiers];
  if ([characters length] == 0 || [_displayed count] == 0)
    {
      [super keyDown: event];
      return;
    }
  if (([event modifierFlags] & NSCommandKeyMask) != 0)
    {
      [super keyDown: event];
      return;
    }
  BOOL extend = ([event modifierFlags] & NSShiftKeyMask) != 0;
  NSInteger columns = [self columnsForWidth: self.bounds.size.width];
  NSInteger last = (NSInteger)[_displayed count] - 1;
  NSInteger current = [self focusedIndex];

  switch ([characters characterAtIndex: 0])
    {
      case NSLeftArrowFunctionKey:
        [self moveChoiceTo: current < 0 ? 0 : current - 1 extend: extend];
        return;
      case NSRightArrowFunctionKey:
        [self moveChoiceTo: current < 0 ? 0 : current + 1 extend: extend];
        return;
      case NSUpArrowFunctionKey:
        [self moveChoiceTo: current < 0 ? 0 : current - columns
                    extend: extend];
        return;
      case NSDownArrowFunctionKey:
        [self moveChoiceTo: current < 0 ? 0 : current + columns
                    extend: extend];
        return;
      case NSHomeFunctionKey:
        [self moveChoiceTo: 0 extend: extend];
        return;
      case NSEndFunctionKey:
        [self moveChoiceTo: last extend: extend];
        return;
      case '\r':
      case '\n':
      case 0x03:
        [self addAction: self];
        return;
      case 0x7F:
      case 0x08:
      case NSDeleteFunctionKey:
        [self removeAction: self];
        return;
      case NSF2FunctionKey:
        [self renameAction: self];
        return;
      default:
        [super keyDown: event];
        return;
    }
}

/* Where the keyboard is in the grid: the file last chosen. */
- (NSInteger)focusedIndex
{
  if ([_selectedIDs count] == 0)
    return -1;
  NSString *lastChosen = [_selectedIDs lastObject];
  for (NSUInteger i = 0; i < [_displayed count]; i++)
    if ([[_displayed[i] uniqueID] isEqualToString: lastChosen])
      return (NSInteger)i;
  return -1;
}

- (void)moveChoiceTo:(NSInteger)index extend:(BOOL)extend
{
  index = MAX(0, MIN(index, (NSInteger)[_displayed count] - 1));
  NSString *assetID = [_displayed[index] uniqueID];
  if (extend)
    {
      [_selectedIDs removeObject: assetID];
      [_selectedIDs addObject: assetID];
    }
  else
    {
      [_selectedIDs removeAllObjects];
      [_selectedIDs addObject: assetID];
      _anchorIndex = index;
    }
  [self scrollRectToVisible: [[self cellFrameForIndex: index] wholeRect]];
  [self notifySelectionChanged];
  [self setNeedsDisplay: YES];
}

#pragma mark - Selection notification

- (void)notifySelectionChanged
{
  if (_delegate
      && [_delegate respondsToSelector:
            @selector(mediaBrowserDidChangeSelection:)])
    [_delegate mediaBrowserDidChangeSelection: self];
}

@end

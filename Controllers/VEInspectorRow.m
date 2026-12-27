/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEInspectorRow.h"
#import "VELook.h"
#import "VENumberText.h"

static const CGFloat kRowHeight = 22.0;
static const CGFloat kRowGap = 4.0;
static const CGFloat kControlGap = 6.0;
/* Fits "-12.0 dB" and "00:00:12:24" is given the whole width instead. */
static const CGFloat kFieldWidth = 66.0;
static const CGFloat kLongTextHeight = 72.0;
static const CGFloat kRemoveButtonWidth = 76.0;
static const CGFloat kArrowWidth = 24.0;
/* How close to its neutral value a slider catches, as a part of its way. */
static const double kCatch = 0.015;

/* The choice a popup shows while the clips differ. */
static NSString * const kMixedChoice = @"VEInspectorMixed";

static NSFont *RowFont(void)
{
  return [NSFont systemFontOfSize: 11];
}

/* -boundingRectWithSize:options:attributes: returns the height of a single
 * line, so the text system measures. */
static CGFloat HeightOfText(NSString *text, NSFont *font, CGFloat width)
{
  NSTextStorage *storage = [[NSTextStorage alloc]
    initWithString: text attributes: @{ NSFontAttributeName: font }];
  NSLayoutManager *layout = [[NSLayoutManager alloc] init];
  /* A text field keeps two points free on either side. */
  NSTextContainer *container = [[NSTextContainer alloc]
    initWithContainerSize: NSMakeSize(MAX(1.0, width - 4.0), 1.0e6)];
  [container setLineFragmentPadding: 0.0];
  [layout addTextContainer: container];
  [storage addLayoutManager: layout];
  [layout glyphRangeForTextContainer: container];
  CGFloat height = ceil(NSHeight([layout usedRectForTextContainer: container]));
  [container release];
  [layout release];
  [storage release];
  return height;
}

/* The wheel moves the inspector, whatever is under the pointer: a slider
 * would take it and change the clip while somebody only looks for a row. */
@interface VEInspectorSlider : NSSlider
@end

@implementation VEInspectorSlider

- (void)scrollWheel:(NSEvent *)event
{
  [[self nextResponder] scrollWheel: event];
}

@end

@interface VEInspectorPopUp : NSPopUpButton
@end

@implementation VEInspectorPopUp

- (void)scrollWheel:(NSEvent *)event
{
  [[self nextResponder] scrollWheel: event];
}

@end

/* A click that begins editing selects what is there, as Tab does, so that
 * typing replaces the number instead of adding digits to it. The next click
 * sets the insertion point. */
@interface VEInspectorField : NSTextField
@end

@implementation VEInspectorField
{
  BOOL _beganEditing;
}

- (BOOL)becomeFirstResponder
{
  _beganEditing = [super becomeFirstResponder];
  return _beganEditing;
}

- (void)mouseDown:(NSEvent *)event
{
  BOOL began = _beganEditing;
  _beganEditing = NO;
  [super mouseDown: event];
  NSText *editor = [self currentEditor];
  if (began && editor != nil && [editor selectedRange].length == 0)
    [editor selectAll: self];
}

@end

@implementation VEInspectorRow
{
  NSScrollView *_textScroller;
  NSString *_shownText;
}

@synthesize identifier = _identifier, kind = _kind, label = _label;
@synthesize moveUp = _moveUp, moveDown = _moveDown;
@synthesize upButton = _upButton, downButton = _downButton;
@synthesize removeButton = _removeButton;
@synthesize toolTip = _toolTip, undoName = _undoName, enabled = _enabled;
@synthesize sharable = _sharable, value = _value, change = _change;
@synthesize clipsCommand = _clipsCommand;
@synthesize command = _command, perform = _perform, intercept = _intercept;
@synthesize defaultValue = _defaultValue, reset = _reset;
@synthesize minimum = _minimum, maximum = _maximum, lowest = _lowest;
@synthesize highest = _highest, format = _format, logarithmic = _logarithmic;
@synthesize choices = _choices, reasonAgainst = _reasonAgainst;
@synthesize labelField = _labelField, slider = _slider, field = _field;
@synthesize popup = _popup, button = _button, textView = _textView;

- (instancetype)initWithIdentifier:(NSString *)identifier
                              kind:(VEInspectorRowKind)kind
                             label:(NSString *)label
{
  self = [super init];
  if (self != nil)
    {
      _identifier = [identifier copy];
      _kind = kind;
      _label = [label copy];
      _enabled = YES;
      _sharable = YES;
    }
  return self;
}

+ (instancetype)rowWithIdentifier:(NSString *)identifier
                             kind:(VEInspectorRowKind)kind
                            label:(NSString *)label
{
  return [[[self alloc] initWithIdentifier: identifier
                                      kind: kind
                                     label: label] autorelease];
}

+ (instancetype)numberWithIdentifier:(NSString *)identifier
                               label:(NSString *)label
                             minimum:(double)minimum
                             maximum:(double)maximum
                              format:(NSString *)format
{
  VEInspectorRow *row = [self rowWithIdentifier: identifier
                                           kind: VEInspectorRowNumber
                                          label: label];
  row.minimum = row.lowest = minimum;
  row.maximum = row.highest = maximum;
  row.format = format;
  return row;
}

+ (instancetype)noteWithText:(NSString *)text
{
  return [self rowWithIdentifier: [@"note." stringByAppendingString: text]
                            kind: VEInspectorRowNote
                           label: text];
}

+ (NSArray<NSArray *> *)choicesFromMenu:(NSMenu *)menu
{
  NSMutableArray *choices = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray])
    [choices addObject: @[ [item title],
                           [item representedObject] ?: @([item tag]) ]];
  return choices;
}

- (void)dealloc
{
  [self forgetControls];
  [_identifier release];
  [_label release];
  [_toolTip release];
  [_moveUp release];
  [_moveDown release];
  [_undoName release];
  [_value release];
  [_change release];
  [_command release];
  [_clipsCommand release];
  [_perform release];
  [_intercept release];
  [_defaultValue release];
  [_reset release];
  [_reasonAgainst release];
  [_format release];
  [_choices release];
  [super dealloc];
}

- (NSString *)structure
{
  NSMutableString *offered = [NSMutableString string];
  for (NSArray *choice in _choices)
    [offered appendFormat: @"%@,", choice[0]];
  return [NSString stringWithFormat: @"%@|%ld|%@|%d|%g|%g|%@|%@|%d%d|%@",
                   _identifier, (long)_kind, _label, _enabled, _minimum,
                   _maximum, _defaultValue, _format, _moveUp != nil,
                   _moveDown != nil, offered];
}

#pragma mark - Building

- (NSTextField *)addLabel:(NSString *)text toView:(NSView *)view
{
  NSTextField *label = [[NSTextField alloc] initWithFrame: NSZeroRect];
  [label setEditable: NO];
  [label setSelectable: NO];
  [label setBordered: NO];
  [label setBezeled: NO];
  [label setDrawsBackground: NO];
  [label setFont: RowFont()];
  [label setStringValue: text];
  [label setToolTip: _toolTip];
  [view addSubview: label];
  return label;
}

- (NSTextField *)addFieldToView:(NSView *)view
                         target:(id)target
                         action:(SEL)action
{
  NSTextField *field = [[VEInspectorField alloc] initWithFrame: NSZeroRect];
  [field setFont: RowFont()];
  [field setEditable: _enabled];
  [field setEnabled: _enabled];
  [field setToolTip: _toolTip];
  [field setTarget: target];
  [field setAction: action];
  /* Leaving a field takes over what was typed, like Return does. */
  [[field cell] setSendsActionOnEndEditing: YES];
  [[field cell] setScrollable: YES];
  [view addSubview: field];
  return field;
}

- (NSButton *)addButtonWithTitle:(NSString *)title
                            type:(NSButtonType)type
                          toView:(NSView *)view
                          target:(id)target
                          action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];
  [button setButtonType: type];
  if (type == NSMomentaryPushButton)
    [button setBezelStyle: [VELook pushButtonBezelStyle]];
  [button setTitle: title];
  [button setFont: RowFont()];
  [button setEnabled: _enabled];
  [button setToolTip: _toolTip];
  [button setTarget: target];
  [button setAction: action];
  [view addSubview: button];
  return button;
}

- (NSButton *)addArrow:(NSString *)image
                toView:(NSView *)view
                target:(id)target
                action:(SEL)action
{
  NSButton *button = [self addButtonWithTitle: @"" type: NSMomentaryPushButton
                                       toView: view target: target
                                       action: action];
  [button setImage: [NSImage imageNamed: image]];
  [button setImagePosition: NSImageOnly];
  return button;
}

- (void)buildControlsInView:(NSView *)view
                     target:(id)target
                valueAction:(SEL)valueAction
               buttonAction:(SEL)buttonAction
{
  [self forgetControls];
  switch (_kind)
    {
      case VEInspectorRowNumber:
        _labelField = [self addLabel: _label toView: view];
        _slider = [[VEInspectorSlider alloc] initWithFrame: NSZeroRect];
        [_slider setMinValue: [self positionOfNumber: _minimum]];
        [_slider setMaxValue: [self positionOfNumber: _maximum]];
        [_slider setContinuous: YES];
        [_slider setEnabled: _enabled];
        [_slider setToolTip: _toolTip];
        [_slider setTarget: target];
        [_slider setAction: valueAction];
        [view addSubview: _slider];
        _field = [self addFieldToView: view target: target
                               action: valueAction];
        [_field setAlignment: NSRightTextAlignment];
        break;

      case VEInspectorRowText:
        _labelField = [self addLabel: _label toView: view];
        _field = [self addFieldToView: view target: target
                               action: valueAction];
        break;

      case VEInspectorRowPopup:
        _labelField = [self addLabel: _label toView: view];
        _popup = [[VEInspectorPopUp alloc] initWithFrame: NSZeroRect
                                            pullsDown: NO];
        [_popup setFont: RowFont()];
        for (NSArray *choice in _choices)
          {
            [_popup addItemWithTitle: choice[0]];
            [[_popup lastItem] setRepresentedObject: choice[1]];
          }
        [_popup setEnabled: _enabled];
        [_popup setToolTip: _toolTip];
        [_popup setTarget: target];
        [_popup setAction: valueAction];
        [view addSubview: _popup];
        break;

      case VEInspectorRowCheckbox:
        _button = [self addButtonWithTitle: _label type: NSSwitchButton
                                    toView: view target: target
                                    action: valueAction];
        break;

      case VEInspectorRowButton:
        _button = [self addButtonWithTitle: _label
                                      type: NSMomentaryPushButton
                                    toView: view target: target
                                    action: buttonAction];
        break;

      case VEInspectorRowHeading:
        _button = [self addButtonWithTitle: _label type: NSSwitchButton
                                    toView: view target: target
                                    action: valueAction];
        [_button setFont: [NSFont boldSystemFontOfSize: 11]];
        _upButton = [self addArrow: @"common_ArrowUp" toView: view
                            target: target action: buttonAction];
        [_upButton setEnabled: _moveUp != nil];
        [_upButton setToolTip:
          _(@"Apply this effect earlier. Effects work one after the other, so their order can change the result")];
        _downButton = [self addArrow: @"common_ArrowDown" toView: view
                              target: target action: buttonAction];
        [_downButton setEnabled: _moveDown != nil];
        [_downButton setToolTip:
          _(@"Apply this effect later. Effects work one after the other, so their order can change the result")];
        _removeButton = [self addButtonWithTitle: _(@"Remove")
                                            type: NSMomentaryPushButton
                                          toView: view target: target
                                          action: buttonAction];
        [_removeButton setToolTip: _(@"Take this effect off the clip")];
        break;

      case VEInspectorRowNote:
        _labelField = [self addLabel: _label toView: view];
        [[_labelField cell] setWraps: YES];
        [_labelField setTextColor: [NSColor secondaryLabelColor]];
        break;

      case VEInspectorRowLongText:
        _textScroller = [[NSScrollView alloc] initWithFrame:
          NSMakeRect(0, 0, 200, kLongTextHeight)];
        [_textScroller setHasVerticalScroller: YES];
        [_textScroller setAutohidesScrollers: YES];
        [_textScroller setBorderType: NSBezelBorder];
        NSSize inside = [_textScroller contentSize];
        _textView = [[NSTextView alloc] initWithFrame:
          NSMakeRect(0, 0, inside.width, inside.height)];
        [_textView setMinSize: NSMakeSize(0, 0)];
        [_textView setMaxSize: NSMakeSize(1.0e6, 1.0e6)];
        [_textView setVerticallyResizable: YES];
        [_textView setHorizontallyResizable: NO];
        [_textView setAutoresizingMask: NSViewWidthSizable];
        [[_textView textContainer]
          setContainerSize: NSMakeSize(inside.width, 1.0e6)];
        [[_textView textContainer] setWidthTracksTextView: YES];
        [_textView setFont: RowFont()];
        [_textView setRichText: NO];
        [_textScroller setToolTip: _toolTip];
        [_textView setDelegate: target];
        [_textScroller setDocumentView: _textView];
        [view addSubview: _textScroller];
        break;
    }
}

- (void)forgetControls
{
  NSControl *controls[] = { _labelField, _slider, _field, _popup, _button,
                            _upButton, _downButton, _removeButton };
  for (int i = 0; i < 8; i++)
    {
      [controls[i] setTarget: nil];
      [controls[i] removeFromSuperview];
    }
  [_textView setDelegate: nil];
  [_textScroller removeFromSuperview];
  DESTROY(_labelField);
  DESTROY(_slider);
  DESTROY(_field);
  DESTROY(_popup);
  DESTROY(_button);
  DESTROY(_upButton);
  DESTROY(_downButton);
  DESTROY(_removeButton);
  DESTROY(_textView);
  DESTROY(_textScroller);
  DESTROY(_shownText);
}

- (BOOL)ownsControl:(id)control
{
  return control != nil
    && (control == _slider || control == _field || control == _popup
        || control == _button || control == _textView
        || control == _upButton || control == _downButton
        || control == _removeButton);
}

- (void)performActionOfButton:(id)button
{
  void (^action)(id sender) = button == _upButton ? _moveUp
    : button == _downButton ? _moveDown : _perform;
  if (action != nil)
    action(button);
}

#pragma mark - Values

- (double)positionOfNumber:(double)number
{
  return _logarithmic ? log2(number) : number;
}

- (double)numberAtPosition:(double)position
{
  return _logarithmic ? exp2(position) : position;
}

- (NSString *)textForValue:(id)value
{
  if (![value isKindOfClass: [NSNumber class]] || _format == nil)
    return [value description] ?: @"";
  NSString *text = [VENumberText stringWithFormat: _format, [value doubleValue]];
  /* What rounds to nothing has no sign. */
  if ([text hasPrefix: @"-"]
      && [VENumberText doubleFromString: text] == 0.0)
    text = [text substringFromIndex: 1];
  return text;
}

- (void)showValue:(id)value exceptIn:(id)control
{
  if (_field != nil)
    {
      NSString *text = value != nil ? [self textForValue: value]
                                    : _(@"Mixed");
      /* What somebody is typing is not swept away by a refresh that has
       * nothing new to say. */
      if (![text isEqualToString: _shownText]
          || ([_field currentEditor] == nil
              && ![text isEqualToString: [_field stringValue]]))
        [_field setStringValue: text];
      ASSIGNCOPY(_shownText, text);
    }
  if (_slider != nil && _slider != control && value != nil)
    [_slider setDoubleValue: [self positionOfNumber: [value doubleValue]]];
  if (_popup != nil)
    {
      NSInteger mixed =
        [_popup indexOfItemWithRepresentedObject: kMixedChoice];
      if (value == nil && mixed < 0)
        {
          [_popup insertItemWithTitle: _(@"Mixed") atIndex: 0];
          [[_popup itemAtIndex: 0] setRepresentedObject: kMixedChoice];
        }
      else if (value != nil && mixed >= 0)
        [_popup removeItemAtIndex: mixed];
      NSInteger index = value == nil ? 0
        : [_popup indexOfItemWithRepresentedObject: value];
      if (index < 0)
        [_popup selectItem: nil];
      else
        [_popup selectItemAtIndex: index];
    }
  if (_kind == VEInspectorRowCheckbox || _kind == VEInspectorRowHeading)
    {
      /* A click never gives back the mixed state. */
      [_button setAllowsMixedState: value == nil];
      [_button setState: value == nil ? NSMixedState
                          : [value boolValue] ? NSOnState : NSOffState];
    }
  if (_kind == VEInspectorRowNote)
    [_labelField setStringValue: value ?: @""];
  if (_textView != nil && ![[_textView string] isEqualToString: value ?: @""])
    [_textView setString: value ?: @""];
}

- (void)showReasonAgainst:(NSString *)reason
{
  NSControl *controls[] = { _slider, _field, _popup, _button };
  for (int i = 0; i < 4; i++)
    {
      [controls[i] setEnabled: _enabled && reason == nil];
      [controls[i] setToolTip: reason ?: _toolTip];
    }
}

- (BOOL)fieldWasEdited
{
  return _field != nil
    && ![[_field stringValue] isEqualToString: _shownText ?: @""];
}

- (NSNumber *)numberFromText:(NSString *)text
{
  NSNumber *number = [VENumberText numberFromString: text];
  if (number == nil)
    return nil;
  return @(MAX(_lowest, MIN(_highest, [number doubleValue])));
}

- (NSNumber *)numberFromSlider
{
  double position = [_slider doubleValue];
  double way = [_slider maxValue] - [_slider minValue];
  if (_defaultValue != nil)
    {
      double neutral =
        [self positionOfNumber: [_defaultValue doubleValue]];
      if (fabs(position - neutral) < kCatch * way)
        return _defaultValue;
    }
  /* The number is the one that is shown, not one with digits nobody sees. */
  NSString *text =
    [self textForValue: @([self numberAtPosition: position])];
  return @(MAX(_minimum,
               MIN(_maximum, [VENumberText doubleFromString: text])));
}

- (id)valueFromControl:(id)control
{
  if (control == _slider)
    return [self numberFromSlider];
  if (control == _field && _kind == VEInspectorRowNumber)
    return [self numberFromText: [_field stringValue]];
  if (control == _field)
    return [[[_field stringValue] copy] autorelease];
  if (control == _popup)
    {
      id choice = [[_popup selectedItem] representedObject];
      return [choice isEqual: kMixedChoice] ? nil : choice;
    }
  if (control == _button)
    return @([_button state] != NSOffState);
  if (control == _textView)
    return [[[_textView string] copy] autorelease];
  return nil;
}

#pragma mark - Layout

- (CGFloat)labelWidth
{
  if (_labelField == nil || _kind == VEInspectorRowNote)
    return 0.0;
  return ceil([[_labelField cell] cellSize].width);
}

- (CGFloat)layoutBelow:(CGFloat)y
                  left:(CGFloat)left
                 width:(CGFloat)width
            labelWidth:(CGFloat)labelWidth
{
  CGFloat height = kRowHeight;
  CGFloat x = left + labelWidth + kControlGap;
  CGFloat right = left + width;
  if (_kind == VEInspectorRowNote)
    height = HeightOfText(_label, RowFont(), width) + 4.0;
  if (_kind == VEInspectorRowLongText)
    height = kLongTextHeight;
  y -= height;

  /* A label stands on the line of the text in the field beside it. */
  NSRect labelFrame = NSMakeRect(left, y - 3.0, labelWidth, height);
  switch (_kind)
    {
      case VEInspectorRowNumber:
        [_labelField setFrame: labelFrame];
        [_field setFrame: NSMakeRect(right - kFieldWidth, y, kFieldWidth,
                                     height)];
        [_slider setFrame:
          NSMakeRect(x, y, right - kFieldWidth - kControlGap - x, height)];
        break;
      case VEInspectorRowText:
        [_labelField setFrame: labelFrame];
        /* What can only be read has no frame and stands like a label. */
        [_field setFrame: NSMakeRect(x, _enabled ? y : y - 3.0, right - x,
                                     height)];
        break;
      case VEInspectorRowPopup:
        [_labelField setFrame: labelFrame];
        [_popup setFrame: NSMakeRect(x, y, right - x, height)];
        break;
      case VEInspectorRowCheckbox:
      case VEInspectorRowButton:
        [_button setFrame: NSMakeRect(left, y, width, height)];
        break;
      case VEInspectorRowHeading:
        {
          CGFloat buttons = right - kRemoveButtonWidth - 2.0 * kArrowWidth;
          CGFloat end = buttons - kControlGap;
          BOOL fits = [[_button cell] cellSize].width <= end - left;
          [_button setFrame:
            NSMakeRect(left, y, (fits ? end : right) - left, height)];
          /* A long name keeps its line to itself. */
          if (!fits)
            y -= kRowGap + height;
          [_upButton setFrame: NSMakeRect(buttons, y, kArrowWidth, height)];
          [_downButton setFrame: NSMakeRect(buttons + kArrowWidth, y,
                                            kArrowWidth, height)];
          [_removeButton setFrame: NSMakeRect(right - kRemoveButtonWidth, y,
                                              kRemoveButtonWidth, height)];
        }
        break;
      case VEInspectorRowNote:
        [_labelField setFrame: NSMakeRect(left, y, width, height)];
        break;
      case VEInspectorRowLongText:
        [_textScroller setFrame: NSMakeRect(left, y, width, height)];
        break;
    }
  return y - kRowGap;
}

@end

@implementation VEInspectorSection

@synthesize identifier = _identifier, title = _title, rows = _rows;
@synthesize startsOpen = _startsOpen, parentIdentifier = _parentIdentifier;

- (instancetype)initWithIdentifier:(NSString *)identifier
                             title:(NSString *)title
{
  self = [super init];
  if (self != nil)
    {
      _identifier = [identifier copy];
      _title = [title copy];
      _rows = [NSMutableArray new];
      _startsOpen = YES;
    }
  return self;
}

+ (instancetype)sectionWithIdentifier:(NSString *)identifier
                                title:(NSString *)title
{
  return [[[self alloc] initWithIdentifier: identifier
                                     title: title] autorelease];
}

- (void)dealloc
{
  [_identifier release];
  [_title release];
  [_rows release];
  [_parentIdentifier release];
  [super dealloc];
}

@end

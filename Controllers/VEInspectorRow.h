/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VECommand;

typedef NS_ENUM(NSInteger, VEInspectorRowKind)
{
  /* A slider and a field with the same number. */
  VEInspectorRowNumber,
  VEInspectorRowPopup,
  VEInspectorRowCheckbox,
  /* One line of text to type. */
  VEInspectorRowText,
  /* Several lines of text to type, over the full width. */
  VEInspectorRowLongText,
  VEInspectorRowButton,
  /* A checkbox with a name in bold that switches on and off what it stands
   * for, and buttons to move it among its like and to remove it. */
  VEInspectorRowHeading,
  /* A sentence to read, wrapped to the width. With a value it shows that
   * in the place of its label. */
  VEInspectorRowNote
};

/* One line of the inspector: what it is called, what it shows and what
 * changing it does. The same description serves one clip or several; the
 * inspector asks it about every target (a clip or the project) and builds,
 * fills and lays out its controls from it. */
@interface VEInspectorRow : NSObject

/* Never shown; the same for the same row of another clip, so that rows
 * can be found and the shared rows of several clips picked out. */
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly) VEInspectorRowKind kind;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *toolTip;
@property (nonatomic, copy) NSString *undoName;
@property (nonatomic, assign) BOOL enabled;
/* NO for what cannot be the same for several clips, such as the start. */
@property (nonatomic, assign) BOOL sharable;

/* The value shown for a target: an NSNumber in the unit shown, an
 * NSString, or for a popup the value of one of its choices. */
@property (nonatomic, copy) id (^value)(id target);

/* How a target takes a new value. Either a change of a clip, which the
 * inspector wraps in a command, or the command itself; nil from the latter
 * refuses the value. */
@property (nonatomic, copy) void (^change)(id target, id value);
@property (nonatomic, copy) VECommand *(^command)(id target, id value);

/* The same for all clips at once, for an edit that has to see them together;
 * the key makes one step of what a slider sends. */
@property (nonatomic, copy) VECommand *(^clipsCommand)(NSArray *clips,
                                                       id value,
                                                       NSString *key);

/* Takes care of a value that is no edit, such as a choice that only leads
 * elsewhere, and returns YES then. */
@property (nonatomic, copy) BOOL (^intercept)(id value);

/* What a button does. Edits it makes go through the command stack, too. */
@property (nonatomic, copy) void (^perform)(id sender);
/* Draws an arrow on a button that opens a menu. */
@property (nonatomic, assign) BOOL opensMenu;
/* What the arrows of a heading do, while perform is its Remove; nil at the
 * end of the list. */
@property (nonatomic, copy) void (^moveUp)(id sender);
@property (nonatomic, copy) void (^moveDown)(id sender);

/* Why a target cannot be changed at this moment, or nil. It dims the row and
 * stands in the place of its tooltip. */
@property (nonatomic, copy) NSString *(^reasonAgainst)(id target);

/* What Reset goes back to; nil when there is nothing to go back to. */
@property (nonatomic, retain) id defaultValue;
/* Reset when it takes more than changing to the default value. */
@property (nonatomic, copy) void (^reset)(id target);

/* Numbers: the ends of the slider, how the number is written with its unit,
 * and the ends of what can be typed, which are those of the slider unless
 * set. */
@property (nonatomic, assign) double minimum;
@property (nonatomic, assign) double maximum;
@property (nonatomic, assign) double lowest;
@property (nonatomic, assign) double highest;
@property (nonatomic, copy) NSString *format;
/* The slider doubles over equal distances rather than adding. */
@property (nonatomic, assign) BOOL logarithmic;

/* Popups: pairs of title and value. */
@property (nonatomic, copy) NSArray<NSArray *> *choices;

+ (instancetype)rowWithIdentifier:(NSString *)identifier
                             kind:(VEInspectorRowKind)kind
                            label:(NSString *)label;

+ (instancetype)numberWithIdentifier:(NSString *)identifier
                               label:(NSString *)label
                             minimum:(double)minimum
                             maximum:(double)maximum
                              format:(NSString *)format;

/* A sentence is told apart by what it says. */
+ (instancetype)noteWithText:(NSString *)text;

/* The choices a menu offers: represented object, or else tag. */
+ (NSArray<NSArray *> *)choicesFromMenu:(NSMenu *)menu;

/* Two rows with equal structure can use the same controls. */
- (NSString *)structure;

#pragma mark - Controls, nil until built

@property (nonatomic, readonly) NSTextField *labelField;
@property (nonatomic, readonly) NSSlider *slider;
@property (nonatomic, readonly) NSTextField *field;
@property (nonatomic, readonly) NSPopUpButton *popup;
@property (nonatomic, readonly) NSButton *button;
@property (nonatomic, readonly) NSButton *upButton;
@property (nonatomic, readonly) NSButton *downButton;
@property (nonatomic, readonly) NSButton *removeButton;
@property (nonatomic, readonly) NSTextView *textView;

/* The controls send these to the target, which the row does not keep. */
- (void)buildControlsInView:(NSView *)view
                     target:(id)target
                valueAction:(SEL)valueAction
               buttonAction:(SEL)buttonAction;
- (void)forgetControls;
- (BOOL)ownsControl:(id)control;
- (void)performActionOfButton:(id)button;

/* Shows a value; nil means that the targets differ. The control the user
 * is moving stays as it is. */
- (void)showValue:(id)value exceptIn:(id)control;

/* Dims the controls and says why, or with nil brings them back. */
- (void)showReasonAgainst:(NSString *)reason;

/* What a control now says, or nil when it makes no sense or nothing was
 * typed. */
- (id)valueFromControl:(id)control;
/* Whether somebody typed something that has not been taken over yet. */
- (BOOL)fieldWasEdited;

- (CGFloat)labelWidth;
/* Places the controls below y, returns where the next row starts. */
- (CGFloat)layoutBelow:(CGFloat)y
                  left:(CGFloat)left
                 width:(CGFloat)width
            labelWidth:(CGFloat)labelWidth;

@end

/* Rows that belong together under one title with a disclosure triangle. */
@interface VEInspectorSection : NSObject

@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, retain) NSMutableArray<VEInspectorRow *> *rows;
/* Whether it is open for somebody who never touched its triangle. */
@property (nonatomic, assign) BOOL startsOpen;
/* The section whose rarely used rows these are, or nil. */
@property (nonatomic, copy) NSString *parentIdentifier;

+ (instancetype)sectionWithIdentifier:(NSString *)identifier
                                title:(NSString *)title;

@end

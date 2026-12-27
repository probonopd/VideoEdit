/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VideoDocument;
@class VEClip;
@class VEEffect;
@class VEInspectorRow;
@class VEInspectorSection;

/* The pane beside the viewer: everything that can be set for the selected
 * clip or clips, in sections that open and close, or the project's own
 * settings when nothing is selected.
 *
 * What is offered is described by rows (VEInspectorRow) in the categories of
 * VEInspectorClipRows.m, VEInspectorEffectRows.m and VEInspectorProjectRows.m;
 * this class shows them, and turns what the user does into commands. */
@interface InspectorController : NSObject <NSTextViewDelegate>
{
  NSScrollView *_panel;
  NSView *_contentView;
  VideoDocument *_document;
  NSArray<VEClip *> *_clips;
  NSArray<VEInspectorSection *> *_sections;
  NSMutableDictionary<NSString *, NSArray<NSView *> *> *_headers;
  NSString *_structure;
}

@property (nonatomic, assign) VideoDocument *document;

- (NSView *)panel;
- (void)showForClip:(VEClip *)clip;
- (void)showForClips:(NSArray<VEClip *> *)clips;
- (void)clearSelection;

/* With keyframes a row shows the value at the playhead; the main window has
 * this called when the playhead has moved. */
- (void)playheadDidMove:(NSNotification *)notification;

/* What is shown now, also the rows of closed sections; those have no
 * controls. */
- (NSArray<VEClip *> *)shownClips;
- (NSArray<VEInspectorSection *> *)sections;
- (VEInspectorRow *)rowNamed:(NSString *)identifier;
- (VEInspectorRow *)rowOfControl:(id)control;

/* Sections stay as they were left, for every clip and project. */
- (BOOL)isSectionOpen:(NSString *)identifier;
- (void)setSection:(NSString *)identifier open:(BOOL)open;
/* Opens a section and scrolls to it, for a command that added to it. */
- (void)revealSection:(NSString *)identifier;

/* The actions of the controls. */
- (void)valueChanged:(id)sender;
- (void)buttonPressed:(id)sender;
- (void)toggleSection:(id)sender;
- (void)resetSection:(id)sender;

@end

@interface InspectorController (Effects)
- (void)addEffectWithID:(NSString *)effectID;
- (void)setFile:(NSString *)path forEffectAtIndex:(NSUInteger)index;
@end

@interface InspectorController (Voice)
/* The sound of a clip with Enhance Voice is further than it was. */
- (void)voiceDidChange;
@end

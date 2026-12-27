/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEMediaAsset;
@class VEMediaBrowserView;
@class VETranscript;
@class VETranscriptItem;
@class VETranscriptView;
@class VideoDocument;

/* The transcript of a project: a pane that takes turns with the media
 * library, so that the picture and the timeline stay in sight while the film
 * is edited by its words. */
@interface VETranscriptController : NSObject

/* The height of a text that wraps, measured by the text system. */
+ (CGFloat)heightOfText:(NSString *)text font:(NSFont *)font
                  width:(CGFloat)width;

/* Does not keep the document, which has to send -stop before it goes. */
- (instancetype)initWithDocument:(VideoDocument *)document;
- (void)stop;

/* The library, a pane around this browser, with the switch between it and
 * the transcript above. */
- (NSView *)paneWithLibrary:(NSView *)library
                    browser:(VEMediaBrowserView *)browser;

- (BOOL)isShown;
/* Shows the transcript, or the library again. */
- (void)setShown:(BOOL)shown;
/* Also puts the keyboard into it. */
- (void)showTranscript;

- (VETranscriptView *)transcriptView;
- (VideoDocument *)document;
/* The transcript as it is now, whether it is shown or not. */
- (VETranscript *)transcript;

/* What was typed into the search field: marks all places and goes to the one
 * at or after the playhead; -1 and 1 go to the one before and after. */
- (void)searchFor:(NSString *)text;
- (void)goToMatch:(NSInteger)step;

/* Has the words of the selected clips recognized, or those of the selected
 * media, or without a selection of everything that is heard in the film. */
- (void)recognizeSpeech;
/* The media that this would be; empty when all is known. */
- (NSArray<VEMediaAsset *> *)assetsToRecognizeNow;
/* What is known already, of the selected clips or of the whole film. */
- (NSArray<VEMediaAsset *> *)assetsToRecognizeAgain;

@end

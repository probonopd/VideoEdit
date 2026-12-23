/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class VEProject;
@class VEUploadMetadata;
@protocol VEMediaEngine;

/* The dialog in which a film gets what YouTube shows beside it. Nothing
 * reaches YouTube before Upload is clicked here; Public asks once more. */
@interface VEUploadPanel : NSObject <NSWindowDelegate>

+ (instancetype)sharedPanel;

/* file: a film that is already exported, or nil for the film itself. */
- (void)showForProject:(VEProject *)project
                engine:(id<VEMediaEngine>)engine
                  name:(NSString *)name
              playhead:(double)playhead
                  file:(NSString *)file;

@property (nonatomic, readonly) NSWindow *window;
@property (nonatomic, readonly) NSTextField *titleField;
@property (nonatomic, readonly) NSTextView *descriptionView;
@property (nonatomic, readonly) NSTextField *tagsField;
@property (nonatomic, readonly) NSPopUpButton *categoryPopup;
@property (nonatomic, readonly) NSPopUpButton *visibilityPopup;
@property (nonatomic, readonly) NSButton *kidsYes;
@property (nonatomic, readonly) NSButton *kidsNo;
@property (nonatomic, readonly) NSButton *thumbnailCheckbox;
@property (nonatomic, readonly) NSButton *captionsCheckbox;
@property (nonatomic, readonly) NSPopUpButton *languagePopup;
@property (nonatomic, readonly) NSButton *chaptersButton;
@property (nonatomic, readonly) NSButton *accountButton;
@property (nonatomic, readonly) NSTextField *accountLabel;
@property (nonatomic, readonly) NSButton *uploadButton;

/* What the fields say now. */
- (VEUploadMetadata *)metadata;
/* The chapter lines of the film, or nil with the reason. */
- (NSString *)chapterLines:(NSString **)reason;

- (void)insertChapters:(id)sender;
- (void)signInOrOut:(id)sender;
- (void)upload:(id)sender;
- (void)cancel:(id)sender;

/* What stands between the fields and an upload, without the questions
 * that only the user can answer; nil when nothing does. */
- (NSError *)reasonAgainstUpload;

@end

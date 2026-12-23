/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "InspectorController.h"
#import "VEInspectorRow.h"
#import "VEClip.h"
#import "VEProject.h"
#import "VideoDocument.h"
#import "VECommandStack.h"

/* What the parts of the inspector use of each other. */

@interface InspectorController (Editing)

/* A command that changes one clip; the row's identifier as key makes the
 * values of one drag a single step. */
- (VECommand *)commandForClip:(VEClip *)clip
                        named:(NSString *)name
                          key:(NSString *)key
                     mutation:(void (^)(VEClip *clip))mutation;

/* Runs one command per target as a single undo step. */
- (void)runCommands:(NSArray<VECommand *> *)commands named:(NSString *)name;

/* The same change to every clip shown, as a single undo step. */
- (void)changeClipsNamed:(NSString *)name
                mutation:(void (^)(VEClip *clip))mutation;

- (BOOL)isOpen:(VEInspectorSection *)section;

/* Shows what the document holds now, with new controls where needed. */
- (void)refresh;

@end

@interface InspectorController (ClipRows)
- (NSArray<VEInspectorSection *> *)sectionsForClip:(VEClip *)clip;
- (VEInspectorRow *)checkboxOfProperty:(NSString *)key
                                 label:(NSString *)label
                               neutral:(BOOL)neutral
                               toolTip:(NSString *)toolTip;
@end

@interface InspectorController (VoiceRows)
/* Goes into the Audio section; the stages are a section below it. */
- (void)addVoiceRowsForClip:(VEClip *)clip to:(VEInspectorSection *)section;
- (VEInspectorSection *)voiceStagesSectionBelow:(VEInspectorSection *)section;
@end

@interface InspectorController (EffectRows)
- (VEInspectorSection *)effectsSectionForClip:(VEClip *)clip
                                  withPicture:(BOOL)picture
                                        sound:(BOOL)sound;
@end

@interface InspectorController (ProjectRows)
- (NSArray<VEInspectorSection *> *)sectionsForProject;
@end

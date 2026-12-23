/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentController.h"

@class VECommand;

/* What the parts of the controller use of each other. */
@interface VEAgentController (Private)

- (VideoDocument *)documentWithID:(NSString *)identifier
                            error:(NSError **)error;
/* The films that are open, the one in front first. */
- (NSArray<VideoDocument *> *)films;
/* @YES for a project from the Movies folder, from the folder of a film that
 * is open or from one that the user has allowed, @NO when they said no, nil
 * when they have to be asked. */
- (NSNumber *)mayOpenFile:(NSString *)path client:(NSString *)client;
/* Opens it without a question; the answer about the film. */
- (id)readFilmAtPath:(NSString *)path error:(NSError **)error;
/* Who asks at the moment, see VEAgentServer. */
- (NSString *)currentClient;
/* The answer with the id and the revision of the film. */
- (NSDictionary *)answer:(NSDictionary *)answer
                 forFilm:(VideoDocument *)film;
/* NO with an error when the film is not as the assistant has read it. */
- (BOOL)film:(VideoDocument *)film
  hasRevision:(NSNumber *)revision
        error:(NSError **)error;
/* NO with an error while the user is dragging something. */
- (BOOL)filmCanChange:(VideoDocument *)film error:(NSError **)error;
/* Carries out a command as a step of its own that the assistant can take
 * back, and shows it to the user. The only way for a change of an assistant
 * to get on the stack. NO when the command could not be carried out; then
 * nothing has changed. */
- (BOOL)executeCommand:(VECommand *)command inFilm:(VideoDocument *)film;
- (void)showChange:(NSString *)label ofFilm:(VideoDocument *)film;
- (NSNumber *)timeFromValue:(id)value film:(VideoDocument *)film;
/* Why no new file with this extension can be made at the path, or nil. */
- (NSString *)problemWithNewPath:(NSString *)path
                       extension:(NSString *)extension;

@end

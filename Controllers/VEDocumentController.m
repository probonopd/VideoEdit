/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEDocumentController.h"
#import "VERecentProjectsController.h"
#import "VideoDocument.h"
#import "MainWindowController.h"

@implementation VEDocumentController

/* Every project the user opens or saves is offered again under
 * File > Open Recent. */
- (void)noteNewRecentDocumentURL:(NSURL *)url
{
  [super noteNewRecentDocumentURL: url];
  [[VERecentProjectsController sharedController] addRecentProjectURL: url];
}

/* The empty project VideoEdit starts with, while it is the only one and
 * nothing was done in it; opening a file replaces it, as in other editors,
 * instead of leaving an empty window behind the opened project. */
- (VideoDocument *)untouchedUntitledDocument
{
  NSArray *documents = [self documents];
  if ([documents count] != 1)
    return nil;
  NSDocument *document = documents[0];
  if (![document isKindOfClass: [VideoDocument class]]
      || [document fileURL] != nil || [document isDocumentEdited])
    return nil;
  return (VideoDocument *)document;
}

- (id)openDocumentWithContentsOfURL:(NSURL *)url
                            display:(BOOL)display
                              error:(NSError **)error
{
  VideoDocument *untitled = display ? [self untouchedUntitledDocument] : nil;
  if (untitled == nil || [self documentForURL: url] != nil)
    return [super openDocumentWithContentsOfURL: url
                                        display: display
                                          error: error];

  VideoDocument *document = [super openDocumentWithContentsOfURL: url
                                                          display: NO
                                                            error: error];
  if (document == nil)
    return nil;
  [document makeWindowControllers];
  [[document.mainWindowController window]
    setFrame: [[untitled.mainWindowController window] frame]
     display: NO];
  [document showWindows];
  [untitled close];
  return document;
}

@end

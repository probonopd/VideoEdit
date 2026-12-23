/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEAgentReaderPrivate.h"

/* What is said in the film, for an assistant. It reads what was recognized
 * and cannot have anything recognized or changed. */
@interface VEAgentReader (Transcript)
+ (NSArray<NSDictionary *> *)transcriptMethods;
+ (id)getTranscript:(NSDictionary *)params document:(VideoDocument *)document
              error:(NSError **)error;
@end

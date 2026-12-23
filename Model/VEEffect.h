/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* One effect instance attached to a clip. effectID refers to a curated
 * catalog entry (see VEEffectCatalog); params hold numbers keyed by the
 * parameter names defined there. The model deliberately does not know
 * about MLT filters - the engine maps IDs to filters. */
@interface VEEffect : NSObject <NSCopying>

@property (nonatomic, copy) NSString *effectID;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *params;

/* Some effects work from a file rather than from numbers - a lookup
 * table, for instance. Empty for all the others. */
@property (nonatomic, copy) NSString *filePath;

/* YES unless somebody switched the effect off to compare; its numbers stay. */
@property (nonatomic, assign) BOOL enabled;

+ (instancetype)effectWithID:(NSString *)effectID
                      params:(NSDictionary<NSString *, NSNumber *> *)params;
+ (instancetype)effectWithSerializedRepresentation:(NSDictionary *)dict;

- (double)valueForParameterNamed:(NSString *)name;
- (void)setNumber:(double)value forParameterNamed:(NSString *)name;

- (NSDictionary *)serializedRepresentation;

@end

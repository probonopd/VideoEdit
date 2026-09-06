/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@interface VEProjectMetadata : NSObject <NSCopying>

@property (nonatomic, copy) NSString *author;
@property (nonatomic, copy) NSString *projectDescription;
@property (nonatomic, strong) NSDate *creationDate;
@property (nonatomic, strong) NSDate *modificationDate;
@property (nonatomic, copy) NSArray<NSString *> *tags;
@property (nonatomic, copy) NSString *notes;

+ (instancetype)metadata;
+ (instancetype)metadataWithSerializedRepresentation:(NSDictionary *)dict;
- (NSDictionary *)serializedRepresentation;

@end

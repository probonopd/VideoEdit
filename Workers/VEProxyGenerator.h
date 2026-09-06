/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"

@interface VEProxyGenerator : NSObject

@property (nonatomic, readonly) NSString *proxyPath;

- (instancetype)initWithAsset:(VEMediaAsset *)asset
                   proxyPath:(NSString *)proxyPath
         proxyCacheDirectory:(NSString *)cacheDir;

- (void)generateWithCompletion:(void (^)(BOOL success, NSError *error))completion;
- (void)cancel;

@end

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "VEMediaAsset.h"

typedef NS_ENUM(NSInteger, VEProxyMode)
{
  VEProxyModeAutomatic = 0,
  VEProxyModeNever = 1,
  VEProxyModeAsk = 2
};

typedef NS_ENUM(NSInteger, VEProxyState)
{
  VEProxyStateNone = 0,       // no film, or its file is gone
  VEProxyStateUnknown,        // not measured yet
  VEProxyStateNotNeeded,      // plays well here, or cannot have a proxy
  VEProxyStateWanted,         // plays badly and has no proxy
  VEProxyStateMaking,
  VEProxyStateReady,
  VEProxyStateFailed
};

/* Posted on the main thread when something about a proxy changed: a film
 * was measured, a proxy went on, is ready, failed or was removed. With
 * VEProxyManagerFilmsChangedKey = @YES when the films themselves have to
 * be shown anew, because a proxy came or went. */
extern NSString * const VEProxyManagerDidChangeNotification;
extern NSString * const VEProxyManagerFilmsChangedKey;

@class VEDecodeSpeed, VEFolderSize;

/* The proxies of this computer: which films need one, making them one
 * after the other at low priority, and the folder they are kept in.
 *
 * A proxy belongs to a file as it is (its path, size and time of change),
 * not to a project: every project that has the film uses it, and a file
 * that has changed has none until a new one is made.
 *
 * All of it on the main thread, except -proxyPathForAsset:. */
@interface VEProxyManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, readonly) NSString *proxyCacheDirectory;
@property (nonatomic, readonly) VEFolderSize *folderSize;

/* The finished proxy of the file as it is now, or nil. From any thread. */
- (NSString *)proxyPathForAsset:(VEMediaAsset *)asset;
- (BOOL)hasProxyForAsset:(VEMediaAsset *)asset;

- (VEProxyState)stateOfAsset:(VEMediaAsset *)asset;
/* What was measured, or nil. */
- (VEDecodeSpeed *)speedOfAsset:(VEMediaAsset *)asset;
/* Takes the place of measuring; tests say with it how a film plays. */
- (void)setSpeed:(VEDecodeSpeed *)speed forAsset:(VEMediaAsset *)asset;
/* Where the proxy of the file as it is now belongs, there or not; nil
 * when the file is gone. */
- (NSString *)placeOfProxyForAsset:(VEMediaAsset *)asset;

/* What an owner (a project that is open) has: its films are measured,
 * and those that play badly get a proxy when making is YES. nil assets
 * when the owner goes. The owner is not kept. */
- (void)setAssets:(NSArray<VEMediaAsset *> *)assets
           making:(BOOL)making
         forOwner:(id)owner;

/* The work that is left for an owner: films still to be measured, and
 * the films whose proxy is to be made or being made. */
- (NSUInteger)countToMeasureForOwner:(id)owner;
- (NSArray<VEMediaAsset *> *)assetsToMakeForOwner:(id)owner;
/* The film in work for anyone, and how far its proxy is, 0 to 1. */
@property (nonatomic, readonly) VEMediaAsset *assetInWork;
@property (nonatomic, readonly) double fractionInWork;

/* What the proxies of films will cost, from what was measured. */
- (double)secondsToMakeAssets:(NSArray<VEMediaAsset *> *)assets;
- (long long)bytesOfProxiesForAssets:(NSArray<VEMediaAsset *> *)assets;

/* Nothing is measured or made while this answers YES: something is
 * played, recorded or exported, and that must not stutter. Work that is
 * under way is held and goes on afterwards. The manager asks twice a
 * second while it has work; -look asks at once, for the moment playback
 * starts. */
@property (nonatomic, copy) BOOL (^busyTest)(void);
- (void)look;
@property (nonatomic, readonly) BOOL isHeld;

/* Proxies no project used for this many days are removed (30), and the
 * ones longest unused when all take more than the limit (20 GB). */
@property (nonatomic, assign) long long limitBytes;
@property (nonatomic, assign) int daysKept;
- (void)prune;
/* The proxies of the films of open projects are not made again before
 * -makeAgain or before a project with them is opened: whoever removes
 * them wants the room. */
- (void)removeAllProxies;
/* Forgets what failed and what was removed. */
- (void)makeAgain;

/* Ends all work and forgets the owners; for tests. */
- (void)reset;

@end

// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import <UIKit/UIKit.h>
#import "NECallLayoutGeometry.h"

NS_ASSUME_NONNULL_BEGIN

/// Internal, per-view geometry sampling. It never owns call or media state.
@interface NECallLayoutContext : NSObject
+ (NECallLayoutEnvironment)environmentForView:(UIView *)view;
+ (BOOL)isDuoUnfoldedForView:(nullable UIView *)view;
+ (nullable UIWindow *)hostWindowForView:(nullable UIView *)view;
+ (nullable UIWindowScene *)preferredWindowSceneForWindow:(nullable UIWindow *)window
                                          allowBackground:(BOOL)allowBackground;
+ (CGRect)sceneBoundsForWindow:(UIWindow *)window;
+ (CGRect)interactiveFrame:(CGRect)frame forView:(UIView *)view;
+ (CGRect)interactiveFrame:(CGRect)frame forView:(UIView *)view availableFrame:(CGRect)availableFrame;
+ (BOOL)isSceneSizedWindow:(UIWindow *)window;
+ (CGRect)videoDivisionForView:(UIView *)view;
+ (CGRect)groupVideoContentFrameForView:(UIView *)view;
@end

/// Observes the owning app view, including when an overlay window itself is small.
@interface NECallGeometryObserver : UIView
@property(nonatomic, copy, nullable) void (^geometryDidChange)(void);
- (instancetype)initWithHostView:(UIView *)hostView;
@end

/// Saves and restores only constraints owned by the layout view or its immediate parent.
@interface NECallViewPlacement : NSObject
- (instancetype)initWithView:(UIView *)view;
- (void)applyFrame:(CGRect)frame;
- (void)restore;
@end

NS_ASSUME_NONNULL_END

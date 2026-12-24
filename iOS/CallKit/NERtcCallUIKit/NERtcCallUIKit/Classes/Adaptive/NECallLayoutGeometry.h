// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
  CGRect bounds;
  CGFloat safeAreaTop;
  CGFloat safeAreaLeft;
  CGFloat safeAreaBottom;
  CGFloat safeAreaRight;
  BOOL usesSideControls;
  CGFloat systemControlCenterX; // Zero when there is no vertical status-bar frame.
} NECallLayoutEnvironment;

FOUNDATION_EXPORT CGRect NECallSafeContentFrame(NECallLayoutEnvironment environment);
/// App overlays can occupy the system's side column; active reserved regions still apply.
FOUNDATION_EXPORT CGRect NECallOverlayFrame(NECallLayoutEnvironment environment);
FOUNDATION_EXPORT NSArray<NSValue *> *NECallGroupVideoFrames(CGRect contentRect, NSUInteger itemCount,
                                                           NSInteger largeViewIndex, BOOL usesWideLayout,
                                                           CGFloat displayScale);
FOUNDATION_EXPORT CGFloat NECallControlColumnCenterX(NECallLayoutEnvironment environment);
FOUNDATION_EXPORT BOOL NECallUsesPortraitBottomControls(NECallLayoutEnvironment environment);
FOUNDATION_EXPORT CGRect NECallOperationFrame(NECallLayoutEnvironment environment,
                                             NSUInteger buttonCount, CGFloat legacyScale);
FOUNDATION_EXPORT CGRect NECallSmallVideoFrame(NECallLayoutEnvironment environment);
FOUNDATION_EXPORT CGSize NECallFloatingVideoSize(NECallLayoutEnvironment environment, CGSize fallbackSize);
FOUNDATION_EXPORT CGFloat NECallFloatingVideoCornerRadius(NECallLayoutEnvironment environment);
FOUNDATION_EXPORT CGRect NECallSmallVideoAvailableFrame(NECallLayoutEnvironment environment, BOOL reservesSideControls);
FOUNDATION_EXPORT CGRect NECallClampFloatingFrame(CGRect frame, CGRect availableFrame);
FOUNDATION_EXPORT CGRect NECallRepositionFloatingFrame(CGRect frame, CGRect previousAvailableFrame,
                                                      CGRect availableFrame);
FOUNDATION_EXPORT CGRect NECallFloatingAvailableFrame(NECallLayoutEnvironment environment, CGFloat margin);
FOUNDATION_EXPORT CGRect NECallFrameAvoidingRegions(CGRect frame, CGRect availableFrame,
                                                   const CGRect *regions, NSUInteger count);

NS_ASSUME_NONNULL_END

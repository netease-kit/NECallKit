// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import "NECallLayoutContext.h"

NS_ASSUME_NONNULL_BEGIN

/// Repositions the existing render views. It never binds or swaps a media canvas.
@interface NECallVideoLayout : NSObject
@property(nonatomic, assign) BOOL hasManualPosition;
@property(nonatomic, assign) BOOL reservesSideControls;
- (instancetype)initWithPrimaryView:(UIView *)primaryView secondaryView:(UIView *)secondaryView;
- (void)updateInView:(UIView *)container;
@end

NS_ASSUME_NONNULL_END

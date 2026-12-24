// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import "NECallVideoLayout.h"

@interface NECallVideoLayout ()
@property(nonatomic, weak) UIView *primaryView;
@property(nonatomic, weak) UIView *secondaryView;
@property(nonatomic, strong) NECallViewPlacement *primaryPlacement;
@property(nonatomic, assign) CGRect previousAvailableFrame;
@property(nonatomic, assign) CGRect lastSecondaryFrame;
@property(nonatomic, assign) CGRect floatingFrame;
@property(nonatomic, assign) BOOL divided;
@property(nonatomic, assign) CGFloat primaryRadius;
@property(nonatomic, assign) CGFloat secondaryRadius;
@property(nonatomic, assign) BOOL primaryClipsToBounds;
@property(nonatomic, assign) BOOL sidePresentationApplied;
@property(nonatomic, assign) CGFloat originalFloatingRadius;
@property(nonatomic, weak) UIView *divisionContainer;
@property(nonatomic, strong) UIColor *originalDivisionBackgroundColor;
@end

@implementation NECallVideoLayout
- (instancetype)initWithPrimaryView:(UIView *)primaryView secondaryView:(UIView *)secondaryView {
  if ((self = [super init])) {
    _primaryView = primaryView;
    _secondaryView = secondaryView;
    _primaryPlacement = [[NECallViewPlacement alloc] initWithView:primaryView];
  }
  return self;
}

- (void)updateInView:(UIView *)container {
  if (!self.secondaryView.superview || !self.primaryView.superview) return;
  NECallLayoutEnvironment environment = [NECallLayoutContext environmentForView:container];
  CGRect safe = NECallSafeContentFrame(environment);
  if (CGRectIsEmpty(safe)) return;
  if (environment.usesSideControls) {
    if (!self.sidePresentationApplied) self.originalFloatingRadius = self.secondaryView.layer.cornerRadius;
    self.sidePresentationApplied = YES;
    self.secondaryView.layer.cornerRadius = 8;
  } else if (self.sidePresentationApplied && !self.divided) {
    self.secondaryView.layer.cornerRadius = self.originalFloatingRadius;
    self.sidePresentationApplied = NO;
  }
  CGRect division = environment.usesSideControls ? [NECallLayoutContext videoDivisionForView:container] : CGRectNull;
  if (!CGRectIsNull(division)) {
    if (!self.divided) {
      self.floatingFrame = self.secondaryView.frame;
      self.primaryRadius = self.primaryView.layer.cornerRadius;
      self.secondaryRadius = self.secondaryView.layer.cornerRadius;
      self.primaryClipsToBounds = self.primaryView.clipsToBounds;
      self.divisionContainer = container;
      self.originalDivisionBackgroundColor = container.backgroundColor;
      self.divided = YES;
    }
    CGRect bounds = container.bounds;
    // division标记分割位置，其宽度不是设计中的视频间距。
    CGFloat gap = 10;
    CGFloat middle = CGRectGetMidX(division);
    CGRect leading = CGRectMake(CGRectGetMinX(bounds), CGRectGetMinY(bounds), middle - gap / 2 - CGRectGetMinX(bounds), bounds.size.height);
    CGRect trailing = CGRectMake(middle + gap / 2, CGRectGetMinY(bounds), CGRectGetMaxX(bounds) - middle - gap / 2, bounds.size.height);
    [self.primaryPlacement applyFrame:trailing];
    self.secondaryView.frame = leading;
    self.primaryView.clipsToBounds = YES;
    self.primaryView.layer.cornerRadius = 20;
    self.secondaryView.layer.cornerRadius = 20;
    container.backgroundColor = UIColor.blackColor;
    self.lastSecondaryFrame = leading;
    return;
  }
  if (self.divided) {
    self.divisionContainer.backgroundColor = self.originalDivisionBackgroundColor;
    self.divisionContainer = nil;
    self.originalDivisionBackgroundColor = nil;
    [self.primaryPlacement restore];
    self.primaryView.layer.cornerRadius = self.primaryRadius;
    self.primaryView.clipsToBounds = self.primaryClipsToBounds;
    self.secondaryView.layer.cornerRadius = self.secondaryRadius;
    self.secondaryView.frame = self.floatingFrame;
    self.lastSecondaryFrame = self.floatingFrame;
    self.divided = NO;
    if (!environment.usesSideControls && self.sidePresentationApplied) {
      self.secondaryView.layer.cornerRadius = self.originalFloatingRadius;
      self.sidePresentationApplied = NO;
    }
  }
  CGRect available = NECallSmallVideoAvailableFrame(environment, self.reservesSideControls);
  if (CGRectIsEmpty(available)) return;
  if (!CGRectIsEmpty(self.lastSecondaryFrame) && !CGRectEqualToRect(self.lastSecondaryFrame, self.secondaryView.frame)) {
    self.hasManualPosition = YES;
  }
  CGRect frame = self.secondaryView.frame;
  if (!self.hasManualPosition) frame = NECallSmallVideoFrame(environment);
  else if (!CGRectEqualToRect(available, self.previousAvailableFrame)) {
    frame = NECallRepositionFloatingFrame(frame, self.previousAvailableFrame, available);
  }
  if (environment.usesSideControls) frame = NECallClampFloatingFrame(frame, available);
  self.secondaryView.frame = [NECallLayoutContext interactiveFrame:frame forView:container availableFrame:available];
  self.lastSecondaryFrame = self.secondaryView.frame;
  self.previousAvailableFrame = available;
}
@end

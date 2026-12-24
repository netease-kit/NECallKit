// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEAudioInCallController.h"
#import "NECallLayoutContext.h"

@interface NEAudioInCallController ()

@property(nonatomic, copy) NSArray<NSLayoutConstraint *> *originalAudioConstraints;
@property(nonatomic, copy) NSArray<NSLayoutConstraint *> *duoAudioConstraints;
@property(nonatomic, assign) BOOL duoAudioLayoutApplied;
@property(nonatomic, assign) BOOL originalAvatarHidden;
@property(nonatomic, assign) BOOL originalTitleHidden;
@property(nonatomic, assign) CGFloat originalAvatarCornerRadius;
@property(nonatomic, strong) CALayer *originalAvatarMask;

@end

@implementation NEAudioInCallController

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  BOOL usesSideControls = [NECallLayoutContext environmentForView:self.view].usesSideControls;
  if (usesSideControls) {
    [self applyDuoAudioLayoutIfNeeded];
    [self updateDuoAvatarMask];
  } else {
    [self restoreDuoAudioLayoutIfNeeded];
  }
  // 音频接通状态不显示等待文案；头像和昵称在 Duo 与普通 iPhone 均保留。
  self.centerSubtitleLabel.hidden = YES;
}

- (void)applyDuoAudioLayoutIfNeeded {
  if (self.duoAudioLayoutApplied || !self.view || !self.remoteBigAvatorView || !self.centerTitleLabel) return;
  NSMutableArray<NSLayoutConstraint *> *original = [NSMutableArray array];
  NSArray<UIView *> *views = @[self.remoteBigAvatorView, self.centerTitleLabel, self.centerSubtitleLabel];
  for (NSLayoutConstraint *constraint in self.view.constraints) {
    if (constraint.active &&
        ([views containsObject:constraint.firstItem] || [views containsObject:constraint.secondItem])) {
      [original addObject:constraint];
    }
  }
  for (UIView *item in views) {
    for (NSLayoutConstraint *constraint in item.constraints) {
      if (constraint.active && [constraint isMemberOfClass:NSLayoutConstraint.class] &&
          constraint.firstItem == item && constraint.secondItem == nil) {
        [original addObject:constraint];
      }
    }
  }
  self.originalAudioConstraints = original;
  [NSLayoutConstraint deactivateConstraints:original];

  self.originalAvatarHidden = self.remoteBigAvatorView.hidden;
  self.originalTitleHidden = self.centerTitleLabel.hidden;
  self.originalAvatarCornerRadius = self.remoteBigAvatorView.layer.cornerRadius;
  self.originalAvatarMask = self.remoteBigAvatorView.layer.mask;
  self.remoteBigAvatorView.hidden = NO;
  self.centerTitleLabel.hidden = NO;

  self.duoAudioConstraints = @[
    [self.remoteBigAvatorView.widthAnchor constraintEqualToConstant:112],
    [self.remoteBigAvatorView.heightAnchor constraintEqualToConstant:112],
    [self.remoteBigAvatorView.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
    [self.remoteBigAvatorView.topAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-95],
    [self.centerTitleLabel.topAnchor constraintEqualToAnchor:self.remoteBigAvatorView.bottomAnchor constant:8],
    [self.centerTitleLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
    [self.centerTitleLabel.heightAnchor constraintEqualToConstant:24]
  ];
  [NSLayoutConstraint activateConstraints:self.duoAudioConstraints];
  self.duoAudioLayoutApplied = YES;
  [self.view setNeedsLayout];
}

- (void)updateDuoAvatarMask {
  CGRect bounds = self.remoteBigAvatorView.bounds;
  if (CGRectIsEmpty(bounds)) return;
  CGFloat radius = MIN(bounds.size.width, bounds.size.height) / 2.0;
  self.remoteBigAvatorView.clipsToBounds = YES;
  self.remoteBigAvatorView.layer.masksToBounds = YES;
  self.remoteBigAvatorView.layer.cornerCurve = kCACornerCurveCircular;
  self.remoteBigAvatorView.layer.cornerRadius = radius;
  self.remoteBigAvatorView.layer.mask = nil;
}

- (void)restoreDuoAudioLayoutIfNeeded {
  if (!self.duoAudioLayoutApplied) return;
  [NSLayoutConstraint deactivateConstraints:self.duoAudioConstraints];
  [NSLayoutConstraint activateConstraints:self.originalAudioConstraints];
  self.remoteBigAvatorView.hidden = self.originalAvatarHidden;
  self.centerTitleLabel.hidden = self.originalTitleHidden;
  self.remoteBigAvatorView.layer.cornerRadius = self.originalAvatarCornerRadius;
  self.remoteBigAvatorView.layer.mask = self.originalAvatarMask;
  self.duoAudioConstraints = nil;
  self.originalAudioConstraints = nil;
  self.originalAvatarMask = nil;
  self.duoAudioLayoutApplied = NO;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  // Do any additional setup after loading the view.
}

- (void)setupUI {
  [super setupUI];
  [self setupCenterRemoteAvator];
  [self setupAudioInCallUI];
}

@end

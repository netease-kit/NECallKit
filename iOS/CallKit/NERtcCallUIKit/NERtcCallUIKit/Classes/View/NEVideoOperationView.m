// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEVideoOperationView.h"
#import "NECallAdaptiveControls.h"

@interface NECallGroupButtonPlacement : NSObject
@property(nonatomic, strong) UIButton *button;
@property(nonatomic, weak) UIView *parent;
@property(nonatomic) NSUInteger index;
@property(nonatomic) CGRect frame;
@property(nonatomic) BOOL translatesAutoresizingMask;
@property(nonatomic, copy) NSArray<NSLayoutConstraint *> *constraints;
- (instancetype)initWithButton:(UIButton *)button;
- (void)restore;
@end

@implementation NECallGroupButtonPlacement
- (instancetype)initWithButton:(UIButton *)button {
  if ((self = [super init])) {
    _button = button;
    _parent = button.superview;
    _index = [button.superview.subviews indexOfObjectIdenticalTo:button];
    _frame = button.frame;
    _translatesAutoresizingMask = button.translatesAutoresizingMaskIntoConstraints;
    NSMutableArray *constraints = [NSMutableArray array];
    for (UIView *ancestor = button; ancestor; ancestor = ancestor.superview) {
      for (NSLayoutConstraint *constraint in ancestor.constraints) {
        if (constraint.active && (constraint.firstItem == button || constraint.secondItem == button)) {
          [constraints addObject:constraint];
        }
      }
    }
    _constraints = constraints;
    [NSLayoutConstraint deactivateConstraints:constraints];
  }
  return self;
}
- (void)restore {
  [self.button removeFromSuperview];
  if (!self.parent) return;
  [self.parent insertSubview:self.button atIndex:MIN(self.index,self.parent.subviews.count)];
  self.button.translatesAutoresizingMaskIntoConstraints = self.translatesAutoresizingMask;
  self.button.frame = self.frame;
  [NSLayoutConstraint activateConstraints:self.constraints];
}
@end

@interface NEVideoOperationView ()

@property(nonatomic, strong) UIStackView *stack;

@property(nonatomic, strong) NSBundle *bundle;
@property(nonatomic, strong) NSArray<NSLayoutConstraint *> *stackInsets;
@property(nonatomic, strong) NSArray<NSLayoutConstraint *> *sideButtonSizes;
@property(nonatomic, strong) NECallViewPlacement *adaptivePlacement;
@property(nonatomic, strong) UIColor *originalBackgroundColor;
@property(nonatomic, assign) CGFloat originalCornerRadius;
@property(nonatomic, assign) BOOL sideControlsApplied;
@property(nonatomic, assign) BOOL sideHorizontalLayout;
@property(nonatomic, copy) NSArray<UIView *> *sideButtons;
@property(nonatomic, assign) CGSize sideLayoutSize;
@property(nonatomic, strong) UIScrollView *sideScrollView;
@property(nonatomic, strong) NSArray<NSLayoutConstraint *> *sideStackConstraints;
@property(nonatomic, strong) NSLayoutConstraint *sideStackWidthConstraint;
@property(nonatomic, strong) NSLayoutConstraint *sideStackHeightConstraint;
@property(nonatomic, strong) UIButton *moreButton;
@property(nonatomic, strong) NECallActionMenu *actionMenu;
@property(nonatomic, strong) NSMapTable<UIButton *, NSNumber *> *overflowVisibility;
@property(nonatomic, copy) NSArray<NECallActionMenuItem *> *supplementaryMenuItems;
@property(nonatomic, strong) UIImage *originalHangupImage;
@property(nonatomic, strong) UIColor *originalHangupColor;
@property(nonatomic, assign) CGFloat originalHangupRadius;
@property(nonatomic) BOOL groupControlsApplied;
@property(nonatomic, copy) NSArray<UIButton *> *groupButtons;
@property(nonatomic, copy) NSArray<NECallGroupButtonPlacement *> *groupButtonPlacements;
@property(nonatomic) BOOL groupWaitingPresentation;
@property(nonatomic, strong) NSMapTable<UIView *, NSNumber *> *groupWaitingVisibility;

@end

@implementation NEVideoOperationView
- (void)ne_setGroupWaitingPresentation:(BOOL)waiting {
  if (self.groupWaitingPresentation == waiting) return;
  [self restoreOverflowPresentation];
  if (waiting) {
    [self ne_restoreGroupControls];
    self.groupWaitingVisibility = [NSMapTable weakToStrongObjectsMapTable];
    for (UIView *button in self.stack.arrangedSubviews) {
      if (button == self.hangupBtn) continue;
      [self.groupWaitingVisibility setObject:@(button.hidden) forKey:button];
      button.hidden = YES;
    }
  } else {
    for (UIView *button in self.groupWaitingVisibility.keyEnumerator) {
      button.hidden = [[self.groupWaitingVisibility objectForKey:button] boolValue];
    }
    self.groupWaitingVisibility = nil;
  }
  self.groupWaitingPresentation = waiting;
  self.sideButtons = nil;
}
- (void)ne_setGroupControlsWithCameraButton:(UIButton *)camera inviteButton:(UIButton *)invite {
  NSMutableArray *buttons = [NSMutableArray array];
  if (camera) [buttons addObject:camera];
  if (invite && invite != camera) [buttons addObject:invite];
  if (self.groupControlsApplied && [self.groupButtons isEqualToArray:buttons]) return;
  [self ne_restoreGroupControls];
  [self restoreOverflowPresentation];
  NSMutableArray *placements = [NSMutableArray array];
  NSUInteger index = [self.stack.arrangedSubviews indexOfObject:self.cameraBtn];
  index = index == NSNotFound ? 1 : index+1;
  for (UIButton *button in buttons) {
    [placements addObject:[[NECallGroupButtonPlacement alloc] initWithButton:button]];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [self.stack insertArrangedSubview:button atIndex:MIN(index++,self.stack.arrangedSubviews.count)];
  }
  self.groupButtonPlacements = placements;
  self.groupButtons = buttons;
  self.groupControlsApplied = YES;
  self.sideButtons = nil;
}

- (void)ne_restoreGroupControls {
  if (!self.groupControlsApplied) return;
  [NSLayoutConstraint deactivateConstraints:self.sideButtonSizes ?: @[]];
  self.sideButtonSizes = nil;
  for (NECallGroupButtonPlacement *placement in self.groupButtonPlacements.reverseObjectEnumerator) {
    [self.stack removeArrangedSubview:placement.button];
    [placement restore];
  }
  self.groupButtonPlacements = nil;
  self.groupButtons = nil;
  self.groupControlsApplied = NO;
  self.sideButtons = nil;
}

- (CGFloat)groupControlSpacingInEnvironment:(NECallLayoutEnvironment)environment count:(NSUInteger)count {
  BOOL horizontal = NECallUsesPortraitBottomControls(environment);
  if (horizontal) {
    if (count < 2) return 24;
    CGFloat available = MAX(0, NECallOverlayFrame(environment).size.width - 40);
    return MAX(4, MIN(24, (available - count * 44 - 32) / (count - 1)));
  }
  if (count < 2) return 28;
  CGFloat available = NECallOverlayFrame(environment).size.height - 44;
  return MAX(4, MIN(28, (available - count * 44 - 32) / (count - 1)));
}

- (CGRect)groupOperationFrameInEnvironment:(NECallLayoutEnvironment)environment count:(NSUInteger)count {
  CGRect overlay = NECallOverlayFrame(environment);
  if (CGRectIsEmpty(overlay) || count == 0) return CGRectZero;
  if (self.groupWaitingPresentation) {
    return NECallClampFloatingFrame(CGRectMake(CGRectGetMidX(overlay) - 37.5,
        CGRectGetMaxY(overlay) - environment.safeAreaBottom - 156, 75, 76), overlay);
  }
  if (NECallUsesPortraitBottomControls(environment)) {
    // 对齐 Figma 5908:5105：上下左右内边距 16pt、按钮 44pt（高 76pt）、按钮间距 24pt、底距 20pt。
    CGFloat height = MIN(76, overlay.size.height);
    CGFloat spacing = [self groupControlSpacingInEnvironment:environment count:count];
    CGFloat width = MIN(MAX(0, overlay.size.width - 40), count * 44 + (count - 1) * spacing + 32);
    return NECallClampFloatingFrame(CGRectMake(CGRectGetMidX(overlay) - width / 2,
        CGRectGetMaxY(overlay) - 20 - height, width, height), overlay);
  }
  CGFloat width = MIN(64, overlay.size.width);
  CGFloat spacing = [self groupControlSpacingInEnvironment:environment count:count];
  CGFloat height = MIN(MAX(0, overlay.size.height - 44), count * 44 + (count - 1) * spacing + 32);
  CGFloat centerX = NECallControlColumnCenterX(environment);
  return NECallClampFloatingFrame(CGRectMake(centerX - width / 2,
      CGRectGetMaxY(overlay) - 24 - height, width, height), overlay);
}
- (instancetype)initWithFrame:(CGRect)frame {
  self = [super initWithFrame:frame];
  if (self) {
    self.bundle = [NSBundle bundleForClass:NEVideoOperationView.class];
    [self setupUI];
  }
  return self;
}
- (void)setupUI {
  self.backgroundColor = [UIColor colorWithRed:39 / 255.0
                                         green:48 / 255.0
                                          blue:48 / 255.0
                                         alpha:1.0];
  UIStackView *stackView = [[UIStackView alloc] initWithArrangedSubviews:@[
    self.microPhone, self.cameraBtn, self.speakerBtn, self.mediaBtn, self.hangupBtn
  ]];
  stackView.distribution =
      UIStackViewDistributionEqualCentering;  // UIStackViewDistributionFillEqually;

  [self addSubview:stackView];
  stackView.translatesAutoresizingMaskIntoConstraints = NO;
  self.stackInsets = @[
    [stackView.leftAnchor constraintEqualToAnchor:self.leftAnchor constant:20],
    [stackView.rightAnchor constraintEqualToAnchor:self.rightAnchor constant:-20],
    [stackView.topAnchor constraintEqualToAnchor:self.topAnchor constant:0],
    [stackView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:0],

  ];
  [NSLayoutConstraint activateConstraints:self.stackInsets];
  //  [stackView mas_makeConstraints:^(MASConstraintMaker *make) {
  //    make.edges.mas_equalTo(UIEdgeInsetsMake(0, 20, 0, 20));
  //  }];
  self.stack = stackView;
}

- (UIButton *)ne_moreButton {
  if (!self.moreButton) {
    self.moreButton = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightSemibold];
    [self.moreButton setImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:configuration] forState:UIControlStateNormal];
    self.moreButton.tintColor = UIColor.whiteColor;
    self.moreButton.accessibilityIdentifier = @"op_more";
    self.moreButton.accessibilityLabel = [self.bundle localizedStringForKey:@"call_more_actions" value:@"More" table:nil];
    self.actionMenu = [[NECallActionMenu alloc] initWithButton:self.moreButton bundle:self.bundle];
    self.actionMenu.floatingContainerView = self;
  }
  return self.moreButton;
}

- (void)ne_setSupplementaryMenuItems:(NSArray<NECallActionMenuItem *> *)items durationLabel:(UILabel *)durationLabel {
  self.supplementaryMenuItems = items;
  [self ne_moreButton];
  self.actionMenu.durationLabel = durationLabel;
}

- (void)restoreOverflowPresentation {
  for (UIButton *button in self.overflowVisibility.keyEnumerator) {
    button.hidden = [[self.overflowVisibility objectForKey:button] boolValue];
  }
  [self.overflowVisibility removeAllObjects];
  if (self.moreButton.superview == self.stack) {
    [self.stack removeArrangedSubview:self.moreButton];
    [self.moreButton removeFromSuperview];
  }
}

- (void)updateOverflowPresentation {
  if (!self.overflowVisibility) self.overflowVisibility = [NSMapTable weakToStrongObjectsMapTable];
  [self restoreOverflowPresentation];
  // Duo 的新功能栏把扬声器作为主操作直出；普通侧栏继续沿用旧的更多菜单。
  NSArray<UIButton *> *overflowButtons = self.groupControlsApplied
      ? @[self.mediaBtn, self.virtualBtn]
      : @[self.speakerBtn, self.mediaBtn, self.virtualBtn];
  NSArray<NSString *> *keys = self.groupControlsApplied
      ? @[self.mediaBtn.selected ? @"switch_to_video" : @"switch_to_audio", @"call_virtual_background"]
      : @[@"call_speaker", self.mediaBtn.selected ? @"switch_to_video" : @"switch_to_audio", @"call_virtual_background"];
  NSArray<NSString *> *fallbacks = self.groupControlsApplied
      ? @[@"Switch call type", @"Virtual background"]
      : @[@"Speaker", @"Switch call type", @"Virtual background"];
  NSUInteger functionButtonCount = 0;
  for (UIView *button in self.stack.arrangedSubviews) {
    if (button != self.moreButton && button != self.hangupBtn && !button.hidden) functionButtonCount++;
  }
  NSMutableArray<NECallActionMenuItem *> *extraItems = [NSMutableArray array];
  for (NECallActionMenuItem *item in self.supplementaryMenuItems) {
    if (![self.groupButtons containsObject:item.button]) [extraItems addObject:item];
  }
  // 除挂断外功能按钮不超过 5 项且无附加入口时全部直出（如视频 5 功能+挂断），超过 5 项再收进更多。
  if (functionButtonCount <= 5 && extraItems.count == 0) {
    self.actionMenu.items = @[];
    return;
  }
  NSMutableArray<NECallActionMenuItem *> *items = [NSMutableArray array];
  for (NSUInteger index = 0; index < overflowButtons.count; index++) {
    UIButton *button = overflowButtons[index];
    if (![self.stack.arrangedSubviews containsObject:button]) continue;
    NSNumber *originalHidden = [self.overflowVisibility objectForKey:button];
    if (!originalHidden) {
      originalHidden = @(button.hidden);
      [self.overflowVisibility setObject:originalHidden forKey:button];
    }
    if (!originalHidden.boolValue) {
      NSString *title = [self.bundle localizedStringForKey:keys[index] value:fallbacks[index] table:nil];
      [items addObject:[[NECallActionMenuItem alloc] initWithButton:button title:title]];
    }
    button.hidden = YES;
  }
  [items addObjectsFromArray:extraItems];
  if (items.count == 0) {
    self.actionMenu.items = @[];
    return;
  }
  UIButton *more = [self ne_moreButton];
  if (![self.stack.arrangedSubviews containsObject:more]) {
    NSUInteger hangup = [self.stack.arrangedSubviews indexOfObject:self.hangupBtn];
    [self.stack insertArrangedSubview:more atIndex:hangup == NSNotFound ? self.stack.arrangedSubviews.count : hangup];
  }
  self.actionMenu.items = items;
}

- (void)ne_updateLayoutWithEnvironment:(NECallLayoutEnvironment)environment legacyScale:(CGFloat)scale {
  if (!environment.usesSideControls) {
    self.actionMenu.floatingPresentation = NO;
    [self ne_setGroupWaitingPresentation:NO];
    [self ne_restoreGroupControls];
    if (!self.sideControlsApplied) return;
    [self restoreOverflowPresentation];
    [self.hangupBtn setImage:self.originalHangupImage forState:UIControlStateNormal];
    self.hangupBtn.backgroundColor = self.originalHangupColor;
    self.hangupBtn.layer.cornerRadius = self.originalHangupRadius;
    [self.adaptivePlacement restore];
    [NSLayoutConstraint deactivateConstraints:self.sideButtonSizes];
    [NSLayoutConstraint deactivateConstraints:self.sideStackConstraints];
    self.sideStackWidthConstraint.active = NO;
    self.sideStackHeightConstraint.active = NO;
    self.sideStackWidthConstraint = nil;
    self.sideStackHeightConstraint = nil;
    [self.stack removeFromSuperview];
    [self.sideScrollView removeFromSuperview];
    self.sideScrollView = nil;
    self.sideStackConstraints = nil;
    [self addSubview:self.stack];
    [NSLayoutConstraint activateConstraints:self.stackInsets];
    self.sideButtonSizes = nil;
    self.sideButtons = nil;
    self.sideLayoutSize = CGSizeZero;
    self.sideHorizontalLayout = NO;
    self.stack.axis = UILayoutConstraintAxisHorizontal;
    self.stack.alignment = UIStackViewAlignmentFill;
    self.stack.distribution = UIStackViewDistributionEqualCentering;
    self.stack.spacing = 0;
    self.stackInsets[0].constant = 20;
    self.stackInsets[1].constant = -20;
    self.stackInsets[2].constant = 0;
    self.stackInsets[3].constant = 0;
    self.backgroundColor = self.originalBackgroundColor;
    self.layer.cornerRadius = self.originalCornerRadius;
    self.sideControlsApplied = NO;
    return;
  }
  if (!self.groupWaitingPresentation) {
    [self ne_moreButton];
    self.actionMenu.floatingPresentation = self.groupControlsApplied;
    [self updateOverflowPresentation];
  }
  NSArray<UIView *> *buttons = [self.stack.arrangedSubviews filteredArrayUsingPredicate:
      [NSPredicate predicateWithBlock:^BOOL(UIView *button, __unused NSDictionary *bindings) { return !button.hidden; }]];
  NSUInteger count = buttons.count;
  BOOL horizontalLayout = !self.groupWaitingPresentation && NECallUsesPortraitBottomControls(environment);
  CGRect frame = self.groupControlsApplied ? [self groupOperationFrameInEnvironment:environment count:count]
                                           : NECallOperationFrame(environment, count, scale);
  CGRect overlay = NECallOverlayFrame(environment);
  if (!horizontalLayout) {
    CGRect column = CGRectMake(frame.origin.x, CGRectGetMinY(overlay) + 20, frame.size.width, MAX(0, overlay.size.height - 40));
    frame = [NECallLayoutContext interactiveFrame:frame forView:self.superview availableFrame:column];
  }
  if (CGRectIsEmpty(frame)) return;
  if (!self.sideControlsApplied) {
    self.originalBackgroundColor = self.backgroundColor;
    self.originalCornerRadius = self.layer.cornerRadius;
    self.originalHangupImage = [self.hangupBtn imageForState:UIControlStateNormal];
    self.originalHangupColor = self.hangupBtn.backgroundColor;
    self.originalHangupRadius = self.hangupBtn.layer.cornerRadius;
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold];
    [self.hangupBtn setImage:[UIImage systemImageNamed:@"phone.down.fill" withConfiguration:configuration] forState:UIControlStateNormal];
    self.hangupBtn.tintColor = UIColor.whiteColor;
    self.hangupBtn.backgroundColor = [UIColor colorWithRed:1 green:0.23 blue:0.19 alpha:1];
    self.hangupBtn.layer.cornerRadius = 22;
    self.adaptivePlacement = [[NECallViewPlacement alloc] initWithView:self];
    [NSLayoutConstraint deactivateConstraints:self.stackInsets];
    [self.stack removeFromSuperview];
    self.sideScrollView = [[UIScrollView alloc] init];
    self.sideScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.sideScrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.sideScrollView.showsVerticalScrollIndicator = NO;
    self.sideScrollView.showsHorizontalScrollIndicator = NO;
    [self addSubview:self.sideScrollView];
    [self.sideScrollView addSubview:self.stack];
    self.sideStackWidthConstraint =
        [self.stack.widthAnchor constraintEqualToAnchor:self.sideScrollView.frameLayoutGuide.widthAnchor constant:-12];
    self.sideStackHeightConstraint =
        [self.stack.heightAnchor constraintEqualToAnchor:self.sideScrollView.frameLayoutGuide.heightAnchor constant:-12];
    self.sideStackConstraints = @[
      [self.sideScrollView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
      [self.sideScrollView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
      [self.sideScrollView.topAnchor constraintEqualToAnchor:self.topAnchor],
      [self.sideScrollView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
      [self.stack.leadingAnchor constraintEqualToAnchor:self.sideScrollView.contentLayoutGuide.leadingAnchor constant:6],
      [self.stack.trailingAnchor constraintEqualToAnchor:self.sideScrollView.contentLayoutGuide.trailingAnchor constant:-6],
      [self.stack.topAnchor constraintEqualToAnchor:self.sideScrollView.contentLayoutGuide.topAnchor constant:20],
      [self.stack.bottomAnchor constraintEqualToAnchor:self.sideScrollView.contentLayoutGuide.bottomAnchor constant:-20]
    ];
    [NSLayoutConstraint activateConstraints:self.sideStackConstraints];
    self.sideControlsApplied = YES;
  }
  [self.adaptivePlacement applyFrame:frame];
  CGFloat horizontalInset = 0;
  CGFloat verticalInset = 0;
  if (self.groupWaitingPresentation) {
    horizontalInset = (frame.size.width - 44) / 2;
    verticalInset = 16;
  } else if (horizontalLayout) {
    horizontalInset = self.groupControlsApplied ? 16 : 20;
    verticalInset = self.groupControlsApplied ? 16 : 6;
  } else {
    horizontalInset = self.groupControlsApplied ? 10 : 6;
    verticalInset = self.groupControlsApplied ? 16 : 20;
  }
  self.sideStackConstraints[4].constant = horizontalInset;
  self.sideStackConstraints[5].constant = -horizontalInset;
  self.sideStackConstraints[6].constant = verticalInset;
  self.sideStackConstraints[7].constant = -verticalInset;
  if (horizontalLayout) {
    self.sideStackWidthConstraint.active = NO;
    self.sideStackHeightConstraint.constant = -verticalInset * 2;
    self.sideStackHeightConstraint.active = YES;
  } else {
    self.sideStackHeightConstraint.active = NO;
    self.sideStackWidthConstraint.constant = -horizontalInset * 2;
    self.sideStackWidthConstraint.active = YES;
  }
  if ([self.sideButtons isEqualToArray:buttons] &&
      CGSizeEqualToSize(self.sideLayoutSize, frame.size) &&
      self.sideHorizontalLayout == horizontalLayout) return;
  self.sideButtons = buttons;
  self.sideLayoutSize = frame.size;
  self.sideHorizontalLayout = horizontalLayout;
  [NSLayoutConstraint deactivateConstraints:self.sideButtonSizes ?: @[]];
  NSMutableArray *sizes = [NSMutableArray array];
  for (UIView *button in buttons) {
    [sizes addObject:[button.widthAnchor constraintEqualToConstant:44]];
    [sizes addObject:[button.heightAnchor constraintEqualToConstant:44]];
  }
  self.sideButtonSizes = sizes;
  [NSLayoutConstraint activateConstraints:sizes];
  self.stack.axis = horizontalLayout ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
  self.stack.alignment = UIStackViewAlignmentCenter;
  self.stack.distribution = UIStackViewDistributionFill;
  if (self.groupControlsApplied) {
    self.stack.spacing = [self groupControlSpacingInEnvironment:environment count:count];
  } else if (horizontalLayout) {
    CGFloat maxWidth = MAX(0, overlay.size.width - 40);
    self.stack.spacing = count < 2 ? 24 : MAX(4, MIN(24, (maxWidth - count * 44 - 40) / (count - 1)));
  } else {
    self.stack.spacing = 28;
  }
  self.backgroundColor = self.groupWaitingPresentation ? UIColor.clearColor :
      self.groupControlsApplied ? [UIColor colorWithWhite:0 alpha:0.5]
      : [UIColor colorWithRed:0.16 green:0.16 blue:0.20 alpha:0.6];
  self.layer.cornerRadius = MIN(frame.size.width, frame.size.height) / 2;
  [self.actionMenu updateFloatingMenuLayout];
}
- (UIButton *)microPhone {
  if (!_microPhone) {
    _microPhone = [UIButton buttonWithType:UIButtonTypeCustom];
    [_microPhone setImage:[UIImage imageNamed:@"call_voice_on"
                                                   inBundle:self.bundle
                              compatibleWithTraitCollection:nil]
                 forState:UIControlStateNormal];
    [_microPhone setImage:[UIImage imageNamed:@"call_voice_off"
                                                   inBundle:self.bundle
                              compatibleWithTraitCollection:nil]
                 forState:UIControlStateSelected];
    _microPhone.accessibilityIdentifier = @"op_micro_phone";
  }
  return _microPhone;
}
- (UIButton *)cameraBtn {
  if (!_cameraBtn) {
    _cameraBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    [_cameraBtn setImage:[UIImage imageNamed:@"call_camera_on"
                                                  inBundle:self.bundle
                             compatibleWithTraitCollection:nil]
                forState:UIControlStateNormal];
    [_cameraBtn setImage:[UIImage imageNamed:@"call_camera_off"
                                                  inBundle:self.bundle
                             compatibleWithTraitCollection:nil]
                forState:UIControlStateSelected];
    _cameraBtn.accessibilityIdentifier = @"op_video_mute";
  }
  return _cameraBtn;
}
- (UIButton *)hangupBtn {
  if (!_hangupBtn) {
    _hangupBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    [_hangupBtn setImage:[UIImage imageNamed:@"call_hangup"
                                                  inBundle:self.bundle
                             compatibleWithTraitCollection:nil]
                forState:UIControlStateNormal];
    _hangupBtn.accessibilityIdentifier = @"op_hangup";
  }
  return _hangupBtn;
}
- (UIButton *)speakerBtn {
  if (nil == _speakerBtn) {
    _speakerBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    [_speakerBtn setImage:[UIImage imageNamed:@"call_speaker_off"
                                                   inBundle:self.bundle
                              compatibleWithTraitCollection:nil]
                 forState:UIControlStateSelected];
    [_speakerBtn setImage:[UIImage imageNamed:@"call_speaker_on"
                                                   inBundle:self.bundle
                              compatibleWithTraitCollection:nil]
                 forState:UIControlStateNormal];
    _speakerBtn.accessibilityIdentifier = @"op_speaker";
  }
  return _speakerBtn;
}
- (UIButton *)mediaBtn {
  if (nil == _mediaBtn) {
    _mediaBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    [_mediaBtn setImage:[UIImage imageNamed:@"call_switch_audio"
                                                 inBundle:self.bundle
                            compatibleWithTraitCollection:nil]
               forState:UIControlStateNormal];
    [_mediaBtn setImage:[UIImage imageNamed:@"call_switch_video"
                                                 inBundle:self.bundle
                            compatibleWithTraitCollection:nil]
               forState:UIControlStateSelected];
    _mediaBtn.accessibilityIdentifier = @"switch_media_btn";
  }
  return _mediaBtn;
}

- (UIButton *)virtualBtn {
  if (nil == _virtualBtn) {
    _virtualBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    [_virtualBtn setImage:[UIImage imageNamed:@"virtual_background_off"
                                                   inBundle:self.bundle
                              compatibleWithTraitCollection:nil]
                 forState:UIControlStateNormal];
    [_virtualBtn setImage:[UIImage imageNamed:@"virtual_background_on"
                                                   inBundle:self.bundle
                              compatibleWithTraitCollection:nil]
                 forState:UIControlStateSelected];
    _virtualBtn.accessibilityIdentifier = @"virtual_btn";
  }
  return _virtualBtn;
}

- (void)changeAudioStyle {
  [self ne_restoreGroupControls];
  [self restoreOverflowPresentation];
  [self.superview setNeedsLayout];
  [self.stack removeArrangedSubview:self.cameraBtn];
  [self.cameraBtn removeFromSuperview];
  self.mediaBtn.selected = YES;
  if (self.enableVirtualBackground == YES) {
    [self.stack removeArrangedSubview:self.virtualBtn];
    [self.virtualBtn removeFromSuperview];
  }
  self.virtualBtn.hidden = YES;
}

- (void)changeVideoStyle {
  [self ne_restoreGroupControls];
  [self restoreOverflowPresentation];
  [self.superview setNeedsLayout];
  [self.stack insertArrangedSubview:self.cameraBtn atIndex:1];
  self.mediaBtn.selected = NO;
  if (self.enableVirtualBackground == YES) {
    [self.stack insertArrangedSubview:self.virtualBtn atIndex:4];
    self.virtualBtn.selected = NO;
    self.virtualBtn.hidden = NO;
  }
}

- (void)hideMediaSwitch {
  [self restoreOverflowPresentation];
  [self.superview setNeedsLayout];
  [self.stack removeArrangedSubview:self.mediaBtn];
  [self.mediaBtn removeFromSuperview];
  [self.stack removeArrangedSubview:self.cameraBtn];
  [self.cameraBtn removeFromSuperview];
}

- (void)setGroupStyle {
  [self restoreOverflowPresentation];
  [self.superview setNeedsLayout];
  [self.stack removeArrangedSubview:self.mediaBtn];
  [self.mediaBtn removeFromSuperview];
}

- (void)setSingleToGroupStyle {
  [self ne_restoreGroupControls];
  [self restoreOverflowPresentation];
  [self.superview setNeedsLayout];
  if (self.cameraBtn.superview == nil) {
    NSInteger index = MIN((NSInteger)self.stack.arrangedSubviews.count, 1);
    [self.stack insertArrangedSubview:self.cameraBtn atIndex:index];
  }
  if (self.mediaBtn.superview == nil) {
    NSInteger index = MIN((NSInteger)self.stack.arrangedSubviews.count, 3);
    [self.stack insertArrangedSubview:self.mediaBtn atIndex:index];
  }
  if (self.enableVirtualBackground == YES) {
    if (![self.stack.arrangedSubviews containsObject:self.virtualBtn]) {
      NSInteger index = MIN((NSInteger)self.stack.arrangedSubviews.count, 4);
      [self.stack insertArrangedSubview:self.virtualBtn atIndex:index];
    }
    self.virtualBtn.hidden = NO;
  }
  self.mediaBtn.alpha = 0.35;
  self.mediaBtn.enabled = YES;
}

- (void)removeMediaBtn {
  [self restoreOverflowPresentation];
  [self.superview setNeedsLayout];
  [self.stack removeArrangedSubview:self.mediaBtn];
  [self.mediaBtn removeFromSuperview];
}

- (void)setEnableVirtualBackground:(BOOL)enableVirtualBackground {
  [self restoreOverflowPresentation];
  [self.superview setNeedsLayout];
  _enableVirtualBackground = enableVirtualBackground;
  if (enableVirtualBackground == YES) {
    [self.stack insertArrangedSubview:self.virtualBtn atIndex:4];
  }
}

@end

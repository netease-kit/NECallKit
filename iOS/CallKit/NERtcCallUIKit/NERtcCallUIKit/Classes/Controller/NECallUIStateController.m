// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NECallUIStateController.h"
#import "NECallLayoutContext.h"
#import "NECallStateAdaptiveLayout.h"
#import <NECommonKit/NECommonKit-Swift.h>
#import <NERtcCallKit/NERtcCallKit.h>
#import <SDWebImage/SDWebImage.h>
#import "NECallKitUtil.h"
#import "NECallViewController.h"

@interface NECallUIStateController ()

@property(nonatomic, weak) UIView *parentView;

@property(nonatomic, assign, readwrite) CGFloat statusHeight;

@property(nonatomic, assign, readwrite) CGFloat radius;

@property(nonatomic, assign, readwrite) CGFloat titleFontSize;

@property(nonatomic, assign, readwrite) CGFloat subTitleFontSize;

@property(nonatomic, assign, readwrite) CGFloat factor;

@property(nonatomic, assign, readwrite) CGSize buttonSize;

/// 小画面拖拽开始时的中心点位置
@property(nonatomic, assign) CGPoint smallVideoViewStartCenter;

@end

@implementation NECallUIStateController

- (instancetype)init {
  self = [super init];
  if (self) {
    self.factor = 1;
    self.radius = 4.0;
    self.titleFontSize = 20.0;
    self.subTitleFontSize = 14.0;
    self.buttonSize = CGSizeMake(75, 103);
    self.bundle = [NSBundle bundleForClass:NECallViewController.class];
  }
  return self;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  // Do any additional setup after loading the view.
  self.view.backgroundColor = [UIColor clearColor];
  if (self.view.frame.size.height < 600) {
    self.factor = 0.5;
  }
  self.statusHeight = self.view.safeAreaInsets.top;
  [self setupUI];
}

- (void)viewSafeAreaInsetsDidChange {
  [super viewSafeAreaInsetsDidChange];
  self.statusHeight = self.view.safeAreaInsets.top;
  [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  [self ne_updateAdaptiveLayout];
}

/*
#pragma mark - Navigation

// In a storyboard-based application, you will often want to do a little preparation before
navigation
- (void)prepareForSegue:(UIStoryboardSegue *)segue sender:(id)sender {
    // Get the new view controller using [segue destinationViewController].
    // Pass the selected object to the new view controller.
}
*/

#pragma mark lazy init

- (NEVideoView *)bigVideoView {
  if (!_bigVideoView) {
    _bigVideoView = [[NEVideoView alloc] init];
    _bigVideoView.titleLabel.font = [UIFont systemFontOfSize:20];
    _bigVideoView.backgroundColor = [UIColor darkGrayColor];
    _bigVideoView.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _bigVideoView;
}

- (NEVideoView *)smallVideoView {
  if (!_smallVideoView) {
    _smallVideoView = [[NEVideoView alloc] init];
    _smallVideoView.backgroundColor = [UIColor darkGrayColor];
    _smallVideoView.titleLabel.font = [UIFont systemFontOfSize:12];
    // 添加点击手势（切换大小画面）
    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(switchVideoView:)];
    [_smallVideoView addGestureRecognizer:tap];

    // 添加拖拽手势
    UIPanGestureRecognizer *pan =
        [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanGesture:)];
    [_smallVideoView addGestureRecognizer:pan];

    // 设置拖拽手势的优先级，确保点击和拖拽都能正常工作
    [tap requireGestureRecognizerToFail:pan];

    _smallVideoView.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _smallVideoView;
}

- (void)switchVideoView:(UITapGestureRecognizer *)tap {
  self.mainController.showMyBigView = !self.mainController.showMyBigView;
  [self refreshVideoView];

  [self.mainController changeDefaultImage:self.operationView.cameraBtn.selected];

  if (self.mainController.showMyBigView) {
    [self.mainController changeRemoteMute:self.mainController.isRemoteMute
                                videoView:self.smallVideoView];
    [self.mainController changeTitle:self.mainController.isRemoteMute
                           videoView:self.smallVideoView];
    [self.mainController changeTitle:self.operationView.cameraBtn.selected
                           videoView:self.bigVideoView];
  } else {
    [self.mainController changeRemoteMute:self.mainController.isRemoteMute
                                videoView:self.bigVideoView];
    [self.mainController changeTitle:self.mainController.isRemoteMute videoView:self.bigVideoView];
    [self.mainController changeTitle:self.operationView.cameraBtn.selected
                           videoView:self.smallVideoView];
  }
}

- (void)handlePanGesture:(UIPanGestureRecognizer *)panGesture {
  if (!CGRectIsNull([NECallLayoutContext videoDivisionForView:self.view])) return;
  if (!self.smallVideoView || !self.smallVideoView.superview) {
    return;
  }

  CGPoint translation = [panGesture translationInView:self.view];
  CGPoint velocity = [panGesture velocityInView:self.view];

  switch (panGesture.state) {
    case UIGestureRecognizerStateBegan:
      // 记录初始位置
      self.smallVideoViewStartCenter = self.smallVideoView.center;
      break;

    case UIGestureRecognizerStateChanged:
      // 更新小画面位置
      [self updateSmallVideoViewPositionWithTranslation:translation];
      break;

    case UIGestureRecognizerStateEnded:
    case UIGestureRecognizerStateCancelled:
      // 处理拖拽结束，可能需要吸附到边缘
      [self handlePanGestureEndedWithVelocity:velocity];
      break;

    default:
      break;
  }
}

- (void)updateSmallVideoViewPositionWithTranslation:(CGPoint)translation {
  if (!self.smallVideoView || !self.smallVideoView.superview) {
    return;
  }

  // 计算新位置
  CGPoint newCenter = CGPointMake(self.smallVideoViewStartCenter.x + translation.x,
                                  self.smallVideoViewStartCenter.y + translation.y);

  // 获取小画面的尺寸
  CGSize smallVideoSize = self.smallVideoView.bounds.size;
  if (CGSizeEqualToSize(smallVideoSize, CGSizeZero)) {
    smallVideoSize = CGSizeMake(120, 160);  // 默认尺寸
  }

  // 获取父视图的边界
  CGRect parentBounds = self.view.bounds;

  // 计算边界限制
  CGFloat minX = smallVideoSize.width / 2.0;
  CGFloat maxX = parentBounds.size.width - smallVideoSize.width / 2.0;
  CGFloat minY = smallVideoSize.height / 2.0;
  CGFloat maxY = parentBounds.size.height - smallVideoSize.height / 2.0;

  // 限制在边界内
  newCenter.x = MAX(minX, MIN(maxX, newCenter.x));
  newCenter.y = MAX(minY, MIN(maxY, newCenter.y));

  // 更新位置
  self.smallVideoView.center = newCenter;
  [self constrainAdaptiveSmallVideo];
}

- (void)handlePanGestureEndedWithVelocity:(CGPoint)velocity {
  if (!self.smallVideoView || !self.smallVideoView.superview) {
    return;
  }

  // 获取当前中心点
  CGPoint currentCenter = self.smallVideoView.center;
  CGSize parentSize = self.view.bounds.size;

  // 计算到各边缘的距离
  CGFloat distanceToLeft = currentCenter.x;
  CGFloat distanceToRight = parentSize.width - currentCenter.x;
  CGFloat distanceToTop = currentCenter.y;
  CGFloat distanceToBottom = parentSize.height - currentCenter.y;

  // 找到最近的边缘
  CGFloat minDistance =
      MIN(MIN(distanceToLeft, distanceToRight), MIN(distanceToTop, distanceToBottom));

  CGPoint targetCenter = currentCenter;

  // 根据最近的边缘确定目标位置
  if (minDistance == distanceToLeft) {
    // 吸附到左边缘
    targetCenter.x = self.smallVideoView.bounds.size.width / 2.0 + 10;  // 10像素边距
  } else if (minDistance == distanceToRight) {
    // 吸附到右边缘
    targetCenter.x = parentSize.width - self.smallVideoView.bounds.size.width / 2.0 - 10;
  } else if (minDistance == distanceToTop) {
    // 吸附到上边缘
    targetCenter.y = self.smallVideoView.bounds.size.height / 2.0 + 10;
  } else {
    // 吸附到下边缘
    targetCenter.y = parentSize.height - self.smallVideoView.bounds.size.height / 2.0 - 10;
  }

  // 执行吸附动画
  [UIView animateWithDuration:0.3
                        delay:0
                      options:UIViewAnimationOptionCurveEaseOut
                   animations:^{
                     self.smallVideoView.center = targetCenter;
                     [self constrainAdaptiveSmallVideo];
                   }
                   completion:nil];
}

- (void)constrainAdaptiveSmallVideo {
  NECallLayoutEnvironment environment = [NECallLayoutContext environmentForView:self.view];
  if (!environment.usesSideControls) return;
  CGRect available = NECallSmallVideoAvailableFrame(environment, YES);
  self.smallVideoView.frame = [NECallLayoutContext interactiveFrame:
      NECallClampFloatingFrame(self.smallVideoView.frame, available) forView:self.view availableFrame:available];
}

- (UIImageView *)remoteAvatorView {
  if (!_remoteAvatorView) {
    _remoteAvatorView = [[UIImageView alloc] init];
    _remoteAvatorView.image = [UIImage imageNamed:@"avator"
                                         inBundle:self.bundle
                    compatibleWithTraitCollection:nil];
    _remoteAvatorView.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _remoteAvatorView;
}

- (UILabel *)titleLabel {
  if (!_titleLabel) {
    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [UIFont boldSystemFontOfSize:self.titleFontSize];
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.textAlignment = NSTextAlignmentRight;
    _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _titleLabel;
}

- (UILabel *)subTitleLabel {
  if (!_subTitleLabel) {
    _subTitleLabel = [[UILabel alloc] init];
    _subTitleLabel.font = [UIFont boldSystemFontOfSize:self.subTitleFontSize];
    _subTitleLabel.textColor = [UIColor whiteColor];
    _subTitleLabel.text = [NECallKitUtil localizableWithKey:@"waitting_remote_response"];
    _subTitleLabel.textAlignment = NSTextAlignmentRight;
    _subTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _subTitleLabel;
}

- (NECustomButton *)cancelBtn {
  if (!_cancelBtn) {
    _cancelBtn = [[NECustomButton alloc] init];
    _cancelBtn.titleLabel.text = [NECallKitUtil localizableWithKey:@"call_cancel"];
    _cancelBtn.imageView.image = [UIImage imageNamed:@"call_cancel"
                                            inBundle:self.bundle
                       compatibleWithTraitCollection:nil];
    _cancelBtn.maskBtn.accessibilityIdentifier = @"cancel_btn";
    [_cancelBtn.maskBtn addTarget:self.mainController
                           action:@selector(cancelEvent:)
                 forControlEvents:UIControlEventTouchUpInside];
  }
  return _cancelBtn;
}

- (NECustomButton *)rejectBtn {
  if (!_rejectBtn) {
    _rejectBtn = [[NECustomButton alloc] init];
    _rejectBtn.titleLabel.text = [NECallKitUtil localizableWithKey:@"call_reject"];
    _rejectBtn.imageView.image = [UIImage imageNamed:@"call_cancel"
                                            inBundle:self.bundle
                       compatibleWithTraitCollection:nil];
    _rejectBtn.maskBtn.accessibilityIdentifier = @"reject_btn";
    [_rejectBtn.maskBtn addTarget:self.mainController
                           action:@selector(rejectEvent:)
                 forControlEvents:UIControlEventTouchUpInside];
  }
  return _rejectBtn;
}

- (NECustomButton *)acceptBtn {
  if (!_acceptBtn) {
    _acceptBtn = [[NECustomButton alloc] init];
    _acceptBtn.titleLabel.text = [NECallKitUtil localizableWithKey:@"call_accept"];
    _acceptBtn.imageView.image = [UIImage imageNamed:@"call_accept"
                                            inBundle:self.bundle
                       compatibleWithTraitCollection:nil];
    _acceptBtn.imageView.contentMode = UIViewContentModeCenter;
    _acceptBtn.maskBtn.accessibilityIdentifier = @"accept_btn";
    [_acceptBtn.maskBtn addTarget:self.mainController
                           action:@selector(acceptEvent:)
                 forControlEvents:UIControlEventTouchUpInside];
  }
  return _acceptBtn;
}

- (NECustomButton *)microphoneBtn {
  if (nil == _microphoneBtn) {
    _microphoneBtn = [[NECustomButton alloc] init];
    _microphoneBtn.titleLabel.text = [NECallKitUtil localizableWithKey:@"call_micro_phone"];
    _microphoneBtn.imageView.image = [UIImage imageNamed:@"micro_phone"
                                                inBundle:self.bundle
                           compatibleWithTraitCollection:nil];
    _microphoneBtn.imageView.highlightedImage = [UIImage imageNamed:@"micro_phone_mute"
                                                           inBundle:self.bundle
                                      compatibleWithTraitCollection:nil];
    _microphoneBtn.imageView.contentMode = UIViewContentModeCenter;
    _microphoneBtn.maskBtn.accessibilityIdentifier = @"micro_phone";
    [_microphoneBtn.maskBtn addTarget:self.mainController
                               action:@selector(microphoneBtnClick:)
                     forControlEvents:UIControlEventTouchUpInside];
  }
  return _microphoneBtn;
}

- (NECustomButton *)speakerBtn {
  if (nil == _speakerBtn) {
    _speakerBtn = [[NECustomButton alloc] init];
    _speakerBtn.titleLabel.text = [NECallKitUtil localizableWithKey:@"call_speaker"];
    _speakerBtn.imageView.image = [UIImage imageNamed:@"speaker_off"
                                             inBundle:self.bundle
                        compatibleWithTraitCollection:nil];
    _speakerBtn.imageView.highlightedImage = [UIImage imageNamed:@"speaker_on"
                                                        inBundle:self.bundle
                                   compatibleWithTraitCollection:nil];
    _speakerBtn.imageView.contentMode = UIViewContentModeCenter;
    _speakerBtn.maskBtn.accessibilityIdentifier = @"speaker";
    [_speakerBtn.maskBtn addTarget:self.mainController
                            action:@selector(speakerBtnClick:)
                  forControlEvents:UIControlEventTouchUpInside];
  }
  return _speakerBtn;
}

- (UILabel *)centerSubtitleLabel {
  if (nil == _centerSubtitleLabel) {
    _centerSubtitleLabel = [[UILabel alloc] init];
    _centerSubtitleLabel.textColor = [UIColor whiteColor];
    _centerSubtitleLabel.font = [UIFont systemFontOfSize:self.subTitleFontSize];
    _centerSubtitleLabel.text = [NECallKitUtil localizableWithKey:@"waitting_remote_accept"];
    _centerSubtitleLabel.textAlignment = NSTextAlignmentCenter;
    _centerSubtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _centerSubtitleLabel;
}

- (UILabel *)centerTitleLabel {
  if (nil == _centerTitleLabel) {
    _centerTitleLabel = [[UILabel alloc] init];
    _centerTitleLabel.textColor = [UIColor whiteColor];
    _centerTitleLabel.font = [UIFont systemFontOfSize:self.titleFontSize];
    _centerTitleLabel.textAlignment = NSTextAlignmentCenter;
    _centerTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _centerTitleLabel;
}

- (UIImageView *)remoteBigAvatorView {
  if (nil == _remoteBigAvatorView) {
    _remoteBigAvatorView = [[UIImageView alloc] init];
    _remoteBigAvatorView.image = [UIImage imageNamed:@"avator"
                                            inBundle:self.bundle
                       compatibleWithTraitCollection:nil];
    _remoteBigAvatorView.clipsToBounds = YES;
    _remoteBigAvatorView.layer.cornerRadius = self.radius;
    _remoteBigAvatorView.translatesAutoresizingMaskIntoConstraints = NO;
  }
  return _remoteBigAvatorView;
}

#pragma mark - publick

- (void)setupCenterRemoteAvator {
  [self.view addSubview:self.centerSubtitleLabel];

  [NSLayoutConstraint activateConstraints:@[
    [self.centerSubtitleLabel.leftAnchor constraintEqualToAnchor:self.view.leftAnchor],
    [self.centerSubtitleLabel.rightAnchor constraintEqualToAnchor:self.view.rightAnchor],
    [self.centerSubtitleLabel.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor
                                                          constant:-(233 * self.factor + 163)],
    [self.centerSubtitleLabel.heightAnchor constraintEqualToConstant:self.titleFontSize + 2]
  ]];

  [self.view addSubview:self.centerTitleLabel];
  [NSLayoutConstraint activateConstraints:@[
    [self.centerTitleLabel.bottomAnchor constraintEqualToAnchor:self.centerSubtitleLabel.topAnchor
                                                       constant:-10 * self.factor],
    [self.centerTitleLabel.rightAnchor constraintEqualToAnchor:self.view.rightAnchor],
    [self.centerTitleLabel.leftAnchor constraintEqualToAnchor:self.view.leftAnchor],
    [self.centerTitleLabel.heightAnchor constraintEqualToConstant:self.titleFontSize + 2]

  ]];

  [self.view addSubview:self.remoteBigAvatorView];
  [NSLayoutConstraint activateConstraints:@[
    [self.remoteBigAvatorView.heightAnchor constraintEqualToConstant:90],
    [self.remoteBigAvatorView.widthAnchor constraintEqualToConstant:90],
    [self.remoteBigAvatorView.bottomAnchor constraintEqualToAnchor:self.centerTitleLabel.topAnchor
                                                          constant:-10 * self.factor],
    [self.remoteBigAvatorView.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor]
  ]];

  if (self.callParam.remoteAvatar.length <= 0) {
    UIView *cover = [self getDefaultHeaderView:self.callParam.remoteUserAccid
                                          font:[UIFont systemFontOfSize:self.titleFontSize]
                                      showName:self.callParam.remoteShowName];
    [self.remoteBigAvatorView addSubview:cover];
    [NSLayoutConstraint activateConstraints:@[
      [cover.leftAnchor constraintEqualToAnchor:self.remoteBigAvatorView.leftAnchor],
      [cover.rightAnchor constraintEqualToAnchor:self.remoteBigAvatorView.rightAnchor],
      [cover.topAnchor constraintEqualToAnchor:self.remoteBigAvatorView.topAnchor],
      [cover.bottomAnchor constraintEqualToAnchor:self.remoteBigAvatorView.bottomAnchor]
    ]];
  }
}

- (void)setupUI {
}

- (void)refreshUI {
}

- (void)setupVideoCallingUI {
  self.titleLabel.text =
      [NSString stringWithFormat:@"%@ %@", [NECallKitUtil localizableWithKey:@"calling"],
                                 self.callParam.remoteShowName];
  self.subTitleLabel.text = [NECallKitUtil localizableWithKey:@"waitting_remote_accept"];

  if (self.callParam.remoteAvatar.length <= 0) {
    UIView *cover = [self getDefaultHeaderView:self.callParam.remoteUserAccid
                                          font:[UIFont systemFontOfSize:self.titleFontSize]
                                      showName:self.callParam.remoteShowName];
    [self.remoteAvatorView addSubview:cover];
    [NSLayoutConstraint activateConstraints:@[
      [cover.leftAnchor constraintEqualToAnchor:self.remoteAvatorView.leftAnchor],
      [cover.rightAnchor constraintEqualToAnchor:self.remoteAvatorView.rightAnchor],
      [cover.topAnchor constraintEqualToAnchor:self.remoteAvatorView.topAnchor],
      [cover.bottomAnchor constraintEqualToAnchor:self.remoteAvatorView.bottomAnchor]
    ]];
  } else {
    [self.remoteAvatorView sd_setImageWithURL:[NSURL URLWithString:self.callParam.remoteAvatar]
                             placeholderImage:[UIImage imageNamed:@"avator"
                                                                       inBundle:self.bundle
                                                  compatibleWithTraitCollection:nil]];
  }
}

- (void)setupAudioCallingUI {
  self.centerTitleLabel.text =
      [NSString stringWithFormat:@"%@ %@", [NECallKitUtil localizableWithKey:@"calling"],
                                 self.callParam.remoteShowName];
  self.centerSubtitleLabel.text = [NECallKitUtil localizableWithKey:@"waitting_remote_accept"];
  if (self.callParam.remoteAvatar.length <= 0) {
    UIView *cover = [self getDefaultHeaderView:self.callParam.remoteUserAccid
                                          font:[UIFont systemFontOfSize:self.titleFontSize]
                                      showName:self.callParam.remoteShowName];
    [self.remoteBigAvatorView addSubview:cover];
    [NSLayoutConstraint activateConstraints:@[
      [cover.leftAnchor constraintEqualToAnchor:self.remoteBigAvatorView.leftAnchor],
      [cover.rightAnchor constraintEqualToAnchor:self.remoteBigAvatorView.rightAnchor],
      [cover.topAnchor constraintEqualToAnchor:self.remoteBigAvatorView.topAnchor],
      [cover.bottomAnchor constraintEqualToAnchor:self.remoteBigAvatorView.bottomAnchor]
    ]];
  } else {
    [self.remoteBigAvatorView sd_setImageWithURL:[NSURL URLWithString:self.callParam.remoteAvatar]
                                placeholderImage:[UIImage imageNamed:@"avator"
                                                                          inBundle:self.bundle
                                                     compatibleWithTraitCollection:nil]];
  }
}

- (void)setupAudioInCallUI {
  [self.remoteBigAvatorView sd_setImageWithURL:[NSURL URLWithString:self.callParam.remoteAvatar]
                              placeholderImage:[UIImage imageNamed:@"avator"
                                                                        inBundle:self.bundle
                                                   compatibleWithTraitCollection:nil]];
  self.centerTitleLabel.text = [NSString stringWithFormat:@"%@", self.callParam.remoteShowName];
  self.centerSubtitleLabel.hidden = YES;
}

- (void)setupCalledUI {
  self.centerTitleLabel.text = [NSString stringWithFormat:@"%@", self.callParam.remoteShowName];
}

- (NSString *)getInviteText {
  return [NECallKitUtil incomingInviteTextWithCallType:self.callParam.callType
                                      multiCallInvite:self.callParam.multiCallInvite];
}

- (void)refreshVideoView {
  NSLog(@"show my big view : %d", self.mainController.showMyBigView);
  NSLog(@"self.operationView.cameraBtn.selected : %d", self.operationView.cameraBtn.selected);

  BOOL localVideoEnabled = !self.operationView.cameraBtn.selected;
  BOOL remoteVideoEnabled = !self.mainController.isRemoteMute;
  if (self.mainController.showMyBigView) {
    [[NECallEngine sharedInstance]
        setupLocalView:localVideoEnabled ? self.bigVideoView.videoView : nil];
    [[NECallEngine sharedInstance]
        setupRemoteView:remoteVideoEnabled ? self.smallVideoView.videoView : nil];
    NSLog(@"show my big view");
    self.smallVideoView.coverView.hidden = remoteVideoEnabled;
    self.bigVideoView.coverView.hidden = localVideoEnabled;
    self.bigVideoView.userID = [[NIMSDK sharedSDK].v2LoginService getLoginUser];
    self.smallVideoView.userID = self.callParam.remoteUserAccid;
  } else {
    [[NECallEngine sharedInstance]
        setupLocalView:localVideoEnabled ? self.smallVideoView.videoView : nil];
    [[NECallEngine sharedInstance]
        setupRemoteView:remoteVideoEnabled ? self.bigVideoView.videoView : nil];
    NSLog(@"show my small view");
    self.bigVideoView.coverView.hidden = remoteVideoEnabled;
    self.smallVideoView.coverView.hidden = localVideoEnabled;
    self.bigVideoView.userID = self.callParam.remoteUserAccid;
    self.smallVideoView.userID = [[NIMSDK sharedSDK].v2LoginService getLoginUser];
  }
}

- (UIView *)getDefaultHeaderView:(NSString *)accid
                            font:(UIFont *)font
                        showName:(NSString *)showName {
  UIView *headerView = [[UIView alloc] init];
  headerView.backgroundColor = [UIColor colorWithStringWithString:accid];
  headerView.translatesAutoresizingMaskIntoConstraints = NO;
  NSString *show = showName.length > 0 ? showName : accid;
  if (show.length >= 2) {
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [headerView addSubview:label];
    label.textColor = [UIColor whiteColor];
    label.font = font;
    label.text = [show substringWithRange:NSMakeRange(show.length - 2, 2)];
    [NSLayoutConstraint activateConstraints:@[
      [label.centerYAnchor constraintEqualToAnchor:headerView.centerYAnchor],
      [label.centerXAnchor constraintEqualToAnchor:headerView.centerXAnchor]
    ]];
  }
  return headerView;
}

@end

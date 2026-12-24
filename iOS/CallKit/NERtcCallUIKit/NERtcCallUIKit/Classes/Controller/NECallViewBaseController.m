// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NECallViewBaseController.h"
#import <NECommonKit/NECommonKit-Swift.h>
#import <NECommonUIKit/UIView+YXToast.h>
#import <SDWebImage/SDWebImage.h>
#import "NECallKitUtil.h"
#import "NERtcCallUIKit.h"
#import "NECallLayoutContext.h"

@interface NECallFloatingGradientCoverView : UIView
@end

@implementation NECallFloatingGradientCoverView

+ (Class)layerClass {
  return [CAGradientLayer class];
}

@end

@interface NECallViewBaseController ()

@property(nonatomic, assign) BOOL isPlaying;

@property(nonatomic, assign) CallRingType ringType;
@property(nonatomic, strong) NECallGeometryObserver *floatingGeometryObserver;
@property(nonatomic, assign) CGRect previousFloatingAvailableFrame;
@property(nonatomic, assign) UIViewAutoresizing normalAutoresizingMask;
@property(nonatomic, assign) BOOL adaptiveFloatingVideoApplied;

@end

@implementation NECallViewBaseController

- (void)setIsSmallWindow:(BOOL)isSmallWindow {
  if (_isSmallWindow == isSmallWindow) return;
  if (isSmallWindow) {
    self.normalAutoresizingMask = self.view.autoresizingMask;
    self.view.autoresizingMask = UIViewAutoresizingNone;
  } else {
    self.view.autoresizingMask = self.normalAutoresizingMask;
  }
  _isSmallWindow = isSmallWindow;
  [self.view setNeedsLayout];
}

- (instancetype)init {
  self = [super init];
  if (self) {
    // 获取屏幕宽高
    UIScreen *screen = [UIScreen mainScreen];
    self.screenWidth = screen.bounds.size.width;
    self.screenHeight = screen.bounds.size.height;
    self.floatMargin = 10;
    self.bundle = [NSBundle bundleForClass:NECallViewBaseController.class];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleInterruption:)
                                                 name:AVAudioSessionInterruptionNotification
                                               object:nil];
  }
  return self;
}

- (void)dealloc {
  [self.floatingGeometryObserver removeFromSuperview];
  [[NSNotificationCenter defaultCenter]
      removeObserver:self
                name:AVAudioSessionSilenceSecondaryAudioHintNotification
              object:nil];
}

- (void)viewDidLoad {
  [super viewDidLoad];
  // Do any additional setup after loading the view.
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  UIView *container = self.view.superview;
  if (!self.isSmallWindow) {
    self.screenWidth = self.view.bounds.size.width;
    self.screenHeight = self.view.bounds.size.height;
    [self.floatingGeometryObserver removeFromSuperview];
    self.floatingGeometryObserver = nil;
    self.previousFloatingAvailableFrame = CGRectZero;
    self.adaptiveFloatingVideoApplied = NO;
    return;
  }
  if (!container) return;
  if (self.floatingGeometryObserver.superview != container) {
    [self.floatingGeometryObserver removeFromSuperview];
    self.floatingGeometryObserver = [[NECallGeometryObserver alloc] initWithHostView:container];
    __weak typeof(self) weakSelf = self;
    self.floatingGeometryObserver.geometryDidChange = ^{ [weakSelf updateFloatingGeometry]; };
  }
  [self updateFloatingGeometry];
}

- (void)updateFloatingGeometry {
  if (!self.isSmallWindow || !self.view.superview) return;
  UIView *container = self.view.superview;
  NECallLayoutEnvironment environment = [NECallLayoutContext environmentForView:container];
  CGRect available = NECallFloatingAvailableFrame(environment, self.floatMargin);
  if (CGRectIsEmpty(available)) return;
  CGRect frame = self.view.frame;
  if (!CGRectEqualToRect(available, self.previousFloatingAvailableFrame)) {
    frame = NECallRepositionFloatingFrame(frame, self.previousFloatingAvailableFrame, available);
  }
  if (self.callParam.callType == NECallTypeVideo) {
    CGSize targetSize = frame.size;
    if (environment.usesSideControls) {
      targetSize = NECallFloatingVideoSize(environment, frame.size);
      self.view.layer.cornerRadius = NECallFloatingVideoCornerRadius(environment);
      self.adaptiveFloatingVideoApplied = YES;
    } else if (self.adaptiveFloatingVideoApplied) {
      targetSize = CGSizeMake(90, 160);
      self.view.layer.cornerRadius = 0;
      self.adaptiveFloatingVideoApplied = NO;
    }
    if (!CGSizeEqualToSize(frame.size, targetSize) && targetSize.width > 0 && targetSize.height > 0) {
      if (CGRectGetMidX(frame) >= CGRectGetMidX(available)) {
        frame.origin.x = CGRectGetMaxX(frame) - targetSize.width;
      }
      frame.size = targetSize;
      frame = NECallClampFloatingFrame(frame, available);
    }
  }
  frame = [NECallLayoutContext interactiveFrame:frame forView:container];
  if (!CGRectEqualToRect(self.view.frame, frame)) self.view.frame = frame;
  self.previousFloatingAvailableFrame = available;
}

- (void)viewDidDisappear:(BOOL)animated {
  [super viewDidDisappear:animated];
  if (self.isPlaying && self.ringType == CRTCallerRing) {
    [self stopCurrentPlaying];
  }
}

- (void)setupSmallWindown {
  [self.view addSubview:self.recoveryView];
  [NSLayoutConstraint activateConstraints:@[
    [self.recoveryView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [self.recoveryView.leftAnchor constraintEqualToAnchor:self.view.leftAnchor],
    [self.recoveryView.rightAnchor constraintEqualToAnchor:self.view.rightAnchor],
    [self.recoveryView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
  ]];
  [self.view addGestureRecognizer:self.panGesture];
  self.view.clipsToBounds = YES;

  [self.view addSubview:self.coverView];
  [NSLayoutConstraint activateConstraints:@[
    [self.coverView.topAnchor constraintEqualToAnchor:self.recoveryView.topAnchor],
    [self.coverView.leftAnchor constraintEqualToAnchor:self.recoveryView.leftAnchor],
    [self.coverView.rightAnchor constraintEqualToAnchor:self.recoveryView.rightAnchor],
    [self.coverView.bottomAnchor constraintEqualToAnchor:self.recoveryView.bottomAnchor]
  ]];

  [self.coverView addSubview:self.remoteHeaderImage];
  [NSLayoutConstraint activateConstraints:@[
    [self.remoteHeaderImage.centerXAnchor constraintEqualToAnchor:self.coverView.centerXAnchor],
    [self.remoteHeaderImage.centerYAnchor constraintEqualToAnchor:self.coverView.centerYAnchor],
    [self.remoteHeaderImage.widthAnchor constraintEqualToConstant:42],
    [self.remoteHeaderImage.heightAnchor constraintEqualToConstant:42]
  ]];

  [self.recoveryView addSubview:self.audioSmallView];
  [NSLayoutConstraint activateConstraints:@[
    [self.audioSmallView.leftAnchor constraintEqualToAnchor:self.recoveryView.leftAnchor],
    [self.audioSmallView.topAnchor constraintEqualToAnchor:self.recoveryView.topAnchor],
    [self.audioSmallView.bottomAnchor constraintEqualToAnchor:self.recoveryView.bottomAnchor],
    [self.audioSmallView.rightAnchor constraintEqualToAnchor:self.recoveryView.rightAnchor]
  ]];

  UIImage *callImage = [UIImage imageNamed:@"phone_image"
                                  inBundle:self.bundle
             compatibleWithTraitCollection:nil];

  UIImageView *callImageView = [[UIImageView alloc] initWithImage:callImage];
  callImageView.translatesAutoresizingMaskIntoConstraints = NO;
  [self.audioSmallView addSubview:callImageView];
  [NSLayoutConstraint activateConstraints:@[
    [callImageView.centerXAnchor constraintEqualToAnchor:self.audioSmallView.centerXAnchor],
    [callImageView.topAnchor constraintEqualToAnchor:self.audioSmallView.topAnchor constant:11]
  ]];

  [self.audioSmallView addSubview:self.audioSmallViewTimerLabel];
  [NSLayoutConstraint activateConstraints:@[
    [self.audioSmallViewTimerLabel.centerXAnchor
        constraintEqualToAnchor:self.audioSmallView.centerXAnchor],
    [self.audioSmallViewTimerLabel.bottomAnchor
        constraintEqualToAnchor:self.audioSmallView.bottomAnchor
                       constant:-15],
    [self.audioSmallViewTimerLabel.leftAnchor constraintEqualToAnchor:self.audioSmallView.leftAnchor
                                                             constant:3],
    [self.audioSmallViewTimerLabel.rightAnchor
        constraintEqualToAnchor:self.audioSmallView.rightAnchor
                       constant:-3]
  ]];

  [self.remoteHeaderImage sd_setImageWithURL:[NSURL URLWithString:self.callParam.remoteAvatar]
                            placeholderImage:[UIImage imageNamed:@"avator"
                                                                      inBundle:self.bundle
                                                 compatibleWithTraitCollection:nil]];
}

- (void)showToastWithContent:(NSString *)content {
  if (self.callParam.enableShowRecorderToast == NO) {
    return;
  }
  if (content.length <= 0) {
    return;
  }

  [self.preiousWindow ne_makeToast:content];
}

- (BOOL)isJoinRtcWhenCall {
  BOOL enableJoinWhenCall =
      [[[NECallEngine sharedInstance] valueForKeyPath:@"context.joinRtcWhenCall"] boolValue];

  return enableJoinWhenCall;
}

- (void)changeToSmall {
  [[NERtcCallUIKit sharedInstance] changeSmallModeWithTyple:self.callParam.callType];
  self.recoveryView.hidden = NO;
  self.panGesture.enabled = YES;
  if (self.callParam.callType == NECallTypeVideo) {
    [[NECallEngine sharedInstance] setupRemoteView:self.recoveryView];
    self.audioSmallView.hidden = YES;
    NECallLayoutEnvironment environment =
        [NECallLayoutContext environmentForView:self.view.superview ?: self.view];
    self.view.layer.cornerRadius = NECallFloatingVideoCornerRadius(environment);
    self.adaptiveFloatingVideoApplied = environment.usesSideControls;
    if (self.isRemoteMute == YES) {
      self.coverView.hidden = NO;
    }
  } else {
    self.audioSmallView.hidden = NO;
    self.view.layer.cornerRadius = 6;
    self.adaptiveFloatingVideoApplied = NO;
  }
  self.isSmallWindow = YES;
  [self.view setNeedsLayout];
}

- (void)changeToNormal {
  [[NERtcCallUIKit sharedInstance] restoreNormalMode];
  self.recoveryView.hidden = YES;
  self.panGesture.enabled = NO;
  self.isSmallWindow = NO;
  self.view.layer.cornerRadius = 0;
  self.coverView.hidden = YES;
  [self.floatingGeometryObserver removeFromSuperview];
  self.floatingGeometryObserver = nil;
  self.previousFloatingAvailableFrame = CGRectZero;
  self.adaptiveFloatingVideoApplied = NO;
  [self.view setNeedsLayout];
}

- (void)handlePan:(UIPanGestureRecognizer *)gesture {
  UIView *container = self.view.superview;
  NECallLayoutEnvironment environment = [NECallLayoutContext environmentForView:container];
  CGRect available = NECallFloatingAvailableFrame(environment, self.floatMargin);
  if (CGRectIsEmpty(available)) return;
  if (gesture.state == UIGestureRecognizerStateChanged) {
    CGPoint translation = [gesture translationInView:container];
    CGRect frame = CGRectOffset(self.view.frame, translation.x, translation.y);
    self.view.frame = [NECallLayoutContext interactiveFrame:NECallClampFloatingFrame(frame, available) forView:container];
    [gesture setTranslation:CGPointZero inView:container];
  } else if (gesture.state == UIGestureRecognizerStateCancelled ||
             gesture.state == UIGestureRecognizerStateEnded ||
             gesture.state == UIGestureRecognizerStateFailed ||
             gesture.state == UIGestureRecognizerStateRecognized) {
    CGPoint point = CGPointZero;
    if (gesture.view.frame.origin.x + gesture.view.frame.size.width / 2.0 <
        CGRectGetMidX(available)) {
      point.x = CGRectGetMinX(available);
    } else {
      point.x = CGRectGetMaxX(available) - gesture.view.frame.size.width;
    }
    if (gesture.view.frame.origin.y <= CGRectGetMinY(available)) {
      point.y = CGRectGetMinY(available);
    } else if (gesture.view.frame.origin.y + gesture.view.frame.size.height + self.floatMargin >
               CGRectGetMaxY(available)) {
      point.y = CGRectGetMaxY(available) - gesture.view.frame.size.height;
    } else {
      point.y = gesture.view.frame.origin.y;
    }
    [UIView animateWithDuration:0.5
                     animations:^{
                       gesture.view.frame = [NECallLayoutContext interactiveFrame:
                           NECallClampFloatingFrame(CGRectMake(point.x, point.y, gesture.view.frame.size.width,
                                                               gesture.view.frame.size.height), available) forView:container];
                     }];
  }
}

#pragma mark - call ring play

- (void)playRingWithType:(CallRingType)ringType {
  if ([self isJoinRtcWhenCall]) {
    return;
  }
  self.isPlaying = YES;
  self.ringType = ringType;
  [[NERingPlayerManager shareInstance] playRingWithRingType:ringType isRtcPlay:NO];
}

- (void)stopCurrentPlaying {
  if ([self isJoinRtcWhenCall]) {
    return;
  }
  self.isPlaying = NO;
  [[NERingPlayerManager shareInstance] stopCurrentPlaying];
}

// 设置声音设置输出到听筒
- (void)setAudioOutputToReceiver {
  AVAudioSession *session = [AVAudioSession sharedInstance];
  [session setCategory:AVAudioSessionCategoryPlayAndRecord
           withOptions:AVAudioSessionCategoryOptionAllowBluetooth |
                       AVAudioSessionCategoryOptionAllowBluetoothA2DP
                 error:nil];
  [session overrideOutputAudioPort:AVAudioSessionPortOverrideNone error:nil];
  [session setActive:YES error:nil];
  self.isReceiver = YES;
}

// 设置声音输出到扬声器
- (void)setAudioOutputToSpeaker {
  AVAudioSession *session = [AVAudioSession sharedInstance];
  [session setCategory:AVAudioSessionCategoryPlayback
           withOptions:AVAudioSessionCategoryOptionAllowBluetooth |
                       AVAudioSessionCategoryOptionAllowBluetoothA2DP

                 error:nil];
  [session overrideOutputAudioPort:AVAudioSessionPortOverrideSpeaker error:nil];
  [session setActive:YES error:nil];
  self.isReceiver = NO;
}

- (void)setCurrentAudioOutputToRTC {
  [[NERtcEngine sharedEngine] setLoudspeakerMode:!self.isReceiver];
}

- (void)handleInterruption:(NSNotification *)notification {
  NSDictionary *userInfo = notification.userInfo;
  if (userInfo == nil) {
    return;
  }

  AVAudioSessionInterruptionType type =
      [[userInfo valueForKey:AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
  switch (type) {
    case AVAudioSessionInterruptionTypeBegan:
      // 中断开始，暂停播放

      break;
    case AVAudioSessionInterruptionTypeEnded: {
      NERtcCallStatus status = NECallEngine.sharedInstance.callStatus;
      if (self.isPlaying == YES && status != NECallStatusIdle) {
        NSLog(@"handleInterruption playRingWithType happen");
        if (self.isReceiver == YES) {
          [self setAudioOutputToReceiver];
        } else {
          [self setAudioOutputToSpeaker];
        }
        [self playRingWithType:self.ringType];
      }
    } break;
    default:
      break;
  }
}

#pragma mark - lazy init

- (UIView *)coverView {
  if (_coverView == nil) {
    // 使用 CAGradientLayer 作为宿主图层，确保小窗尺寸变化时渐变遮罩始终铺满整个 bounds
    _coverView = [[NECallFloatingGradientCoverView alloc] init];
    _coverView.translatesAutoresizingMaskIntoConstraints = NO;
    CAGradientLayer *gradientLayer = (CAGradientLayer *)_coverView.layer;
    gradientLayer.colors = @[
      (__bridge id)[NECallKitUtil colorWithHexString:@"#232529"].CGColor,
      (__bridge id)[NECallKitUtil colorWithHexString:@"#5E6471"].CGColor
    ];
    gradientLayer.locations = @[ @0.0, @1.0 ];
    gradientLayer.startPoint = CGPointMake(0, 0);
    gradientLayer.endPoint = CGPointMake(0, 1);
    _coverView.hidden = YES;
    // 添加点击手势
    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(changeToNormal)];
    [_coverView addGestureRecognizer:tap];
  }
  return _coverView;
}

- (UIImageView *)remoteHeaderImage {
  if (_remoteHeaderImage == nil) {
    _remoteHeaderImage = [[UIImageView alloc] init];
    _remoteHeaderImage.translatesAutoresizingMaskIntoConstraints = NO;
    _remoteHeaderImage.contentMode = UIViewContentModeScaleAspectFit;
    _remoteHeaderImage.clipsToBounds = YES;
    _remoteHeaderImage.layer.cornerRadius = 4.0;
  }
  return _remoteHeaderImage;
}

- (UIView *)recoveryView {
  if (!_recoveryView) {
    _recoveryView = [[UIView alloc] init];
    _recoveryView.translatesAutoresizingMaskIntoConstraints = NO;
    _recoveryView.backgroundColor = [UIColor clearColor];
    _recoveryView.hidden = YES;

    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(changeToNormal)];
    [_recoveryView addGestureRecognizer:tap];
  }
  return _recoveryView;
}

- (UIPanGestureRecognizer *)panGesture {
  if (!_panGesture) {
    _panGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    _panGesture.enabled = NO;
  }
  return _panGesture;
}

- (UIView *)audioSmallView {
  if (_audioSmallView == nil) {
    _audioSmallView = [[UIView alloc] init];
    _audioSmallView.translatesAutoresizingMaskIntoConstraints = NO;
    _audioSmallView.backgroundColor = UIColor.whiteColor;
    _audioSmallView.hidden = YES;
  }
  return _audioSmallView;
}

- (UILabel *)audioSmallViewTimerLabel {
  if (_audioSmallViewTimerLabel == nil) {
    _audioSmallViewTimerLabel = [[UILabel alloc] init];
    _audioSmallViewTimerLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _audioSmallViewTimerLabel.textColor = [NECallKitUtil colorWithHexString:@"#1BBF52"];
    _audioSmallViewTimerLabel.adjustsFontSizeToFitWidth = YES;
    _audioSmallViewTimerLabel.textAlignment = NSTextAlignmentCenter;
  }
  return _audioSmallViewTimerLabel;
}

- (UIWindow *)preiousWindow {
  return [[NERtcCallUIKit sharedInstance] valueForKey:@"preiousKeywindow"];
}

@end

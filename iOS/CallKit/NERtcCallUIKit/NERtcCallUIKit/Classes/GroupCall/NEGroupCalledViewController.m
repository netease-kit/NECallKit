// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEGroupCalledViewController.h"
#import <Masonry/Masonry.h>
#import "NEGroupUserController.h"
// #import <NERtcSDK/NERtcSDK.h>
#import <SDWebImage/SDWebImage.h>
#import "NECallUIKitMacro.h"
#import "NECustomButton.h"
#import "NECallAdaptiveControls.h"

@interface NEGroupUserController (NECallAdaptiveLayout)
- (void)ne_setConstrainedPreviewPresentation:(BOOL)constrained;
@end

@interface NEGroupCalledViewController ()

@property(nonatomic, strong) NEGroupUser *caller;

@property(nonatomic, strong) UIImageView *bgImageView;
/// 拒绝接听
@property(nonatomic, strong) NECustomButton *rejectBtn;
/// 接听
@property(nonatomic, strong) NECustomButton *acceptBtn;

@property(nonatomic, strong) UIImageView *callerImageView;

@property(nonatomic, strong) UILabel *callerNameLabel;

@property(nonatomic, strong) UILabel *centerSubtitleLabel;

@property(nonatomic, strong) UILabel *membersCountLabel;

@property(nonatomic, assign) CGFloat radius;
@property(nonatomic, assign) CGFloat titleFontSize;
@property(nonatomic, assign) CGFloat subTitleFontSize;
@property(nonatomic, assign) CGFloat factor;
@property(nonatomic, assign) int timerCount;
@property(nonatomic, strong) NEGroupUserController *userController;
@property(nonatomic, strong) NSMapTable<UIView *, NECallViewPlacement *> *ne_placements;
@property(nonatomic, copy) NSArray<UIFont *> *ne_originalFonts;
@property(nonatomic, copy) NSArray<NSNumber *> *ne_originalAlignments;
@property(nonatomic) CGFloat ne_originalAvatarRadius;

@end

@implementation NEGroupCalledViewController

- (void)ne_placeView:(UIView *)view frame:(CGRect)frame {
  [self ne_placeView:view frame:frame availableFrame:CGRectNull];
}

- (void)ne_placeView:(UIView *)view frame:(CGRect)frame availableFrame:(CGRect)availableFrame {
  NECallViewPlacement *placement = [self.ne_placements objectForKey:view];
  if (!placement) {
    placement = [[NECallViewPlacement alloc] initWithView:view];
    [self.ne_placements setObject:placement forKey:view];
  }
  CGRect resolved = [NECallLayoutContext interactiveFrame:frame
                                                  forView:self.view
                                           availableFrame:availableFrame];
  [placement applyFrame:resolved];
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  NECallLayoutEnvironment environment = [NECallLayoutContext environmentForView:self.view];
  NSArray<UILabel *> *labels = @[self.callerNameLabel,self.centerSubtitleLabel,self.membersCountLabel];
  if (!environment.usesSideControls) {
    if (!self.ne_placements) return;
    [self.userController ne_setConstrainedPreviewPresentation:NO];
    for (NECallViewPlacement *placement in self.ne_placements.objectEnumerator) [placement restore];
    for (NSUInteger index = 0; index < labels.count; index++) {
      labels[index].font = self.ne_originalFonts[index];
      labels[index].textAlignment = self.ne_originalAlignments[index].integerValue;
    }
    self.callerImageView.layer.cornerRadius = self.ne_originalAvatarRadius;
    self.userController.view.hidden = self.userController.getAllUsers.count == 0;
    self.ne_placements = nil;
    return;
  }
  CGRect content = NECallOverlayFrame(environment);
  if (CGRectIsEmpty(content)) return;
  if (!self.ne_placements) {
    self.ne_placements = [NSMapTable weakToStrongObjectsMapTable];
    self.ne_originalFonts = @[labels[0].font,labels[1].font,labels[2].font];
    self.ne_originalAlignments = [labels valueForKey:@"textAlignment"];
    self.ne_originalAvatarRadius = self.callerImageView.layer.cornerRadius;
  }
  labels[0].font = [UIFont systemFontOfSize:18 weight:UIFontWeightMedium];
  labels[1].font = [UIFont systemFontOfSize:14];
  labels[2].font = [UIFont systemFontOfSize:14];
  for (UILabel *label in labels) label.textAlignment = NSTextAlignmentLeft;
  CGRect avatar = CGRectMake(content.origin.x + 24, content.origin.y + 18, 60, 60);
  [self ne_placeView:self.callerImageView frame:avatar];
  self.callerImageView.layer.cornerRadius = 30;
  CGRect placedAvatar = self.callerImageView.frame;
  CGFloat textX = CGRectGetMaxX(placedAvatar) + 8;
  CGFloat maxTextWidth = MAX(0, CGRectGetMaxX(content) - textX - 24);
  // 限制在头像右侧的水平行带内避让右上角系统遮挡，只收缩右边界，避免被左推盖住头像或下推错位。
  CGRect nameRow = CGRectMake(textX, placedAvatar.origin.y + 6.5, maxTextWidth, 25);
  [self ne_placeView:labels[0] frame:nameRow availableFrame:nameRow];
  CGRect subRow = CGRectMake(textX, placedAvatar.origin.y + 33.5, maxTextWidth, 20);
  [self ne_placeView:labels[1] frame:subRow availableFrame:subRow];
  CGRect countRow = CGRectMake(content.origin.x + 24, CGRectGetMaxY(placedAvatar) + 16,
                               MAX(0, content.size.width - 48), 20);
  [self ne_placeView:labels[2] frame:countRow availableFrame:countRow];
  CGFloat distance = MIN(200, MAX(75, content.size.width - 48 - 75));
  CGFloat bottom = CGRectGetMaxY(content) - environment.safeAreaBottom - 80 * self.factor;
  CGFloat buttonY = MAX(content.origin.y, bottom - 103);
  [self ne_placeView:self.rejectBtn frame:CGRectMake(CGRectGetMidX(content) - distance / 2 - 37.5, buttonY, 75, 103)];
  [self ne_placeView:self.acceptBtn frame:CGRectMake(CGRectGetMidX(content) + distance / 2 - 37.5, buttonY, 75, 103)];
  [self.userController ne_setConstrainedPreviewPresentation:YES];
  CGFloat previewY = CGRectGetMaxY(labels[2].frame) + 8;
  CGFloat previewHeight = MAX(0, buttonY - 16 - previewY);
  self.userController.view.hidden = self.userController.getAllUsers.count == 0 || previewHeight == 0;
  if (previewHeight > 0) {
    // 先按首行头像高度（40pt）避让右上角状态/Wi-Fi遮挡，只收缩右边界而不把整块头像区下推，
    // 防止外屏出现“还有X人参与通话”与下方参会人头像间距过大的问题。
    CGRect topRowBand = CGRectMake(content.origin.x, previewY, content.size.width, MIN(40, previewHeight));
    CGRect safeTopRow = [NECallLayoutContext interactiveFrame:topRowBand
                                                      forView:self.view
                                               availableFrame:topRowBand];
    CGFloat safeLeft = safeTopRow.size.width > 0 ? safeTopRow.origin.x : content.origin.x;
    CGFloat safeRight = safeTopRow.size.width > 0 ? CGRectGetMaxX(safeTopRow) : CGRectGetMaxX(content);
    // collection 内部左缩进 20pt，外移 4pt 让参会人头像与上方主叫头像及文案左边界（+24pt）对齐。
    CGFloat previewX = MIN(safeRight, MAX(safeLeft, content.origin.x + 4));
    CGFloat previewWidth = MAX(0, safeRight - previewX);
    CGRect previewBox = CGRectMake(previewX, previewY, previewWidth, previewHeight);
    [self ne_placeView:self.userController.view frame:previewBox availableFrame:previewBox];
  }
}

- (instancetype)initWithCaller:(NEGroupUser *)caller {
  self = [super init];
  if (self) {
    self.caller = caller;
    self.factor = 1;
    self.radius = 4.0;
    self.titleFontSize = 20.0;
    self.subTitleFontSize = 14.0;
    self.timerCount = 0;
  }
  return self;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  // Do any additional setup after loading the view.
  if (self.view.frame.size.height < 600) {
    self.factor = 0.5;
  }
  [self setupUI];
}

- (void)setupUI {
  [self.view addSubview:self.bgImageView];
  [self.bgImageView mas_makeConstraints:^(MASConstraintMaker *make) {
    make.edges.equalTo(self.view);
  }];

  UIVisualEffectView *effectView = [[UIVisualEffectView alloc]
      initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
  effectView.alpha = 1;
  [self.view addSubview:effectView];
  [effectView mas_makeConstraints:^(MASConstraintMaker *make) {
    make.edges.equalTo(self.view);
  }];

  CGSize buttonSize = CGSizeMake(75, 103);

  [self.view addSubview:self.callerImageView];
  [self.callerImageView mas_makeConstraints:^(MASConstraintMaker *make) {
    make.size.mas_equalTo(CGSizeMake(90, 90));
    make.top.equalTo(self.view).offset(136 * self.factor);
    make.centerX.equalTo(self.view);
  }];

  [self.view addSubview:self.callerNameLabel];
  [self.callerNameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
    make.top.equalTo(self.callerImageView.mas_bottom).offset(10 * self.factor);
    make.right.left.equalTo(self.view);
  }];

  [self.view addSubview:self.centerSubtitleLabel];
  [self.centerSubtitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
    make.top.equalTo(self.callerNameLabel.mas_bottom).offset(10 * self.factor);
    make.right.left.equalTo(self.view);
  }];

  [self.view addSubview:self.membersCountLabel];
  [self.membersCountLabel mas_makeConstraints:^(MASConstraintMaker *make) {
    make.top.equalTo(self.centerSubtitleLabel.mas_bottom).offset(10 * self.factor);
    make.right.left.equalTo(self.view);
  }];

  [self.view addSubview:self.userController.view];
  [self.userController.view mas_makeConstraints:^(MASConstraintMaker *make) {
    make.left.right.equalTo(self.view);
    make.top.equalTo(self.membersCountLabel.mas_bottom);
    make.height.mas_equalTo(90);
  }];

  /// 接听和拒接按钮
  [self.view addSubview:self.rejectBtn];
  [self.rejectBtn mas_makeConstraints:^(MASConstraintMaker *make) {
    make.centerX.mas_equalTo(-self.view.frame.size.width / 4.0);
    make.bottom.mas_equalTo(self.view.mas_bottom).offset(-80 * self.factor);
    make.size.mas_equalTo(buttonSize);
  }];

  [self.view addSubview:self.acceptBtn];
  [self.acceptBtn mas_makeConstraints:^(MASConstraintMaker *make) {
    make.centerX.mas_equalTo(self.view.frame.size.width / 4.0);
    make.bottom.mas_equalTo(self.view.mas_bottom).offset(-80 * self.factor);
    make.size.mas_equalTo(buttonSize);
  }];

  [self refreshCallerDisplay];
}

- (void)refreshCallerDisplay {
  NSURL *avatarURL = self.caller.avatar.length > 0 ? [NSURL URLWithString:self.caller.avatar] : nil;
  UIImage *placeholder = [UIImage imageNamed:@"avator"
                                    inBundle:[NSBundle bundleForClass:[NERtcCallUIKit class]]
               compatibleWithTraitCollection:nil];
  [self.bgImageView sd_setImageWithURL:avatarURL];
  [self.callerImageView sd_setImageWithURL:avatarURL placeholderImage:placeholder];
  self.callerNameLabel.text =
      self.caller.nickname.length > 0 ? self.caller.nickname : (self.caller.imAccid ?: @"");
}

- (void)updateCaller:(nullable NEGroupUser *)caller {
  self.caller = caller;
  if (self.isViewLoaded) {
    [self refreshCallerDisplay];
    [self.view setNeedsLayout];
  }
}

- (void)removeSelf {
  [self removeFromParentViewController];
  [self.view removeFromSuperview];
}

- (void)changeUsers:(NSArray<NEGroupUser *> *)users {
  [self.userController removeAllUsers];
  [self.userController addUsers:users];
  if ([self.userController getAllUsers].count > 0) {
    self.membersCountLabel.text =
        [NSString stringWithFormat:@"还有%lu人参与通话", [self.userController getAllUsers].count];
    self.userController.view.hidden = NO;
  } else {
    self.membersCountLabel.text = @"";
    self.userController.view.hidden = YES;
  }
  if (self.isViewLoaded) {
    [self.view setNeedsLayout];
  }
}

#pragma mark - action

- (void)rejectEvent:(NECustomButton *)button {
  if (self.delegate && [self.delegate respondsToSelector:@selector(calledDidReject)]) {
    [self.delegate calledDidReject];
  }
}

- (void)acceptEvent:(NECustomButton *)button {
  if (self.delegate && [self.delegate respondsToSelector:@selector(calledDidAccept)]) {
    [self.delegate calledDidAccept];
  }
}

#pragma mark - lazy init

- (UIImageView *)bgImageView {
  if (!_bgImageView) {
    _bgImageView = [[UIImageView alloc] init];
    _bgImageView.userInteractionEnabled = YES;
  }
  return _bgImageView;
}

- (NEGroupUserController *)userController {
  if (!_userController) {
    _userController = [[NEGroupUserController alloc] init];
    _userController.disableCancelUser = YES;
    _userController.hideHeaderSection = YES;
  }
  return _userController;
}

- (NECustomButton *)rejectBtn {
  if (!_rejectBtn) {
    _rejectBtn = [[NECustomButton alloc] init];
    _rejectBtn.titleLabel.text = @"拒绝";
    _rejectBtn.imageView.image =
        [UIImage imageNamed:@"call_cancel"
                                 inBundle:[NSBundle bundleForClass:[NERtcCallUIKit class]]
            compatibleWithTraitCollection:nil];
    [_rejectBtn.maskBtn addTarget:self
                           action:@selector(rejectEvent:)
                 forControlEvents:UIControlEventTouchUpInside];
  }
  return _rejectBtn;
}

- (NECustomButton *)acceptBtn {
  if (!_acceptBtn) {
    _acceptBtn = [[NECustomButton alloc] init];
    _acceptBtn.titleLabel.text = @"接听";
    _acceptBtn.imageView.image =
        [UIImage imageNamed:@"call_accept"
                                 inBundle:[NSBundle bundleForClass:[NERtcCallUIKit class]]
            compatibleWithTraitCollection:nil];
    _acceptBtn.imageView.contentMode = UIViewContentModeCenter;
    _acceptBtn.accessibilityIdentifier = @"accept";
    [_acceptBtn.maskBtn addTarget:self
                           action:@selector(acceptEvent:)
                 forControlEvents:UIControlEventTouchUpInside];
  }
  return _acceptBtn;
}

- (UILabel *)callerNameLabel {
  if (nil == _callerNameLabel) {
    _callerNameLabel = [[UILabel alloc] init];
    _callerNameLabel.textColor = [UIColor whiteColor];
    _callerNameLabel.font = [UIFont systemFontOfSize:self.titleFontSize];
    _callerNameLabel.textAlignment = NSTextAlignmentCenter;
  }
  return _callerNameLabel;
}

- (UIImageView *)callerImageView {
  if (nil == _callerImageView) {
    _callerImageView = [[UIImageView alloc] init];
    _callerImageView.image = [UIImage imageNamed:@"avator"
                                        inBundle:[NSBundle bundleForClass:[NERtcCallUIKit class]]
                   compatibleWithTraitCollection:nil];
    _callerImageView.clipsToBounds = YES;
    _callerImageView.layer.cornerRadius = self.radius;
  }
  return _callerImageView;
}

- (UILabel *)centerSubtitleLabel {
  if (nil == _centerSubtitleLabel) {
    _centerSubtitleLabel = [[UILabel alloc] init];
    _centerSubtitleLabel.textColor = [UIColor whiteColor];
    _centerSubtitleLabel.font = [UIFont systemFontOfSize:self.subTitleFontSize];
    _centerSubtitleLabel.text = @"邀请您加入多人通话……";
    _centerSubtitleLabel.textAlignment = NSTextAlignmentCenter;
  }
  return _centerSubtitleLabel;
}

- (UILabel *)membersCountLabel {
  if (!_membersCountLabel) {
    _membersCountLabel = [[UILabel alloc] init];
    _membersCountLabel.textColor = [UIColor whiteColor];
    _membersCountLabel.font = [UIFont systemFontOfSize:self.subTitleFontSize];
    _membersCountLabel.textAlignment = NSTextAlignmentCenter;
  }
  return _membersCountLabel;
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

@end

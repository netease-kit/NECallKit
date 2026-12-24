// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEGroupCallViewController.h"
#import "NECallAdaptiveControls.h"
#import <Masonry/Masonry.h>
#import <NECommonUIKit/UIView+YXToast.h>
#import <NERtcCallKit/NERtcCallKit.h>
#import <NEXKitBase/NEXKitBase.h>
#import "NECallKitUtil.h"
#import "NECallUIKitMacro.h"
#import "NEDataManager.h"
#import "NEExpandButton.h"
#import "NEGroupCalledViewController.h"
#import "NEGroupInCallViewController.h"
#import "NERtcCallUIKit.h"
#import "NEVideoOperationView.h"

NSString *const kGroupCallKitDismissNoti = @"kGroupCallKitDismissNoti";

@interface NEGroupCallViewController () <NEGroupCalledDelegate, NEGroupCallKitDelegate>

@property(nonatomic, copy, nullable) NSString *extraInfo;

@property(nonatomic, strong) NSMutableArray<NEGroupUser *> *datas;

@property(nonatomic, strong) NSMutableArray<NEGroupUser *> *calledUsers;

@property(nonatomic, strong) NSMutableSet<NSString *> *busyMemberAccids;

@property(nonatomic, assign) BOOL isCalled;

@property(nonatomic, strong) NEGroupUser *caller;

@property(nonatomic, strong) NEGroupCalledViewController *calledController;

@property(nonatomic, strong) NEGroupInCallViewController *inCallController;

@property(nonatomic, strong) NEVideoOperationView *operationView;

@property(nonatomic, assign) CGFloat factor;

@property(nonatomic, strong) NEExpandButton *cameraBtn;

@property(nonatomic, strong) NEExpandButton *inviteBtn;

@property(nonatomic, strong) UILabel *timerLabel;
@property(nonatomic, strong) NECallViewPlacement *ne_timerPlacement;
@property(nonatomic, strong) UIFont *ne_originalTimerFont;
@property(nonatomic, strong) NSDictionary *ne_originalTimerPresentation;
@property(nonatomic, strong) UIImage *ne_originalSwitchCameraImage;
@property(nonatomic, strong) UIImage *ne_originalInviteImage;

@property(nonatomic, strong) NSTimer *timer;

@property(nonatomic, assign) int timerCount;

@property(nonatomic, assign) BOOL isOpenLocalVideo;

@property(nonatomic, assign) BOOL isPlaying;
@end

@implementation NEGroupCallViewController

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  if (self.operationView.superview != self.view) return;
  NECallLayoutEnvironment environment = [NECallLayoutContext environmentForView:self.view];
  [self syncSpeakerForExpandedDuo:[NECallLayoutContext isDuoUnfoldedForView:self.view]];
  // Duo 仅在被叫等待接听时使用单按钮等待态。发起群呼沿用接通后的完整会控，
  // 这样摄像头、麦克风、扬声器和邀请入口，以及计时布局从呼出开始就可见。
  BOOL waiting = self.isCalled && self.calledController != nil;
  [self.operationView ne_setGroupWaitingPresentation:environment.usesSideControls && waiting];
  self.cameraBtn.hidden = environment.usesSideControls && waiting;
  self.inviteBtn.hidden = !self.showInviteButton || (environment.usesSideControls && waiting);
  [self updateSwitchCameraIconForDuo:environment.usesSideControls && !waiting];
  [self updateInviteIconForDuo:environment.usesSideControls && !waiting];
  if (environment.usesSideControls) {
    self.inviteBtn.alpha = 1;
    UIButton *directInvite = (!waiting && self.showInviteButton && !self.inviteBtn.hidden) ? self.inviteBtn : nil;
    [self.operationView ne_setSupplementaryMenuItems:@[] durationLabel:self.timerLabel];
    [self.operationView ne_setGroupControlsWithCameraButton:waiting ? nil : self.cameraBtn
                                              inviteButton:directInvite];
    if (!self.ne_timerPlacement) {
      self.ne_timerPlacement = [[NECallViewPlacement alloc] initWithView:self.timerLabel];
      self.ne_originalTimerFont = self.timerLabel.font;
      self.ne_originalTimerPresentation = @{
        @"background": self.timerLabel.backgroundColor ?: NSNull.null,
        @"radius": @(self.timerLabel.layer.cornerRadius),
        @"masksToBounds": @(self.timerLabel.layer.masksToBounds)
      };
      self.timerLabel.font = [UIFont boldSystemFontOfSize:16];
      self.timerLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
      self.timerLabel.layer.cornerRadius = 24;
      self.timerLabel.layer.masksToBounds = YES;
    }
    CGRect overlay = NECallOverlayFrame(environment);
    if (!CGRectIsEmpty(overlay)) {
      CGFloat timerHeight = 48;
      CGFloat timerWidth = MAX(67, [self.timerLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, timerHeight)].width + 16);
      CGRect timer = CGRectMake(CGRectGetMinX(overlay) + 24, CGRectGetMinY(overlay) + 24, timerWidth, timerHeight);
      [self.ne_timerPlacement applyFrame:timer];
    }
  } else {
    self.inviteBtn.alpha = 1;
    [self.operationView ne_setSupplementaryMenuItems:@[] durationLabel:nil];
    [self.operationView ne_restoreGroupControls];
    if (self.ne_timerPlacement) {
      [self.ne_timerPlacement restore];
      if (self.ne_originalTimerFont) self.timerLabel.font = self.ne_originalTimerFont;
      id background = self.ne_originalTimerPresentation[@"background"];
      self.timerLabel.backgroundColor = background == NSNull.null ? nil : background;
      self.timerLabel.layer.cornerRadius = [self.ne_originalTimerPresentation[@"radius"] doubleValue];
      self.timerLabel.layer.masksToBounds = [self.ne_originalTimerPresentation[@"masksToBounds"] boolValue];
      self.ne_originalTimerPresentation = nil;
      self.ne_originalTimerFont = nil;
      self.ne_timerPlacement = nil;
    }
  }
  [self.operationView ne_updateLayoutWithEnvironment:environment legacyScale:self.factor];
}

- (void)updateSwitchCameraIconForDuo:(BOOL)duo {
  if (!_cameraBtn) return;
  if (!self.ne_originalSwitchCameraImage) {
    self.ne_originalSwitchCameraImage = [_cameraBtn imageForState:UIControlStateNormal];
  }
  NSBundle *bundle = [NSBundle bundleForClass:[NERtcCallUIKit class]];
  UIImage *image = duo ? [UIImage imageNamed:@"duo_switch_camera"
                                      inBundle:bundle
                 compatibleWithTraitCollection:nil]
                       : self.ne_originalSwitchCameraImage;
  if (image) [_cameraBtn setImage:image forState:UIControlStateNormal];
}

- (void)updateInviteIconForDuo:(BOOL)duo {
  if (!_inviteBtn) return;
  if (!self.ne_originalInviteImage) {
    self.ne_originalInviteImage = [_inviteBtn imageForState:UIControlStateNormal];
  }
  NSBundle *bundle = [NSBundle bundleForClass:[NERtcCallUIKit class]];
  UIImage *image = duo ? [UIImage imageNamed:@"duo_invite_button"
                                      inBundle:bundle
                 compatibleWithTraitCollection:nil]
                       : self.ne_originalInviteImage;
  if (image) [_inviteBtn setImage:image forState:UIControlStateNormal];
}

@synthesize extraInfo = _extraInfo;

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (instancetype)initWithCalled:(BOOL)isCalled withCaller:(NEGroupUser *)caller {
  self = [super init];
  if (self) {
    self.datas = [[NSMutableArray alloc] init];
    self.calledUsers = [[NSMutableArray alloc] init];
    self.busyMemberAccids = [[NSMutableSet alloc] init];
    self.caller = caller;
    self.isCalled = isCalled;
    self.factor = 1.0;
    self.timerCount = 0;
    self.showInviteButton = NO;  // 默认显示邀请按钮
    self.isPlaying = NO;
  }
  return self;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  // Do any additional setup after loading the view.
  if (self.view.frame.size.height < 600) {
    self.factor = 0.5;
  }
  [[NEGroupCallKit sharedInstance] addDelegate:self];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(appWillEnterForeground:)
                                               name:UIApplicationWillEnterForegroundNotification
                                             object:nil];
  [[NERtcCallKit sharedInstance] muteLocalVideo:YES];
  [[NERtcCallKit sharedInstance] enableLocalVideo:NO];
  [self setupInCallUI];
  [self.view addSubview:self.timerLabel];
  self.timerLabel.translatesAutoresizingMaskIntoConstraints = NO;
  [NSLayoutConstraint activateConstraints:@[
    [self.timerLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
    [self.timerLabel.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor
                                               constant:16 * self.factor]
  ]];
  if (self.isCalled == YES) {
    if ([[NERtcCallUIKit sharedInstance] isNativeIncomingRingEnabled]) {
      [self playRingWithType:CRTCalleeRing];
    }
    [self setupCalledMaskUI];
  } else {
    [self playRingWithType:CRTCallerRing];
    [self startTimer];
    GroupCallParam *param = [[GroupCallParam alloc] init];
    NSMutableArray *calleeList = [[NSMutableArray alloc] init];
    for (NEGroupUser *user in self.datas) {
      if ([user.imAccid isEqualToString:self.caller.imAccid]) {
        user.state = GroupMemberStateInChannel;
        continue;
      }
      [calleeList addObject:user.imAccid];
    }
    param.calleeList = calleeList;
    if (self.callId) {
      param.callId = self.callId;
    } else {
      NSString *uuid = [self getRandomString];
      param.callId = uuid;
      self.callId = uuid;
    }
    param.groupId = self.groupId;
    param.extraInfo = self.extraInfo;
    if (self.groupId.length > 0) {
      param.groupType = GroupTypeDiscussion;
    }
    NEXKitBaseLogInfo(@"call id : %@", param.callId);
    NEXKitBaseLogInfo(@"call id length : %lu", (unsigned long)param.callId.length);

    // 设置推送参数
    if (self.pushParam) {
      param.pushParam = self.pushParam;
      NEXKitBaseLogInfo(@"使用自定义推送参数 - pushMode: %ld, pushContent: %@",
                        (long)self.pushParam.pushMode, self.pushParam.pushContent);
    }

    [[NEGroupCallKit sharedInstance]
         groupCall:param
        completion:^(NSError *_Nullable error, GroupCallResult *_Nullable result) {
          if (error != nil) {
            //            [UIApplication.sharedApplication.keyWindow
            //            ne_makeToast:error.localizedDescription];
            [self didBack];
            return;
          }
          NEXKitBaseLogInfo(@"group call :%@  result : %@", error, result);
        }];
  }
}

- (void)addUser:(NSArray<NEGroupUser *> *)users {
  [self.datas addObjectsFromArray:users];
}

- (NSString *)getRandomString {
  NSMutableString *muta = [NSMutableString stringWithString:@"1"];
  for (int i = 0; i < 11; i++) {
    int x = random() % 10;
    [muta appendFormat:@"%d", x];
  }
  return muta;
}

#pragma mark - UI

- (void)setupCalledMaskUI {
  [self.calledUsers removeAllObjects];
  if (self.caller.imAccid.length > 0) {
    [self.calledUsers addObject:self.caller];
  }
  for (NEGroupUser *user in self.datas) {
    if (user.imAccid.length == 0 || [user.imAccid isEqualToString:self.caller.imAccid]) {
      continue;
    }
    [self.calledUsers addObject:user];
  }
  self.calledController = [[NEGroupCalledViewController alloc] initWithCaller:self.caller];
  [self.calledController changeUsers:self.datas];
  [self addChildViewController:self.calledController];
  [self.view addSubview:self.calledController.view];
  self.calledController.delegate = self;
  [self.calledController.view mas_makeConstraints:^(MASConstraintMaker *make) {
    make.edges.equalTo(self.view);
  }];
  [self queryCurrentGroupMembersForCalledUI];
}

- (void)setupInCallUI {
  // 通话主界面(群组通话成员列表)
  self.inCallController = [[NEGroupInCallViewController alloc] init];
  [self refreshCollection];
  [self addChildViewController:self.inCallController];
  [self.view addSubview:self.inCallController.view];
  [self.inCallController.view mas_makeConstraints:^(MASConstraintMaker *make) {
    make.edges.equalTo(self.view);
  }];

  // 工具栏(挂断 麦克风 关闭开启式视频等)
  [self.view addSubview:self.operationView];
  [self.operationView mas_makeConstraints:^(MASConstraintMaker *make) {
    make.centerX.mas_equalTo(self.view.mas_centerX);
    make.height.mas_equalTo(60);
    make.width.equalTo(self.view).multipliedBy(0.8);
    make.bottom.mas_equalTo(-50 * self.factor);
  }];

  // 前后摄像头
  [self.view addSubview:self.cameraBtn];
  self.cameraBtn.translatesAutoresizingMaskIntoConstraints = NO;
  [NSLayoutConstraint activateConstraints:@[
    [self.cameraBtn.leftAnchor constraintEqualToAnchor:self.view.leftAnchor constant:12],
    [self.cameraBtn.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12]
  ]];

  // 邀请按钮 - 根据配置决定是否显示
  if (self.showInviteButton) {
    [self.view addSubview:self.inviteBtn];
    self.inviteBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
      [self.inviteBtn.rightAnchor constraintEqualToAnchor:self.view.rightAnchor constant:-12],
      [self.inviteBtn.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
      [self.inviteBtn.widthAnchor constraintEqualToConstant:40],
      [self.inviteBtn.heightAnchor constraintEqualToConstant:40]
    ]];
  } else {
    self.inviteBtn.hidden = YES;
  }
}

- (void)startTimer {
  if (self.timer != nil) {
    return;
  }
  if (self.timerLabel.hidden == YES) {
    self.timerLabel.hidden = NO;
  }
  self.timer = [NSTimer scheduledTimerWithTimeInterval:1
                                                target:self
                                              selector:@selector(figureTimer)
                                              userInfo:nil
                                               repeats:YES];
}

- (void)figureTimer {
  self.timerCount++;
  self.timerLabel.text = [self timeFormatted:self.timerCount];
  [self.view setNeedsLayout];
}

- (NSString *)timeFormatted:(int)totalSeconds {
  if (totalSeconds < 3600) {
    int seconds = totalSeconds % 60;
    int minutes = (totalSeconds / 60) % 60;
    return [NSString stringWithFormat:@"%02d:%02d", minutes, seconds];
  }
  int seconds = totalSeconds % 60;
  int minutes = (totalSeconds / 60) % 60;
  int hours = totalSeconds / 3600;
  return [NSString stringWithFormat:@"%02d:%02d:%02d", hours, minutes, seconds];
}

- (void)setCalledCount {
  NSDate *date = [NSDate date];
  NSTimeInterval time = [date timeIntervalSince1970];
  int value = time - self.startTimestamp / 1000;
  self.timerCount = value;
  NEXKitBaseLogInfo(@"setCalledCount %d", self.timerCount);
}

- (NSMutableArray<NSArray<NEGroupUser *> *> *)chunkArray:(NSArray<NEGroupUser *> *)array
                                                withSize:(NSInteger)size {
  NSMutableArray<NSArray<NEGroupUser *> *> *arrayOfArrays = [NSMutableArray array];
  NSInteger itemsRemaining = [array count];
  NSInteger j = 0;
  while (itemsRemaining) {
    NSRange range = NSMakeRange(j, MIN(size, itemsRemaining));
    NSArray *subarray = [array subarrayWithRange:range];
    [arrayOfArrays addObject:subarray];
    itemsRemaining -= range.length;
    j += range.length;
  }
  return arrayOfArrays;
}

- (void)setLocalVideoEnable:(BOOL)enable {
  for (int i = 0; i < self.datas.count; i++) {
    NEGroupUser *user = [self.datas objectAtIndex:i];
    if (user.imAccid.length > 0 &&
        [user.imAccid isEqualToString:[NIMSDK.sharedSDK.v2LoginService getLoginUser]]) {
      user.isOpenVideo = enable;
      user.isShowLocalVideo = enable;
      NEXKitBaseLogInfo(@"setLocalVideoEnable %d", enable);
      NEXKitBaseLogInfo(@"setLocalVideoEnable accid : %@", user.imAccid);
      break;
    }
  }
  [self refreshCollection];
}

- (void)playRingWithType:(CallRingType)ringType {
  self.isPlaying = YES;
  [[NERingPlayerManager shareInstance] playRingWithRingType:ringType
                                                  isRtcPlay:ringType == CRTCallerRing ? YES : NO];
}

- (void)stopCurrentPlaying {
  if (!self.isPlaying) {
    return;
  }
  self.isPlaying = NO;
  [[NERingPlayerManager shareInstance] stopCurrentPlaying];
}

- (BOOL)isCurrentUserAcceptedInMembers:(NSArray<GroupCallMember *> *)members {
  NSString *currentAccid = [NIMSDK.sharedSDK.v2LoginService getLoginUser];
  if (currentAccid.length == 0) {
    return NO;
  }
  for (GroupCallMember *member in members) {
    if (![member.imAccid isEqualToString:currentAccid]) {
      continue;
    }
    if (member.state == GroupMemberStateAccept || member.state == GroupMemberStateInChannel) {
      return YES;
    }
  }
  return NO;
}

- (void)syncCalledUIAfterExternalGroupAcceptWithMembers:(NSArray<GroupCallMember *> *)members {
  if (!self.isCalled || self.calledController == nil) {
    return;
  }
  if (![self isCurrentUserAcceptedInMembers:members]) {
    return;
  }

  NEXKitBaseLogInfo(@"sync called UI after external group accept, callId: %@", self.callId);
  [self stopCurrentPlaying];
  [self.calledController removeFromParentViewController];
  [self.calledController.view removeFromSuperview];
  self.calledController = nil;
  [self startTimer];
}

- (void)queryCurrentGroupMembersForCalledUI {
  if (!self.isCalled || self.calledController == nil) {
    return;
  }
  NSString *callId = self.callId ?: [NEGroupCallKit sharedInstance].callId;
  if (callId.length == 0) {
    return;
  }

  GroupQueryMembersParam *param = [[GroupQueryMembersParam alloc] init];
  param.callId = callId;
  __weak typeof(self) weakSelf = self;
  [[NEGroupCallKit sharedInstance]
      groupQueryMembers:param
             completion:^(NSError *_Nullable error, GroupQueryMembersResult *_Nullable result) {
               if (error != nil || result == nil) {
                 NEXKitBaseLogInfo(@"query group members for called UI failed: %@",
                                   error.localizedDescription);
                 return;
               }
               dispatch_async(dispatch_get_main_queue(), ^{
                 __strong typeof(weakSelf) strongSelf = weakSelf;
                 if (!strongSelf || !strongSelf.isCalled || strongSelf.calledController == nil) {
                   return;
                 }
                 if (result.callId.length > 0 && strongSelf.callId.length > 0 &&
                     ![result.callId isEqualToString:strongSelf.callId]) {
                   return;
                 }
                 [strongSelf syncCalledUIAfterExternalGroupAcceptWithMembers:result.calleeList];
                 if (strongSelf.calledController == nil) {
                   return;
                 }
                 [strongSelf refreshCalledUIWithQueryResult:result];
               });
             }];
}

- (void)refreshCalledUIWithQueryResult:(GroupQueryMembersResult *)result {
  NSString *currentAccid = [NIMSDK.sharedSDK.v2LoginService getLoginUser];
  NSString *preferredCallerAccid = result.callerInfo.imAccid;
  if (preferredCallerAccid.length > 0 && currentAccid.length > 0 &&
      [preferredCallerAccid isEqualToString:currentAccid]) {
    preferredCallerAccid = nil;
  }

  NSMutableArray<GroupCallMember *> *activeMembers = [[NSMutableArray alloc] init];
  NSMutableSet<NSString *> *seenAccids = [[NSMutableSet alloc] init];
  for (GroupCallMember *member in result.calleeList) {
    if (member.imAccid.length == 0 || member.state == GroupMemberStateHangup ||
        (currentAccid.length > 0 && [member.imAccid isEqualToString:currentAccid]) ||
        [seenAccids containsObject:member.imAccid]) {
      continue;
    }
    [seenAccids addObject:member.imAccid];
    [activeMembers addObject:member];
  }
  if (preferredCallerAccid.length > 0 && ![seenAccids containsObject:preferredCallerAccid]) {
    GroupCallMember *callerMember = result.callerInfo ?: [[GroupCallMember alloc] init];
    callerMember.imAccid = preferredCallerAccid;
    [seenAccids addObject:preferredCallerAccid];
    [activeMembers addObject:callerMember];
  }
  if (activeMembers.count == 0) {
    return;
  }

  __weak typeof(self) weakSelf = self;
  [[NEDataManager shareInstance]
      fetchUserWithMembers:activeMembers
                completion:^(NSError *_Nullable error, NSArray<NEGroupUser *> *_Nonnull users) {
                  dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf || !strongSelf.isCalled ||
                        strongSelf.calledController == nil) {
                      return;
                    }
                    [strongSelf applyCalledUsers:users
                                    hangupAccids:nil
                            preferredCallerAccid:preferredCallerAccid
                                      replaceAll:YES];
                  });
                }];
}

- (void)applyCalledUsers:(NSArray<NEGroupUser *> *)users
            hangupAccids:(nullable NSSet<NSString *> *)hangupAccids
    preferredCallerAccid:(nullable NSString *)preferredCallerAccid
              replaceAll:(BOOL)replaceAll {
  if (!self.isCalled || self.calledController == nil) {
    return;
  }
  NSString *currentAccid = [NIMSDK.sharedSDK.v2LoginService getLoginUser];

  NSMutableArray<NEGroupUser *> *merged = [[NSMutableArray alloc] init];
  NSMutableDictionary<NSString *, NSNumber *> *indexByAccid = [[NSMutableDictionary alloc] init];

  if (!replaceAll) {
    for (NEGroupUser *existing in self.calledUsers) {
      if (existing.imAccid.length == 0 ||
          (currentAccid.length > 0 && [existing.imAccid isEqualToString:currentAccid]) ||
          [hangupAccids containsObject:existing.imAccid]) {
        continue;
      }
      if (indexByAccid[existing.imAccid] == nil) {
        indexByAccid[existing.imAccid] = @(merged.count);
        [merged addObject:existing];
      }
    }
  }

  for (NEGroupUser *user in users) {
    if (user.imAccid.length == 0 ||
        (currentAccid.length > 0 && [user.imAccid isEqualToString:currentAccid]) ||
        user.state == GroupMemberStateHangup ||
        [hangupAccids containsObject:user.imAccid]) {
      continue;
    }
    NSNumber *existingIndex = indexByAccid[user.imAccid];
    if (existingIndex != nil) {
      merged[existingIndex.unsignedIntegerValue] = user;
    } else {
      indexByAccid[user.imAccid] = @(merged.count);
      [merged addObject:user];
    }
  }

  [self.calledUsers removeAllObjects];
  [self.calledUsers addObjectsFromArray:merged];

  NEGroupUser *resolvedCaller = nil;
  NSString *existingCallerAccid = self.caller.imAccid;
  if (existingCallerAccid.length > 0 &&
      (currentAccid.length == 0 || ![existingCallerAccid isEqualToString:currentAccid])) {
    NSNumber *callerIndex = indexByAccid[existingCallerAccid];
    resolvedCaller = callerIndex != nil ? merged[callerIndex.unsignedIntegerValue] : self.caller;
  }
  if (resolvedCaller == nil && preferredCallerAccid.length > 0 &&
      (currentAccid.length == 0 || ![preferredCallerAccid isEqualToString:currentAccid])) {
    NSNumber *preferredIndex = indexByAccid[preferredCallerAccid];
    if (preferredIndex != nil) {
      resolvedCaller = merged[preferredIndex.unsignedIntegerValue];
    }
  }
  if (resolvedCaller == nil && merged.count > 0) {
    for (NEGroupUser *candidate in merged) {
      if (candidate.state == GroupMemberStateAccept ||
          candidate.state == GroupMemberStateInChannel) {
        resolvedCaller = candidate;
        break;
      }
    }
    if (resolvedCaller == nil) {
      resolvedCaller = merged.firstObject;
    }
  }

  if (resolvedCaller != nil) {
    self.caller = resolvedCaller;
    [self.calledController updateCaller:resolvedCaller];
  }

  NSMutableArray<NEGroupUser *> *otherUsers = [[NSMutableArray alloc] init];
  for (NEGroupUser *user in merged) {
    if (resolvedCaller.imAccid.length > 0 &&
        [user.imAccid isEqualToString:resolvedCaller.imAccid]) {
      continue;
    }
    [otherUsers addObject:user];
  }
  [self.calledController changeUsers:otherUsers];
}

- (void)queryCurrentGroupMembersForExternalAccept {
  [self queryCurrentGroupMembersForCalledUI];
}

- (void)appWillEnterForeground:(NSNotification *)notification {
  [self queryCurrentGroupMembersForExternalAccept];
}

#pragma mark - delegate

- (void)calledDidAccept {
  [self.calledController removeFromParentViewController];
  [self.calledController.view removeFromSuperview];
  self.calledController = nil;
  [self.view setNeedsLayout];
  GroupAcceptParam *param = [[GroupAcceptParam alloc] init];
  param.callId = self.callId;
  __weak typeof(self) weakSelf = self;
  [self startTimer];
  [[NEGroupCallKit sharedInstance]
      groupAccept:param
       completion:^(NSError *_Nullable error, GroupAcceptResult *_Nullable result) {
         [self stopCurrentPlaying];
         if (error != nil) {
           [UIApplication.sharedApplication.keyWindow ne_makeToast:error.localizedDescription];
           [weakSelf didBack];
           return;
         }
         NEXKitBaseLogInfo(@"call member user list : %@", result.groupCallInfo.calleeList);
         [NEDataManager.shareInstance
             fetchUserWithMembers:result.groupCallInfo.calleeList
                       completion:^(NSError *_Nullable error,
                                    NSArray<NEGroupUser *> *_Nonnull users) {
                         // 保存原始 datas 的顺序
                         NSMutableArray<NSString *> *originalAccidOrder =
                             [[NSMutableArray alloc] init];
                         for (NEGroupUser *user in weakSelf.datas) {
                           [originalAccidOrder addObject:user.imAccid];
                         }

                         // 创建 users 的字典，以 imAccid 为 key
                         NSMutableDictionary<NSString *, NEGroupUser *> *usersDict =
                             [[NSMutableDictionary alloc] init];
                         for (NEGroupUser *user in users) {
                           [usersDict setObject:user forKey:user.imAccid];
                         }

                         // 按照原始顺序重新排列 users
                         NSMutableArray<NEGroupUser *> *orderedUsers =
                             [[NSMutableArray alloc] init];
                         for (NSString *accid in originalAccidOrder) {
                           NEGroupUser *user = [usersDict objectForKey:accid];
                           if (user) {
                             [orderedUsers addObject:user];
                           }
                         }

                         // 添加新用户（不在原始顺序中的）
                         for (NEGroupUser *user in users) {
                           if (![originalAccidOrder containsObject:user.imAccid]) {
                             [orderedUsers addObject:user];
                           }
                         }

                         [weakSelf.datas removeAllObjects];
                         [weakSelf.datas addObjectsFromArray:orderedUsers];
                         [weakSelf refreshCollection];
                       }];
       }];
}

- (void)calledDidReject {
  GroupHangupParam *param = [[GroupHangupParam alloc] init];
  param.callId = self.callId;
  [[NEGroupCallKit sharedInstance]
      groupHangup:param
       completion:^(NSError *_Nullable error, GroupHangupResult *_Nullable result) {
         if (error != nil) {
           [[UIApplication sharedApplication].keyWindow ne_makeToast:error.localizedDescription];
           return;
         }
       }];
  [self didBack];
}

- (void)refreshCollection {
  NEXKitBaseLogInfo(@"refreshCollection data count %lu", (unsigned long)self.datas.count);
  [self.inCallController changeUsers:[self chunkArray:self.datas withSize:4]];
  [self.view setNeedsLayout];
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
#pragma mark - action
- (void)switchCameraBtn:(UIButton *)button {
  [[NERtcEngine sharedEngine] switchCamera];
}

- (void)microPhoneClick:(UIButton *)button {
  button.selected = !button.selected;
  [[NERtcCallKit sharedInstance] muteLocalAudio:button.selected];
}

- (void)cameraBtnClick:(UIButton *)button {
  if (button.isSelected == YES) {
    if (self.isOpenLocalVideo == NO) {
      [NERtcCallKit.sharedInstance enableLocalVideo:YES];
      self.isOpenLocalVideo = YES;
      NEXKitBaseLogInfo(@"open local video");
    }
    [self setLocalVideoEnable:YES];
    [[NERtcCallKit sharedInstance] muteLocalVideo:NO];
  } else {
    [self setLocalVideoEnable:NO];
    [[NERtcCallKit sharedInstance] muteLocalVideo:YES];
  }
  button.selected = !button.isSelected;
}

- (void)hangupBtnClick:(UIButton *)button {
  NEXKitBaseLogInfo(@"hangup btn click");
  //[self dismissViewControllerAnimated:YES completion:nil];
  [self didBack];
  GroupHangupParam *param = [[GroupHangupParam alloc] init];
  param.callId = self.callId;
  [[NEGroupCallKit sharedInstance]
      groupHangup:param
       completion:^(NSError *_Nullable error, GroupHangupResult *_Nullable result){

       }];
}

- (void)syncSpeakerForExpandedDuo:(BOOL)expanded {
  if (!expanded || !_operationView || !_operationView.speakerBtn.selected) return;
  [NERtcEngine.sharedEngine setLoudspeakerMode:YES];
  _operationView.speakerBtn.selected = NO;
}

- (void)operationSpeakerClick:(UIButton *)btn {
  if ([NECallLayoutContext isDuoUnfoldedForView:self.view]) {
    [self syncSpeakerForExpandedDuo:YES];
    [self.view ne_makeToast:[NECallKitUtil localizableWithKey:@"duo_expanded_earpiece_unsupported"]];
    return;
  }
  int ret = [NERtcEngine.sharedEngine setLoudspeakerMode:btn.selected];
  if (ret == 0) {
    btn.selected = !btn.selected;
  } else {
    [self.view ne_makeToast:[NECallKitUtil localizableWithKey:@"operation_failed"]];
  }
}

- (void)changeCameraFrontOrBack {
  [[NERtcEngine sharedEngine] switchCamera];
}

- (void)inviteUsers {
  // 获取当前通话的callId
  NSString *callId = self.callId ?: @"";

  // 获取当前通话中的用户ID列表
  NSMutableArray<NSString *> *inCallUserIds = [[NSMutableArray alloc] init];
  for (NEGroupUser *user in self.datas) {
    if (user.imAccid.length > 0) {
      [inCallUserIds addObject:user.imAccid];
    }
  }

  NEXKitBaseLogInfo(@"NEGroupCallViewController inviteUsers callId:%@, groupId:%@, userCount:%ld",
                    callId, self.groupId, (long)inCallUserIds.count);

  // 通过代理回调到 NERtcCallUIKit
  if (self.delegate &&
      [self.delegate respondsToSelector:
                         @selector(inviteUsersWithCallId:groupId:inCallUsers:completion:)]) {
    __weak typeof(self) weakSelf = self;
    [self.delegate
        inviteUsersWithCallId:callId
                      groupId:self.groupId
                  inCallUsers:inCallUserIds
                   completion:^(NSArray<NSString *> *_Nullable userIds) {
                     if (userIds && userIds.count > 0) {
                       // 检查总人数是否超过限制
                       NSInteger totalUsers = inCallUserIds.count + userIds.count;
                       if (totalUsers > kGroupCallMaxUsers) {
                         NEXKitBaseLogInfo(@"⚠️ 邀请用户后总人数 %ld 超过限制 %ld", (long)totalUsers,
                                           (long)kGroupCallMaxUsers);
                         dispatch_async(dispatch_get_main_queue(), ^{
                           [NECallKitUtil
                               makeToast:[NECallKitUtil
                                             localizableWithKey:@"ui_member_exceed_limit"]];
                         });
                         return;
                       }

                       NEXKitBaseLogInfo(@"🔄 邀请用户回调，获得 %ld 个用户，总人数: %ld",
                                         (long)userIds.count, (long)totalUsers);
                       GroupInviteParam *param = [[GroupInviteParam alloc] init];
                       param.callId = weakSelf.callId;
                       param.calleeList = userIds;
                       if (weakSelf.pushParam) {
                         param.pushParam = weakSelf.pushParam;
                         NEXKitBaseLogInfo(
                             @"groupInvite use pushParam - pushMode: %ld, pushContent: %@, "
                              @"payload: %@",
                             (long)weakSelf.pushParam.pushMode, weakSelf.pushParam.pushContent,
                             weakSelf.pushParam.payload);
                       }

                       [[NEGroupCallKit sharedInstance]
                           groupInvite:param
                            completion:^(NSError *_Nullable error,
                                         GroupInviteResult *_Nullable result) {
                              NEXKitBaseLogInfo(@"groupInvite : %@", error);
                              if (error != nil) {
                                [UIApplication.sharedApplication.keyWindow
                                    ne_makeToast:error.localizedDescription];
                                return;
                              }
                            }];

                     } else {
                       NEXKitBaseLogInfo(@"⚠️ 邀请用户回调，未获得用户");
                     }
                   }];
  }
}

#pragma mark - lazy init

- (UILabel *)timerLabel {
  if (nil == _timerLabel) {
    _timerLabel = [[UILabel alloc] init];
    _timerLabel.textColor = [UIColor whiteColor];
    _timerLabel.font = [UIFont systemFontOfSize:14.0];
    _timerLabel.textAlignment = NSTextAlignmentCenter;
  }
  return _timerLabel;
}

- (NEVideoOperationView *)operationView {
  if (!_operationView) {
    _operationView = [[NEVideoOperationView alloc] init];
    _operationView.layer.cornerRadius = 30;
    [_operationView.microPhone addTarget:self
                                  action:@selector(microPhoneClick:)
                        forControlEvents:UIControlEventTouchUpInside];
    [_operationView.cameraBtn addTarget:self
                                 action:@selector(cameraBtnClick:)
                       forControlEvents:UIControlEventTouchUpInside];
    [_operationView.cameraBtn setSelected:YES];
    [_operationView.hangupBtn addTarget:self
                                 action:@selector(hangupBtnClick:)
                       forControlEvents:UIControlEventTouchUpInside];
    [_operationView.speakerBtn addTarget:self
                                  action:@selector(operationSpeakerClick:)
                        forControlEvents:UIControlEventTouchUpInside];

    [_operationView setGroupStyle];
    _operationView.backgroundColor = [_operationView.backgroundColor colorWithAlphaComponent:0.7];
  }
  return _operationView;
}

- (NEExpandButton *)cameraBtn {
  if (!_cameraBtn) {
    _cameraBtn = [[NEExpandButton alloc] init];
    [_cameraBtn
        setImage:[UIImage imageNamed:@"group_camera"
                                          inBundle:[NSBundle bundleForClass:[NERtcCallUIKit class]]
                     compatibleWithTraitCollection:nil]
        forState:UIControlStateNormal];
    [_cameraBtn addTarget:self
                   action:@selector(changeCameraFrontOrBack)
         forControlEvents:UIControlEventTouchUpInside];
  }
  return _cameraBtn;
}

- (NEExpandButton *)inviteBtn {
  if (!_inviteBtn) {
    _inviteBtn = [[NEExpandButton alloc] init];
    [_inviteBtn
        setImage:[UIImage imageNamed:@"group_add"
                                          inBundle:[NSBundle bundleForClass:[NERtcCallUIKit class]]
                     compatibleWithTraitCollection:nil]
        forState:UIControlStateNormal];
    [_inviteBtn addTarget:self
                   action:@selector(inviteUsers)
         forControlEvents:UIControlEventTouchUpInside];
  }
  return _inviteBtn;
}

#pragma mark group call delegate

- (void)onGroupHangupWithReason:(NSString *)reason {
  NEXKitBaseLogInfo(@"Group controller onGroupHangupWithReason %@", reason);
  if ([reason isEqualToString:kReasonPeerAccept]) {
    [UIApplication.sharedApplication.keyWindow ne_makeToast:@"其他端已接听"];
  }
  [self didBack];
}

- (void)onGroupUserDidChange:(NSArray<GroupCallMember *> *)members {
  NEXKitBaseLogInfo(@"onGroupUserDidChange member count %ld", [members count]);
  [self syncCalledUIAfterExternalGroupAcceptWithMembers:members];
  __weak typeof(self) weakSelf = self;
  NSMutableArray *filters = [[NSMutableArray alloc] init];
  NSMutableSet<NSString *> *hangupAccids = [[NSMutableSet alloc] init];
  for (GroupCallMember *member in members) {
    NEXKitBaseLogInfo(@"memmber state : %lu member video : %d", member.state, member.isOpenVideo);
    BOOL isBusy = member.imAccid.length > 0 && member.state == GroupMemberStateHangup &&
                  [member.action isEqualToString:kActionReject] &&
                  [member.reason isEqualToString:kReasonBusy];
    if (isBusy) {
      if (![self.busyMemberAccids containsObject:member.imAccid]) {
        [self.busyMemberAccids addObject:member.imAccid];
        dispatch_async(dispatch_get_main_queue(), ^{
          [weakSelf.view ne_makeToast:[NECallKitUtil localizableWithKey:@"remote_busy"]];
        });
      }
    } else if (member.imAccid.length > 0) {
      [self.busyMemberAccids removeObject:member.imAccid];
    }
    if (member.state != GroupMemberStateHangup) {
      [filters addObject:member];
    } else if (member.imAccid.length > 0) {
      [hangupAccids addObject:member.imAccid];
    }
  }

  // 判断通话已经接通，如果有的话就停止铃声
  for (GroupCallMember *member in members) {
    if (member.state == GroupMemberStateAccept) {
      [self stopCurrentPlaying];
      break;
    }
  }

  [[NEDataManager shareInstance]
      fetchUserWithMembers:filters
                completion:^(NSError *_Nullable error, NSArray<NEGroupUser *> *_Nonnull users) {
                  for (NEGroupUser *user in users) {
                    if ([user.imAccid
                            isEqualToString:[NIMSDK.sharedSDK.v2LoginService getLoginUser]]) {
                      user.isShowLocalVideo = !self.operationView.cameraBtn.isSelected;
                      user.isOpenVideo = !self.operationView.cameraBtn.isSelected;
                    }
                  }
                  [weakSelf.datas removeAllObjects];
                  [weakSelf.datas addObjectsFromArray:users];
                  [weakSelf refreshCollection];
                  if (weakSelf.isCalled && weakSelf.calledController != nil) {
                    [weakSelf applyCalledUsers:users
                                  hangupAccids:hangupAccids
                          preferredCallerAccid:nil
                                    replaceAll:NO];
                  }
                }];
}

- (void)onGroupEndCallWithReason:(NSInteger)reason
                         message:(NSString *)message
                          callId:(NSString *)callId {
  NEXKitBaseLogInfo(
      @"controller onGroupEndCallWithReason :%ld  parameter call id : %@ message : %@",
      (long)reason, callId, message);
  if ([self.callId isEqualToString:callId]) {
    [self didBack];
  }
}

- (void)onGroupRemoteUserOpenVideo:(uint64_t)uid withOpen:(BOOL)isOpen {
  NEXKitBaseLogInfo(@"controller onGroupRemoteUserOpenVideo %lld  open : %d", uid, isOpen);
  for (NEGroupUser *user in self.datas) {
    NEXKitBaseLogInfo(@"remote video mute change uid : %lld", user.uid);
    if (user.uid == uid) {
      NEXKitBaseLogInfo(@"onGroupRemoteUserOpenVideo : %lld open: %d", uid, isOpen);
      user.isOpenVideo = isOpen;
      [self refreshCollection];
      return;
    }
  }
}

- (void)onGroupRtcJoinSuccess:(NEGroupRtcInfo *)info {
  NEXKitBaseLogInfo(@"onGroupRtcJoinSuccess callId=%@ cid=%llu selfRtcUid=%llu", info.callId,
                    info.cid, info.selfRtcUid);
  NEGroupRtcInfo *current = [[NEGroupCallKit sharedInstance] currentGroupRtcInfo];
  if (current == nil) {
    NEXKitBaseLogInfo(@"currentGroupRtcInfo null");
  } else {
    NEXKitBaseLogInfo(@"currentGroupRtcInfo callId=%@ cid=%llu selfRtcUid=%llu", current.callId,
                      current.cid, current.selfRtcUid);
  }
}

- (void)onGroupError:(NSError *)error {
}

- (void)didBack {
  [self stopCurrentPlaying];
  [self.busyMemberAccids removeAllObjects];
  [[NEGroupCallKit sharedInstance] removeDelegate:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [[NSNotificationCenter defaultCenter] postNotificationName:kGroupCallKitDismissNoti object:nil];

  NEXKitBaseLogInfo(@"didback : %@", self.presentedViewController);
  if (self.presentedViewController != nil) {
    NEXKitBaseLogInfo(@"didback NEGroupContactsController");
    [self dismissViewControllerAnimated:YES completion:nil];
  }
  [self dismissViewControllerAnimated:YES completion:nil];
}

@end

// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import "NECallLayoutContext.h"
#import "NECustomButton.h"
#import "NEVideoOperationView.h"
#import "NECallActionMenu.h"
#import "../GroupCall/NEGroupCallFlowLayout.h"

NS_ASSUME_NONNULL_BEGIN

@interface NEGroupCallFlowLayout (NECallAdaptiveLayout)
- (void)ne_updateGroupLayoutEnvironment:(NECallLayoutEnvironment)environment;
@end

@interface NEVideoOperationView (NECallAdaptiveLayout)
- (void)ne_updateLayoutWithEnvironment:(NECallLayoutEnvironment)environment legacyScale:(CGFloat)scale;
- (UIButton *)ne_moreButton;
- (void)ne_setSupplementaryMenuItems:(NSArray<NECallActionMenuItem *> *)items durationLabel:(nullable UILabel *)durationLabel;
- (void)ne_setGroupControlsWithCameraButton:(nullable UIButton *)camera inviteButton:(nullable UIButton *)invite;
- (void)ne_restoreGroupControls;
- (void)ne_setGroupWaitingPresentation:(BOOL)waiting;
@end

@interface NECustomButton (NECallAdaptiveLayout)
- (void)ne_setIconOnlyPresentation:(BOOL)iconOnly;
@end

NS_ASSUME_NONNULL_END

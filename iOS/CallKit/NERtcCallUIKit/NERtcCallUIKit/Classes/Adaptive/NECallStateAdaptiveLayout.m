// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import "NECallStateAdaptiveLayout.h"
#import "NECallAdaptiveControls.h"
#import "NECalledViewController.h"
#import "NEAudioCallingController.h"
#import "NEVideoCallingController.h"
#import "NEVideoInCallController.h"
#import <SDWebImage/UIImageView+WebCache.h>
#import <objc/runtime.h>

@interface NECallStateLayoutStorage : NSObject
@property(nonatomic, strong) NSMapTable<UIView *, NECallViewPlacement *> *placements;
@property(nonatomic, strong) NSMapTable<UILabel *, NSDictionary *> *textStyles;
@property(nonatomic, strong) NSMutableArray<UIView *> *addedHeaderViews;
@property(nonatomic, strong) NSMapTable<UIView *, NSNumber *> *avatarRadii;
@property(nonatomic, copy) NSString *avatarURL;
@end

@implementation NECallStateLayoutStorage
- (instancetype)init {
  if ((self = [super init])) {
    _placements = [NSMapTable weakToStrongObjectsMapTable];
    _textStyles = [NSMapTable weakToStrongObjectsMapTable];
    _addedHeaderViews = [NSMutableArray array];
    _avatarRadii = [NSMapTable weakToStrongObjectsMapTable];
  }
  return self;
}
- (void)placeView:(UIView *)view frame:(CGRect)frame {
  [self placeView:view frame:frame availableFrame:CGRectNull];
}
- (void)placeView:(UIView *)view frame:(CGRect)frame availableFrame:(CGRect)availableFrame {
  frame = [NECallLayoutContext interactiveFrame:frame forView:view.superview availableFrame:availableFrame];
  NECallViewPlacement *placement = [self.placements objectForKey:view];
  if (!placement) {
    placement = [[NECallViewPlacement alloc] initWithView:view];
    [self.placements setObject:placement forKey:view];
  }
  [placement applyFrame:frame];
}
- (void)styleLabel:(UILabel *)label size:(CGFloat)size {
  if (![self.textStyles objectForKey:label]) {
    [self.textStyles setObject:@{@"font": label.font, @"alignment": @(label.textAlignment)} forKey:label];
  }
  label.font = [UIFont systemFontOfSize:size weight:size >= 18 ? UIFontWeightMedium : UIFontWeightRegular];
  label.textAlignment = NSTextAlignmentLeft;
}
- (void)restore {
  for (UIView *view in self.placements.keyEnumerator) {
    if ([view isKindOfClass:NECustomButton.class]) [(NECustomButton *)view ne_setIconOnlyPresentation:NO];
  }
  for (NECallViewPlacement *placement in self.placements.objectEnumerator) [placement restore];
  for (UILabel *label in self.textStyles.keyEnumerator) {
    NSDictionary *style = [self.textStyles objectForKey:label];
    label.font = style[@"font"];
    label.textAlignment = [style[@"alignment"] integerValue];
  }
  for (UIView *view in self.addedHeaderViews) [view removeFromSuperview];
  for (UIView *view in self.avatarRadii.keyEnumerator) view.layer.cornerRadius = [[self.avatarRadii objectForKey:view] doubleValue];
  [self.avatarRadii removeAllObjects];
  [self.addedHeaderViews removeAllObjects];
  [self.placements removeAllObjects];
  [self.textStyles removeAllObjects];
}
@end

@implementation NECallUIStateController (NECallAdaptiveLayout)
- (void)ne_updateAdaptiveLayout {
  NECallLayoutEnvironment environment = [NECallLayoutContext environmentForView:self.view];
  NECallStateLayoutStorage *storage = objc_getAssociatedObject(self, @selector(ne_updateAdaptiveLayout));
  if (!environment.usesSideControls) {
    [storage restore];
    return;
  }
  BOOL calling = [self isKindOfClass:NEVideoCallingController.class] ||
                 [self isKindOfClass:NEAudioCallingController.class];
  BOOL called = [self isKindOfClass:NECalledViewController.class];
  BOOL inCall = [self isKindOfClass:NEVideoInCallController.class];
  if (inCall) {
    [storage restore];
    return;
  }
  if (!calling && !called) return;
  CGRect safe = NECallOverlayFrame(environment);
  if (CGRectIsEmpty(safe)) return;
  if (!storage) {
    storage = [[NECallStateLayoutStorage alloc] init];
    objc_setAssociatedObject(self, @selector(ne_updateAdaptiveLayout), storage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  BOOL audioCalling = [self isKindOfClass:NEAudioCallingController.class];
  UIImageView *avatar = (called || audioCalling) ? self.remoteBigAvatorView : self.remoteAvatorView;
  UILabel *title = (called || audioCalling) ? self.centerTitleLabel : self.titleLabel;
  UILabel *subtitle = (called || audioCalling) ? self.centerSubtitleLabel : self.subTitleLabel;
  CGRect avatarFrame = CGRectMake(CGRectGetMinX(safe) + 24, CGRectGetMinY(safe) + 18, 60, 60);
  [storage placeView:avatar frame:avatarFrame];
  if (![storage.avatarRadii objectForKey:avatar]) [storage.avatarRadii setObject:@(avatar.layer.cornerRadius) forKey:avatar];
  avatar.layer.cornerRadius = 30;
  CGRect placedAvatar = avatar.frame;
  CGFloat titleX = CGRectGetMaxX(placedAvatar) + 8;
  CGFloat maxRowWidth = MAX(0, CGRectGetMaxX(safe) - titleX - 24);
  [storage styleLabel:title size:inCall ? 24 : 18];
  CGRect titleRow = CGRectMake(titleX, placedAvatar.origin.y + (inCall ? 13 : 6.5), maxRowWidth, inCall ? 34 : 25);
  CGRect titleSafeRow = [NECallLayoutContext interactiveFrame:titleRow forView:self.view availableFrame:titleRow];
  CGFloat fitTitleWidth = ceil([title sizeThatFits:CGSizeMake(titleSafeRow.size.width, CGFLOAT_MAX)].width);
  CGFloat titleWidth = fitTitleWidth > 0 ? MIN(titleSafeRow.size.width, fitTitleWidth) : titleSafeRow.size.width;
  CGRect titleFrame = CGRectMake(titleSafeRow.origin.x, titleSafeRow.origin.y, titleWidth, titleSafeRow.size.height);
  [storage placeView:title frame:titleFrame availableFrame:titleSafeRow];
  if (!inCall) {
    [storage styleLabel:subtitle size:14];
    CGRect subtitleRow = CGRectMake(titleX, placedAvatar.origin.y + 33.5, maxRowWidth, 20);
    CGRect subtitleSafeRow = [NECallLayoutContext interactiveFrame:subtitleRow forView:self.view availableFrame:subtitleRow];
    CGFloat fitSubWidth = ceil([subtitle sizeThatFits:CGSizeMake(subtitleSafeRow.size.width, CGFLOAT_MAX)].width);
    CGFloat subtitleWidth = fitSubWidth > 0 ? MIN(subtitleSafeRow.size.width, fitSubWidth) : subtitleSafeRow.size.width;
    CGRect subtitleFrame = CGRectMake(subtitleSafeRow.origin.x, subtitleSafeRow.origin.y, subtitleWidth, subtitleSafeRow.size.height);
    [storage placeView:subtitle frame:subtitleFrame availableFrame:subtitleSafeRow];
  }
  // 待接听阶段保留原控制器的居中按钮约束和文字；接通后由操作栏应用侧列布局。
}
@end

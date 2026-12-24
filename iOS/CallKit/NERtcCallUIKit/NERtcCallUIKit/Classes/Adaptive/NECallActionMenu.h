// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// An alternative presentation of an existing button's action and enabled state.
@interface NECallActionMenuItem : NSObject
@property(nonatomic, weak, readonly) UIButton *button;
@property(nonatomic, copy, readonly) NSString *title;
- (instancetype)initWithButton:(UIButton *)button title:(NSString *)title;
@end

@interface NECallActionMenu : NSObject
@property(nonatomic, copy) NSArray<NECallActionMenuItem *> *items;
@property(nonatomic, weak, nullable) UILabel *durationLabel;
@property(nonatomic, weak, nullable) UIView *floatingContainerView;
/// Duo 侧栏使用设计稿中的浮层菜单；普通 iPhone 继续使用系统 ActionSheet。
@property(nonatomic, assign) BOOL floatingPresentation;
- (instancetype)initWithButton:(UIButton *)button bundle:(NSBundle *)bundle;
- (void)updateFloatingMenuLayout;
@end

NS_ASSUME_NONNULL_END

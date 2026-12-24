// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NENavCustomView.h"

@implementation NENavCustomView
- (instancetype)initWithFrame:(CGRect)frame {
  self = [super initWithFrame:frame];
  if (self) {
    [self initUI];
  }
  return self;
}
- (void)initUI {
  // 背景图由首页根视图铺满，导航栏保持透明，避免状态栏和导航栏之间出现黑色断层。
  self.backgroundColor = [UIColor clearColor];
  UIView *bgView = [[UIView alloc] init];
  [self addSubview:bgView];
  [bgView mas_makeConstraints:^(MASConstraintMaker *make) {
    make.edges.mas_equalTo(UIEdgeInsetsZero);
  }];
  UIImageView *imageView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"云信Logo"]];
  [bgView addSubview:imageView];
  [imageView mas_makeConstraints:^(MASConstraintMaker *make) {
    make.left.mas_equalTo(20);
    make.centerY.mas_equalTo(0);
  }];

  UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
  [button setImage:[UIImage imageNamed:@"account_circle"] forState:UIControlStateNormal];
  [bgView addSubview:button];
  [button mas_makeConstraints:^(MASConstraintMaker *make) {
    make.right.mas_equalTo(-20);
    make.top.bottom.mas_equalTo(0);
    make.width.mas_equalTo(44);
  }];
  self.userButton = button;

  UIButton *settingButton = [UIButton buttonWithType:UIButtonTypeCustom];
  [settingButton setImage:[UIImage imageNamed:@"setting"] forState:UIControlStateNormal];
  [bgView addSubview:settingButton];
  [settingButton mas_makeConstraints:^(MASConstraintMaker *make) {
    make.right.equalTo(button.mas_left);
    make.top.bottom.mas_equalTo(0);
    make.width.mas_equalTo(44);
  }];
  self.settingButton = settingButton;
}

@end

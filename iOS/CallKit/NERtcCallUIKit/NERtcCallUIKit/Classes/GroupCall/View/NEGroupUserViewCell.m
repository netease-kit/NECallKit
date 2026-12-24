// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEGroupUserViewCell.h"
#import <Masonry/Masonry.h>
#import <SDWebImage/SDWebImage.h>
#import "NERtcCallUIKit.h"

@interface NEGroupUserViewCell ()

@property(nonatomic, strong) UIImageView *userHeader;

@end

@implementation NEGroupUserViewCell

- (instancetype)initWithFrame:(CGRect)frame {
  self = [super initWithFrame:frame];
  if (self) {
    [self setupUI];
  }
  return self;
}

- (void)setupUI {
  self.userHeader = [[UIImageView alloc] init];
  [self addSubview:self.userHeader];
  self.userHeader.clipsToBounds = YES;
  self.userHeader.layer.cornerRadius = 2.0;
  [self.userHeader mas_makeConstraints:^(MASConstraintMaker *make) {
    make.center.equalTo(self);
    make.width.height.mas_equalTo(self);
  }];
}

- (void)configureWithUser:(NEGroupUser *)user {
  UIImage *placeholder = [UIImage imageNamed:@"avator"
                                    inBundle:[NSBundle bundleForClass:[NERtcCallUIKit class]]
               compatibleWithTraitCollection:nil];
  NSURL *avatarURL = user.avatar.length > 0 ? [NSURL URLWithString:user.avatar] : nil;
  [self.userHeader sd_setImageWithURL:avatarURL placeholderImage:placeholder];
}

@end

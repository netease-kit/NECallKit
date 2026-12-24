// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NECallRenderConfig.h"

@implementation NECallRenderConfig

- (instancetype)init {
  self = [super init];
  if (self) {
    _nativeRenderMode = @"full";
    _showAvatar = YES;
    _showBackground = YES;
    _showNickname = YES;
    _showCallTips = YES;
    _showCameraOffTips = YES;
  }
  return self;
}

@end

@implementation NECallRenderConfigHolder

static NECallRenderConfig *_currentConfig = nil;

+ (void)updateConfig:(nullable NECallRenderConfig *)config {
  _currentConfig = config;
}

+ (nullable NECallRenderConfig *)config {
  return _currentConfig;
}

+ (void)reset {
  _currentConfig = nil;
}

@end

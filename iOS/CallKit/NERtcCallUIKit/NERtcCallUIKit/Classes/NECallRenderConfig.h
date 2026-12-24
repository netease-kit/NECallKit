// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// UTS / 桥接层专用的 Native CallKitUI 渲染配置。
///
/// 该类型只由 `NECallKitBridge` 写入，布局通过 `NECallRenderConfigHolder` 读取；
/// 不进入公开的 `NECallUIKitConfig` / `NECallUIConfig`。
/// 后续新增字段先加在这里，稳定后再评估是否提升到 `NECallUIConfig`。
@interface NECallRenderConfig : NSObject

/// 渲染模式。默认 "full"。
/// - "full"：保留 Native 完整界面
/// - "mediaOnly"：只保留媒体承载区域
/// 非法值按 "full" 处理，具体显隐由下方布尔字段决定。
@property(nonatomic, copy) NSString *nativeRenderMode;

/// 是否显示 Native 头像（含默认头像与文字头像），默认 YES。
@property(nonatomic, assign) BOOL showAvatar;

/// 是否显示头像虚化背景与压暗遮罩，默认 YES。
@property(nonatomic, assign) BOOL showBackground;

/// 是否显示昵称与账号兜底文案，默认 YES。
@property(nonatomic, assign) BOOL showNickname;

/// 是否显示“正在呼叫”“等待接听”等状态提示，默认 YES。
@property(nonatomic, assign) BOOL showCallTips;

/// 是否显示本端/对端关闭摄像头提示，默认 YES。
@property(nonatomic, assign) BOOL showCameraOffTips;

@end

/// 保存桥接层下发的 `NECallRenderConfig`，供 CallKitUI 布局读取。
@interface NECallRenderConfigHolder : NSObject

/// 写入配置。传 nil 表示清除，布局回到默认行为。
+ (void)updateConfig:(nullable NECallRenderConfig *)config;

/// 读取当前配置，未写入时为 nil。
+ (nullable NECallRenderConfig *)config;

/// 清除配置。
+ (void)reset;

@end

NS_ASSUME_NONNULL_END

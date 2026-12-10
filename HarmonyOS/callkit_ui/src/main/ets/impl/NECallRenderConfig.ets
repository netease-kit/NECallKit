// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

/**
 * UTS / 桥接层专用的 Native CallKitUI 渲染配置。
 *
 * 该类型只由 `NECallKitBridge` 写入，布局通过 `NECallRenderConfigHolder` 读取；
 * 不进入公开的 `NECallUIConfig`。
 * 后续新增字段先加在这里，稳定后再评估是否提升到 `NECallUIConfig`。
 */
export interface NECallRenderConfig {
  /**
   * 渲染模式。默认 'full'。
   * - 'full'：保留 Native 完整界面
   * - 'mediaOnly'：只保留媒体承载区域
   * 非法值按 'full' 处理，具体显隐由下方布尔字段决定。
   */
  nativeRenderMode?: string;

  /** 是否显示 Native 头像，默认 true。 */
  showAvatar?: boolean;

  /** 是否显示头像虚化背景与压暗遮罩，默认 true。 */
  showBackground?: boolean;

  /** 是否显示昵称，默认 true。 */
  showNickname?: boolean;

  /** 是否显示呼叫状态提示，默认 true。 */
  showCallTips?: boolean;

  /** 是否显示关闭摄像头提示，默认 true。 */
  showCameraOffTips?: boolean;
}

/**
 * 保存桥接层下发的 [NECallRenderConfig]，供 CallKitUI 布局读取。
 */
export class NECallRenderConfigHolder {
  private static _config: NECallRenderConfig | null = null;

  /** 写入配置。传 null 表示清除，布局回到默认行为。 */
  static update(config: NECallRenderConfig | null): void {
    NECallRenderConfigHolder._config = config;
  }

  /** 读取当前配置，未写入时为 null。 */
  static get(): NECallRenderConfig | null {
    return NECallRenderConfigHolder._config;
  }

  /** 清除配置。 */
  static reset(): void {
    NECallRenderConfigHolder._config = null;
  }
}

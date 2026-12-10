// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

/**
 * 来电 UI 配置接口
 */
export interface NECallUIConfig {
  /**
   * 是否开启通话中悬浮窗入口。默认 false。
   * 视频通话进入 PiP，音频通话进入普通 SubWindow。
   */
  enableFloatingWindow?: boolean;

  /**
   * 是否开启通话页退后台自动进入小窗。默认 false。
   * 仅在 enableFloatingWindow 为 true 时生效。
   */
  enableFloatingWindowOutOfApp?: boolean;

  /**
   * 音频 SubWindow 小窗页面路由。默认 pages/AudioFloatWindowPage。
   * 外部宿主启用音频小窗时，需要在 main_pages.json 注册该页面，或通过此字段指定自定义页面。
   */
  audioFloatWindowPage?: string;

  /**
   * 是否开启来电横幅模式。默认 false。
   * 使用 SubWindow 覆盖层实现横幅展示。
   */
  enableIncomingBanner?: boolean;

  /**
   * 是否显示通话流程相关 toast 提示。默认 true。
   */
  enableCallToast?: boolean;

}

export interface NECallUIIncomingBackgroundResourceSource {
  type: 'resource';
  resource: Resource;
}

export interface NECallUIIncomingBackgroundUrlSource {
  type: 'url';
  url: string;
}

export type NECallUIIncomingBackgroundSource =
  NECallUIIncomingBackgroundResourceSource | NECallUIIncomingBackgroundUrlSource;

export interface NECallUIDynamicConfig {
  /**
   * 接收方来电响铃/待接听页面自定义背景图。
   * undefined 表示恢复默认头像虚化背景。
   */
  incomingCallBackground?: NECallUIIncomingBackgroundSource;
}

// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { common } from '@kit.AbilityKit';
import { NECallSwitchState, NECallType } from '@yunxin/callkit';

export enum NECallPresentationMode {
  NATIVE = 'native',
  HOST_MANAGED = 'hostManaged',
}

export interface NECallKitBridgeInitOptions {
  context: common.UIAbilityContext;
  appKey: string;
  frameWork?: string;
  channel?: string;
  currentUserRtcUid?: number;
  presentationMode?: NECallPresentationMode;
}

export interface NEHangupParam {
  channelId?: string;
  extraString?: string;
}

export interface NESwitchParam {
  callType: NECallType;
  state: NECallSwitchState;
}

export interface NEFloatWindowObserver {
  tapFloatWindow(): void;
  tapIncomingBanner?(action: string): void;
}

export type NECallKitSuccessCallback<T> = (data?: T) => void;
export type NECallKitFailCallback = (code: number, message: string) => void;

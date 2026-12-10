// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { UIContext } from '@kit.ArkUI';

export class NECallPresentationState {
  playRingtone: boolean = false;
  openCallingPage: boolean = false;
  stopRingtone: boolean = false;
  closeCallingPage: boolean = false;
  uiContext?: UIContext;

  static incoming(openCallingPage: boolean): NECallPresentationState {
    const state = new NECallPresentationState();
    state.playRingtone = true;
    state.openCallingPage = openCallingPage;
    return state;
  }

  static outgoing(playRingtone: boolean = true): NECallPresentationState {
    const state = new NECallPresentationState();
    state.playRingtone = playRingtone;
    state.openCallingPage = true;
    return state;
  }

  static connected(): NECallPresentationState {
    const state = new NECallPresentationState();
    state.stopRingtone = true;
    return state;
  }

  static ended(closeCallingPage: boolean, stopRingtone: boolean = true): NECallPresentationState {
    const state = new NECallPresentationState();
    state.stopRingtone = stopRingtone;
    state.closeCallingPage = closeCallingPage;
    return state;
  }
}

export interface INECallPresenter {
  onIncoming(state: NECallPresentationState): Promise<void>;
  onOutgoing(state: NECallPresentationState): Promise<void>;
  onConnected(state: NECallPresentationState): Promise<void>;
  onEnded(state: NECallPresentationState): Promise<void>;
  reset(): void;
}

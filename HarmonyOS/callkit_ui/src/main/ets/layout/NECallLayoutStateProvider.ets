// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { NECallEngineStatus, NECallType } from '@yunxin/callkit';
import { NECallRole, NECallStatus } from '../CallDefine';
import {
  refreshCallLayoutVideoViewsEvent,
  refreshVideoViewsEvent,
  setStateEvent
} from '../data/Constants';
import { NEEventNotify } from '../event/EventNotify';
import { CallState } from '../impl/CallState';
import { callStateCleanedEvent } from '../impl/CallStateLifecycleEvents';

export type NECallLayoutStateObserver = (forceRender?: boolean) => void;

export class NECallLayoutSnapshot {
  callType: NECallType = NECallType.AUDIO;
  callStatus: NECallEngineStatus = NECallEngineStatus.STATE_IDLE;
  localVideoAvailable: boolean = false;
  remoteVideoAvailable: boolean = false;
  localUserId: string = '';
  localUserName: string = '';
  localAvatar: string = '';
  remoteUserId: string = '';
  remoteUserName: string = '';
  remoteAvatar: string = '';

  equals(other: NECallLayoutSnapshot): boolean {
    return this.callType === other.callType &&
      this.callStatus === other.callStatus &&
      this.localVideoAvailable === other.localVideoAvailable &&
      this.remoteVideoAvailable === other.remoteVideoAvailable &&
      this.localUserId === other.localUserId &&
      this.localUserName === other.localUserName &&
      this.localAvatar === other.localAvatar &&
      this.remoteUserId === other.remoteUserId &&
      this.remoteUserName === other.remoteUserName &&
      this.remoteAvatar === other.remoteAvatar;
  }
}

export interface INECallLayoutStateProvider {
  getSnapshot(): NECallLayoutSnapshot;
  addObserver(observer: NECallLayoutStateObserver): void;
  removeObserver(observer: NECallLayoutStateObserver): void;
}

export class NEDefaultCallLayoutStateProvider implements INECallLayoutStateProvider {
  private observers: Array<NECallLayoutStateObserver> = [];
  private listening: boolean = false;
  private readonly stateChangedCallback: () => void = () => {
    const observers = this.observers.slice();
    observers.forEach((observer: NECallLayoutStateObserver) => observer());
  };
  private readonly canvasRefreshCallback: () => void = () => {
    const observers = this.observers.slice();
    observers.forEach((observer: NECallLayoutStateObserver) => observer(true));
  };

  getSnapshot(): NECallLayoutSnapshot {
    const state = CallState.instance;
    const snapshot = new NECallLayoutSnapshot();
    const remote = state.remoteUserList.length > 0 ? state.remoteUserList[0] : state.caller;

    snapshot.callType = state.callType;
    snapshot.callStatus = this.selectCallStatus(state.selfUser.callStatus, state.selfUser.callRole);
    snapshot.localVideoAvailable = state.isCameraOpen;
    snapshot.remoteVideoAvailable = remote.videoAvailable;
    snapshot.localUserId = state.selfUser.id;
    snapshot.localUserName = state.selfUser.nickname || state.selfUser.id;
    snapshot.localAvatar = state.selfUser.avatar;
    snapshot.remoteUserId = remote.id;
    snapshot.remoteUserName = remote.nickname || remote.id;
    snapshot.remoteAvatar = remote.avatar;
    return snapshot;
  }

  addObserver(observer: NECallLayoutStateObserver): void {
    if (this.observers.indexOf(observer) >= 0) {
      return;
    }
    this.observers.push(observer);
    if (!this.listening) {
      const notify = NEEventNotify.getInstance();
      notify.register(setStateEvent, this.stateChangedCallback);
      notify.register(callStateCleanedEvent, this.stateChangedCallback);
      notify.register(refreshVideoViewsEvent, this.stateChangedCallback);
      notify.register(refreshCallLayoutVideoViewsEvent, this.canvasRefreshCallback);
      this.listening = true;
    }
  }

  removeObserver(observer: NECallLayoutStateObserver): void {
    const index = this.observers.indexOf(observer);
    if (index >= 0) {
      this.observers.splice(index, 1);
    }
    if (this.listening && this.observers.length === 0) {
      const notify = NEEventNotify.getInstance();
      notify.unregister(setStateEvent, this.stateChangedCallback);
      notify.unregister(callStateCleanedEvent, this.stateChangedCallback);
      notify.unregister(refreshVideoViewsEvent, this.stateChangedCallback);
      notify.unregister(refreshCallLayoutVideoViewsEvent, this.canvasRefreshCallback);
      this.listening = false;
    }
  }

  private selectCallStatus(status: NECallStatus, role: NECallRole): NECallEngineStatus {
    if (status === NECallStatus.ACCEPT) {
      return NECallEngineStatus.STATE_DIALOG;
    }
    if (status === NECallStatus.WAITING) {
      return role === NECallRole.CALLED
        ? NECallEngineStatus.STATE_INVITED
        : NECallEngineStatus.STATE_CALL_OUT;
    }
    return NECallEngineStatus.STATE_IDLE;
  }
}

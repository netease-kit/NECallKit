// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { common } from '@kit.AbilityKit';
import { NECallEngine, NECallType, NERtcConstants } from '@yunxin/callkit';
import { NECallStatus } from '../CallDefine';
import { setStateEvent } from '../data/Constants';
import { NEEventNotify } from '../event/EventNotify';
import { CallState } from '../impl/CallState';
import { FloatWindowTrigger } from '../impl/FloatWindowTrigger';
import { CallUILog } from '../utils/CallUILog';
import { FloatWindowManager } from '../widget/FloatWindowManager';
import { PipManager } from '../widget/PipManager';
import {
  INECallFloatingRouteAdapter,
  NECallFloatingRestoreSource
} from './NECallFloatingRouteAdapter';

export enum NECallFloatingState {
  CLOSED = 'closed',
  IN_APP_FLOAT = 'inAppFloat',
  SYSTEM_PIP = 'systemPip',
  RESTORING = 'restoring'
}

export class NECallFloatingController {
  private static readonly _instance: NECallFloatingController = new NECallFloatingController();
  private static readonly _tag: string = 'NECallFloatingController';

  private readonly floatWindowManager: FloatWindowManager = FloatWindowManager.getInstance();
  private readonly pipManager: PipManager = PipManager.getInstance();
  private callId: string = '';
  private state: NECallFloatingState = NECallFloatingState.CLOSED;
  private routeAdapter: INECallFloatingRouteAdapter | null = null;
  private preferredRouteAdapter: INECallFloatingRouteAdapter | null = null;
  private context: common.Context | null = null;
  private callType: NECallType = NECallType.AUDIO;
  private trigger: FloatWindowTrigger | null = null;
  private isStarting: boolean = false;
  private didNotifyStarted: boolean = false;
  private remoteUserId: string = '';
  private groupCall: boolean = false;
  private isDisposing: boolean = false;
  private autoStartAllowed: boolean = false;
  private pendingStart: Promise<boolean> | null = null;
  private pendingPrepare: Promise<boolean> | null = null;
  private pendingCallTypeTransition: Promise<boolean> | null = null;
  private pendingBackgroundPipCallId: string = '';

  private constructor() {
  }

  static getInstance(): NECallFloatingController {
    return NECallFloatingController._instance;
  }

  async start(
    context: common.Context,
    callId: string,
    callType: NECallType,
    trigger: FloatWindowTrigger,
    routeAdapter: INECallFloatingRouteAdapter
  ): Promise<boolean> {
    if (callId.length === 0 || this.isStarting || this.isDisposing) {
      return false;
    }
    if (this.callId.length > 0 && this.callId !== callId) {
      return false;
    }
    if (this.isVisible()) {
      return this.callId === callId;
    }

    this.captureCallContext(context, callId, callType, trigger, routeAdapter);
    this.bindResourceCallbacks(callId);
    this.isStarting = true;
    this.didNotifyStarted = false;
    const audioFloatWindowContentLoader = this.routeAdapter?.loadAudioFloatWindowContent;
    const pendingStart = callType === NECallType.VIDEO
      ? this.pipManager.startPip(context, trigger, this.autoStartAllowed)
      : this.floatWindowManager.showFloatWindow(context, trigger, audioFloatWindowContentLoader);
    this.pendingStart = pendingStart;
    let success: boolean = false;
    try {
      success = await pendingStart;
    } finally {
      if (this.pendingStart === pendingStart) {
        this.pendingStart = null;
      }
      this.isStarting = false;
    }

    if (this.isDisposing || this.callId !== callId) {
      return false;
    }
    if (!success) {
      this.setState(NECallFloatingState.CLOSED, 'startFailed');
      return false;
    }
    this.markStarted(callType === NECallType.VIDEO
      ? NECallFloatingState.SYSTEM_PIP
      : NECallFloatingState.IN_APP_FLOAT);
    return true;
  }

  async prepareAutoPip(
    context: common.Context,
    callId: string,
    routeAdapter: INECallFloatingRouteAdapter
  ): Promise<boolean> {
    if (callId.length === 0 || (this.callId.length > 0 && this.callId !== callId)) {
      return false;
    }
    this.autoStartAllowed = true;
    this.captureCallContext(context, callId, NECallType.VIDEO, FloatWindowTrigger.BACKGROUND, routeAdapter);
    this.bindResourceCallbacks(callId);
    return this.preparePipController(context, callId, true);
  }

  handleAppEnterBackground(
    callId: string,
    enableFloatingWindow: boolean,
    enableFloatingWindowOutOfApp: boolean,
    connected: boolean,
    callType: NECallType
  ): void {
    if (!enableFloatingWindowOutOfApp) {
      this.pendingBackgroundPipCallId = '';
      this.setAutoStartEnabled(false);
      return;
    }
    if (this.callId !== callId || !enableFloatingWindow || !connected || callType !== NECallType.VIDEO) {
      return;
    }
    if ((this.state === NECallFloatingState.SYSTEM_PIP ||
      this.state === NECallFloatingState.IN_APP_FLOAT) &&
      this.trigger === FloatWindowTrigger.MANUAL) {
      return;
    }
    if (!this.pipManager.isPipPrepared()) {
      return;
    }
    this.trigger = FloatWindowTrigger.BACKGROUND;
    this.pendingBackgroundPipCallId = callId;
    this.setAutoStartEnabled(true);
    this.startBackgroundPipIfNeeded(callId);
  }

  handleAppEnterForeground(): void {
    this.pendingBackgroundPipCallId = '';
  }

  async stopFloatWindow(): Promise<void> {
    await this.floatWindowManager.hideFloatWindow('bridge_stop');
    const shouldRestoreSystemPip = this.state === NECallFloatingState.SYSTEM_PIP &&
      this.trigger === FloatWindowTrigger.MANUAL;
    await this.pipManager.stopPip('bridge_stop');
    this.setState(NECallFloatingState.CLOSED, 'stopFloatWindow');
    if (shouldRestoreSystemPip) {
      this.routeAdapter?.onRestoreRequested(this.callId, NECallFloatingRestoreSource.SYSTEM_PIP);
      this.routeAdapter?.onRestoreCompleted(this.callId, NECallFloatingRestoreSource.SYSTEM_PIP);
    }
  }

  async disposeForCallEnd(callId: string): Promise<void> {
    if (this.callId !== callId) {
      return;
    }
    if (this.isDisposing) {
      return;
    }
    this.isDisposing = true;
    const pendingStart = this.pendingStart;
    const pendingPrepare = this.pendingPrepare;
    const pendingCallTypeTransition = this.pendingCallTypeTransition;
    await Promise.all([
      this.waitForPendingOperation(pendingStart),
      this.waitForPendingOperation(pendingPrepare),
      this.waitForPendingOperation(pendingCallTypeTransition)
    ]);
    await this.floatWindowManager.hideFloatWindow('call_end');
    await this.pipManager.stopPip('call_end');
    this.pipManager.release();
    this.clearVideoCanvas();
    this.setState(NECallFloatingState.CLOSED, 'callEnd');
    this.clearCallContext();
  }

  async handleCallTypeChanged(callId: string, callType: NECallType): Promise<void> {
    if (this.callId !== callId) {
      return;
    }
    if (this.state === NECallFloatingState.IN_APP_FLOAT && callType === NECallType.AUDIO) {
      return;
    }
    this.callType = callType;
    if (this.routeAdapter?.syncCallTypeWhileFloating === true &&
      ((this.state === NECallFloatingState.SYSTEM_PIP && callType === NECallType.AUDIO) ||
        (this.state === NECallFloatingState.IN_APP_FLOAT && callType === NECallType.VIDEO))) {
      const pendingTransition = this.transitionVisibleWindowCallType(callId, callType);
      this.pendingCallTypeTransition = pendingTransition;
      try {
        await pendingTransition;
      } finally {
        if (this.pendingCallTypeTransition === pendingTransition) {
          this.pendingCallTypeTransition = null;
        }
      }
      return;
    }
    if (callType === NECallType.AUDIO) {
      const shouldRestore = this.state === NECallFloatingState.SYSTEM_PIP &&
        this.trigger === FloatWindowTrigger.MANUAL;
      await this.pipManager.stopPip('call_type_audio');
      this.setState(NECallFloatingState.CLOSED, 'callTypeAudio');
      if (shouldRestore) {
        this.routeAdapter?.onRestoreRequested(callId, NECallFloatingRestoreSource.SYSTEM_PIP);
        this.routeAdapter?.onRestoreCompleted(callId, NECallFloatingRestoreSource.SYSTEM_PIP);
      }
      return;
    }
    if (callType === NECallType.VIDEO && this.context) {
      this.bindResourceCallbacks(callId);
      await this.preparePipController(this.context, callId, false);
    }
  }

  private async transitionVisibleWindowCallType(
    callId: string,
    callType: NECallType
  ): Promise<boolean> {
    const context = this.context;
    const trigger = this.trigger;
    const sourceState = this.state;
    if (!context || !trigger || this.isDisposing || this.callId !== callId) {
      return false;
    }
    CallUILog.info(NECallFloatingController._tag,
      `floating callType transition start callId=${callId} state=${sourceState} callType=${callType}`);

    if (sourceState === NECallFloatingState.SYSTEM_PIP && callType === NECallType.AUDIO) {
      await this.pipManager.stopPip('call_type_audio_transition');
      if (this.isDisposing || this.callId !== callId || this.callType !== callType) {
        return false;
      }
      if (trigger === FloatWindowTrigger.BACKGROUND) {
        this.pipManager.release();
        this.setState(NECallFloatingState.CLOSED, 'backgroundCallTypeAudio');
        return true;
      }
      const success = await this.floatWindowManager.showFloatWindow(
        context,
        trigger,
        this.routeAdapter?.loadAudioFloatWindowContent
      );
      if (this.isDisposing || this.callId !== callId || this.callType !== callType) {
        return false;
      }
      if (success) {
        this.markStarted(NECallFloatingState.IN_APP_FLOAT);
        return true;
      }
      this.restoreAfterCallTypeTransitionFailure(
        callId,
        NECallFloatingRestoreSource.SYSTEM_PIP,
        'audioFloatStartFailed'
      );
      return false;
    }

    if (sourceState === NECallFloatingState.IN_APP_FLOAT && callType === NECallType.VIDEO) {
      await this.floatWindowManager.hideFloatWindow('call_type_video_transition');
      if (this.isDisposing || this.callId !== callId || this.callType !== callType) {
        return false;
      }
      this.bindResourceCallbacks(callId);
      const success = await this.pipManager.startPip(context, trigger, this.autoStartAllowed);
      if (this.isDisposing || this.callId !== callId || this.callType !== callType) {
        return false;
      }
      if (success) {
        this.markStarted(NECallFloatingState.SYSTEM_PIP);
        return true;
      }
      this.restoreAfterCallTypeTransitionFailure(
        callId,
        NECallFloatingRestoreSource.IN_APP_FLOAT,
        'videoPipStartFailed'
      );
      return false;
    }
    return false;
  }

  private restoreAfterCallTypeTransitionFailure(
    callId: string,
    source: NECallFloatingRestoreSource,
    reason: string
  ): void {
    if (this.isDisposing || this.callId !== callId) {
      return;
    }
    CallUILog.warn(NECallFloatingController._tag,
      `floating callType transition failed callId=${callId} reason=${reason}`);
    this.setState(NECallFloatingState.CLOSED, reason);
    this.routeAdapter?.onRestoreRequested(callId, source);
    this.routeAdapter?.onRestoreCompleted(callId, source);
  }

  setAudioFloatWindowContentPath(pagePath: string): void {
    this.floatWindowManager.setAudioFloatWindowContentPath(pagePath);
  }

  setPreferredRouteAdapter(routeAdapter: INECallFloatingRouteAdapter): void {
    this.preferredRouteAdapter = routeAdapter;
    if (this.callId.length > 0) {
      this.routeAdapter = routeAdapter;
    }
  }

  clearPreferredRouteAdapter(expectedAdapter: INECallFloatingRouteAdapter): void {
    if (this.preferredRouteAdapter !== expectedAdapter) {
      return;
    }
    this.preferredRouteAdapter = null;
    if (this.callId.length === 0 && this.routeAdapter === expectedAdapter) {
      this.routeAdapter = null;
    }
  }

  setAutoStartEnabled(
    enabled: boolean,
    expectedAdapter?: INECallFloatingRouteAdapter
  ): void {
    if (expectedAdapter !== undefined && this.routeAdapter !== expectedAdapter) {
      return;
    }
    if (!enabled) {
      this.pendingBackgroundPipCallId = '';
    }
    this.autoStartAllowed = enabled;
    this.pipManager.setAutoStartEnabled(enabled).then(() => {});
  }

  isPipPrepared(): boolean {
    return this.pipManager.isPipPrepared();
  }

  isVisible(): boolean {
    return this.floatWindowManager.isFloatWindowShowing() || this.pipManager.isPipRunning();
  }

  shouldKeepVideoCanvas(viewId: string): boolean {
    if (this.callId !== CallState.instance.callId) {
      return false;
    }
    if (this.state === NECallFloatingState.RESTORING) {
      return viewId.length === 0;
    }
    if (!this.pipManager.isPipRunning()) {
      return false;
    }
    return viewId.length === 0 || this.state === NECallFloatingState.SYSTEM_PIP;
  }

  private replayPendingBackgroundPipAfterRestore(callId: string): void {
    if (this.pendingBackgroundPipCallId !== callId) {
      return;
    }
    this.startBackgroundPipIfNeeded(callId);
  }

  private startBackgroundPipIfNeeded(callId: string): void {
    if (this.pendingBackgroundPipCallId !== callId) {
      return;
    }
    const context = this.context;
    const routeAdapter = this.routeAdapter;
    if (context === null ||
      routeAdapter === null ||
      this.isStarting ||
      this.isDisposing ||
      this.state !== NECallFloatingState.CLOSED ||
      this.callId !== callId ||
      CallState.instance.callId !== callId ||
      !this.autoStartAllowed ||
      CallState.instance.callType !== NECallType.VIDEO ||
      CallState.instance.selfUser.callStatus !== NECallStatus.ACCEPT ||
      !this.pipManager.isPipPrepared()) {
      return;
    }
    this.pendingBackgroundPipCallId = '';
    this.start(
      context,
      callId,
      NECallType.VIDEO,
      FloatWindowTrigger.BACKGROUND,
      routeAdapter
    ).then(() => {});
  }

  private captureCallContext(
    context: common.Context,
    callId: string,
    callType: NECallType,
    trigger: FloatWindowTrigger,
    routeAdapter: INECallFloatingRouteAdapter
  ): void {
    this.context = context;
    this.callId = callId;
    this.callType = callType;
    this.trigger = trigger;
    this.routeAdapter = this.preferredRouteAdapter ?? routeAdapter;
    this.remoteUserId = CallState.instance.remoteUserList.length > 0
      ? CallState.instance.remoteUserList[0].id
      : '';
    this.groupCall = CallState.instance.isGroupCall();
  }

  private bindResourceCallbacks(callId: string): void {
    this.floatWindowManager.setRestoreCallback(() => {
      this.restoreFromInAppFloat(callId).then(() => {});
    });
    this.pipManager.setRestoreCallback(() => {
      this.restoreFromPip(callId);
    });
    this.pipManager.setRestoreCompletedCallback(() => {
      if (this.callId === callId && this.state === NECallFloatingState.RESTORING) {
        this.setState(NECallFloatingState.CLOSED, 'pipRestored');
        this.routeAdapter?.onRestoreCompleted(callId, NECallFloatingRestoreSource.SYSTEM_PIP);
        this.replayPendingBackgroundPipAfterRestore(callId);
      }
    });
    this.pipManager.setStartedCallback(() => {
      if (this.callId === callId) {
        this.markStarted(NECallFloatingState.SYSTEM_PIP);
      }
    });
    this.pipManager.setStoppedCallback(() => {
      if (this.callId === callId) {
        this.setState(NECallFloatingState.CLOSED, 'systemPipStopped');
        this.routeAdapter?.onSystemPipStopped(callId);
      }
    });
  }

  private markStarted(state: NECallFloatingState): void {
    this.setState(state, 'started');
    if (!this.didNotifyStarted && this.routeAdapter && this.trigger) {
      this.didNotifyStarted = true;
      this.routeAdapter.onFloatingStarted(this.callId, this.trigger);
    }
  }

  private async restoreFromInAppFloat(callId: string): Promise<void> {
    if (this.callId !== callId) {
      return;
    }
    this.setState(NECallFloatingState.RESTORING, 'inAppRestore');
    await this.floatWindowManager.hideFloatWindow('restore');
    if (this.callId !== callId) {
      return;
    }
    this.setState(NECallFloatingState.CLOSED, 'inAppRestored');
    this.routeAdapter?.onRestoreRequested(callId, NECallFloatingRestoreSource.IN_APP_FLOAT);
    this.routeAdapter?.onRestoreCompleted(callId, NECallFloatingRestoreSource.IN_APP_FLOAT);
  }

  private restoreFromPip(callId: string): void {
    if (this.callId !== callId) {
      return;
    }
    this.setState(NECallFloatingState.RESTORING, 'pipRestore');
    this.routeAdapter?.onRestoreRequested(callId, NECallFloatingRestoreSource.SYSTEM_PIP);
  }

  private setState(state: NECallFloatingState, reason: string): void {
    this.state = state;
    const isOpen = state === NECallFloatingState.IN_APP_FLOAT || state === NECallFloatingState.SYSTEM_PIP;
    if (CallState.instance.isOpenFloatWindow !== isOpen) {
      CallState.instance.isOpenFloatWindow = isOpen;
      NEEventNotify.getInstance().notify(setStateEvent, {});
    }
    CallUILog.info(NECallFloatingController._tag,
      `floating state callId=${this.callId} state=${state} reason=${reason}`);
  }

  private clearVideoCanvas(): void {
    const canvas: NERtcConstants.NERtcVideoCanvas = { canvasId: '' };
    if (this.groupCall && this.remoteUserId.length > 0) {
      NECallEngine.getInstance().setupRemoteViewByUserId(canvas, this.remoteUserId);
    } else {
      NECallEngine.getInstance().setupRemoteView(canvas);
    }
  }

  private waitForPendingOperation(operation: Promise<boolean> | null): Promise<void> {
    if (operation === null) {
      return Promise.resolve();
    }
    return operation.then((): void => {}).catch((): void => {});
  }

  private async preparePipController(
    context: common.Context,
    callId: string,
    enableAutoStart: boolean
  ): Promise<boolean> {
    if (this.isDisposing || this.pendingPrepare !== null || this.callId !== callId) {
      return false;
    }
    const pendingPrepare = this.pipManager.init(context);
    this.pendingPrepare = pendingPrepare;
    let initialized: boolean = false;
    try {
      initialized = await pendingPrepare;
    } finally {
      if (this.pendingPrepare === pendingPrepare) {
        this.pendingPrepare = null;
      }
    }
    if (this.isDisposing || this.callId !== callId) {
      return false;
    }
    if (initialized) {
      const shouldEnableAutoStart = enableAutoStart && this.autoStartAllowed;
      await this.pipManager.setAutoStartEnabled(shouldEnableAutoStart);
    }
    return initialized;
  }

  private clearCallContext(): void {
    this.callId = '';
    this.context = null;
    this.callType = NECallType.AUDIO;
    this.trigger = null;
    this.routeAdapter = null;
    this.isStarting = false;
    this.didNotifyStarted = false;
    this.remoteUserId = '';
    this.groupCall = false;
    this.isDisposing = false;
    this.autoStartAllowed = false;
    this.pendingStart = null;
    this.pendingPrepare = null;
    this.pendingCallTypeTransition = null;
    this.pendingBackgroundPipCallId = '';
  }
}

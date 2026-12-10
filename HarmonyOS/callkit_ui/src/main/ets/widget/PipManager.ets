// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { BuilderNode, FrameNode, NodeController, PiPWindow, UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { NECallEngine, NECallType } from '@yunxin/callkit';
import { NERtcConstants, NERtcVideoView } from '@nertc/nertc_sdk';
import { NECallStatus } from '../CallDefine';
import { setStateEvent } from '../data/Constants';
import { NEEventNotify } from '../event/EventNotify';
import { CallState } from '../impl/CallState';
import { FloatWindowTrigger } from '../impl/FloatWindowTrigger';
import { CallUILog } from '../utils/CallUILog';

const TAG = 'PipManager';
const PIP_CANVAS_ID = 'callkit_pip_remote_canvas';

class PipUIParams {
  canvasId: string = PIP_CANVAS_ID;
  showAvatar: boolean = false;
  avatarUrl: string = '';
  onLoaded?: () => void;
  onDestroyed?: () => void;
}

@Builder
function pipVideoViewBuilder(params: PipUIParams) {
  Stack() {
    NERtcVideoView({
      canvasId: params.canvasId,
      onLoad: () => {
        const canvas: NERtcConstants.NERtcVideoCanvas = {
          canvasId: params.canvasId,
          scalingMode: NERtcConstants.NERtcVideoScalingMode.kNERtcVideoScaleCropFill
        };
        try {
          if (CallState.instance.isGroupCall() && CallState.instance.remoteUserList.length > 0) {
            NECallEngine.getInstance().setupRemoteViewByUserId(canvas, CallState.instance.remoteUserList[0].id);
          } else {
            NECallEngine.getInstance().setupRemoteView(canvas);
          }
          CallUILog.info(TAG, `pip remote view loaded canvasId=${params.canvasId}`);
          params.onLoaded?.();
        } catch (e) {
          CallUILog.error(TAG, `pip remote view load failed: ${String(e)}`);
        }
      },
      onDestroy: () => {
        CallUILog.info(TAG, `pip remote view destroyed canvasId=${params.canvasId}`);
        params.onDestroyed?.();
      }
    })
      .width('100%')
      .height('100%')

    if (params.showAvatar) {
      Column() {
        Image(params.avatarUrl.length > 0 ? params.avatarUrl : $r('app.media.ic_avatar_default'))
          .width(80)
          .height(80)
          .borderRadius(40)
          .objectFit(ImageFit.Cover)
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#1A1A1A')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
  }
  .width('100%')
  .height('100%')
}

class PipVideoNodeController extends NodeController {
  private videoViewNode: BuilderNode<[PipUIParams]> | null = null;
  private wrapBuilder: WrappedBuilder<[PipUIParams]> = wrapBuilder(pipVideoViewBuilder);
  private params: PipUIParams = new PipUIParams();
  private uiContext: UIContext | null = null;

  makeNode(uiContext: UIContext): FrameNode | null {
    this.uiContext = uiContext;
    this.videoViewNode = new BuilderNode(uiContext);
    this.videoViewNode.build(this.wrapBuilder, this.params);
    const frameNode = this.videoViewNode.getFrameNode();
    return frameNode !== undefined ? frameNode : null;
  }

  updateDisplay(showAvatar: boolean, avatarUrl: string, forceRebuild: boolean = false): void {
    if (this.params.showAvatar === showAvatar && this.params.avatarUrl === avatarUrl) {
      if (forceRebuild) {
        CallUILog.info(TAG, `pip remote view display unchanged but force rebuild showAvatar=${showAvatar}`);
        this.rebuildRemoteView('force_display');
        return;
      }
      CallUILog.info(TAG, `pip remote view display unchanged showAvatar=${showAvatar}`);
      return;
    }
    this.params.showAvatar = showAvatar;
    this.params.avatarUrl = avatarUrl;
    this.rebuildRemoteView('display');
  }

  setLifecycleCallbacks(onLoaded: () => void, onDestroyed: () => void): void {
    this.params.onLoaded = onLoaded;
    this.params.onDestroyed = onDestroyed;
  }

  rebuildRemoteView(reason: string): void {
    if (this.uiContext && this.videoViewNode) {
      try {
        this.videoViewNode.build(this.wrapBuilder, this.params);
        CallUILog.info(TAG, `pip remote view rebuild reason=${reason}`);
      } catch (e) {
        CallUILog.error(TAG, `pip remote view rebuild failed reason=${reason}, error=${String(e)}`);
      }
    } else {
      CallUILog.info(TAG, `pip remote view rebuild skipped reason=${reason}, uiReady=${this.uiContext !== null}, nodeReady=${this.videoViewNode !== null}`);
    }
  }

  dispose(): void {
    this.videoViewNode?.dispose();
    this.videoViewNode = null;
    this.uiContext = null;
  }
}

export class PipManager {
  private static inst: PipManager | null = null;
  private pipConfig: PiPWindow.PiPConfiguration | undefined = undefined;
  private pipController: PiPWindow.PiPController | undefined = undefined;
  private nodeController: PipVideoNodeController = new PipVideoNodeController();
  private xComponentController: XComponentController = new XComponentController();
  private isPipActive: boolean = false;
  private isRestoring: boolean = false;
  private isRestoreCallbackDispatched: boolean = false;
  private isStoppingByApp: boolean = false;
  private isRemoteViewAttached: boolean = false;
  private remoteViewRefreshTimer: number = -1;
  private stateEventCallback = () => {
    this.handleCallStateChanged();
  }
  private restoreCallback: (() => void) | null = null;
  private restoreCompletedCallback: (() => void) | null = null;
  private stoppedCallback: (() => void) | null = null;
  private startedCallback: (() => void) | null = null;
  private isStateEventRegistered: boolean = false;

  private constructor() {
    this.nodeController.setLifecycleCallbacks(
      () => this.handleRemoteViewLoaded(),
      () => this.handleRemoteViewDestroyed()
    );
  }

  static getInstance(): PipManager {
    if (!PipManager.inst) {
      PipManager.inst = new PipManager();
    }
    return PipManager.inst;
  }

  setRestoreCallback(callback: () => void): void {
    this.restoreCallback = callback;
  }

  setRestoreCompletedCallback(callback: () => void): void {
    this.restoreCompletedCallback = callback;
  }

  setStoppedCallback(callback: () => void): void {
    this.stoppedCallback = callback;
  }

  setStartedCallback(callback: () => void): void {
    this.startedCallback = callback;
  }

  isPipEnabled(): boolean {
    try {
      return PiPWindow.isPiPEnabled();
    } catch (e) {
      CallUILog.error(TAG, `isPipEnabled error=${String(e)}`);
      return false;
    }
  }

  isPipRunning(): boolean {
    return this.isPipActive;
  }

  isPipPrepared(): boolean {
    return this.pipController !== undefined;
  }

  async init(context: common.Context): Promise<boolean> {
    if (!this.isPipEnabled()) {
      CallUILog.error(TAG, 'pip init failed: system PiP disabled');
      return false;
    }
    CallUILog.info(TAG, `pip init request prepared=${this.isPipPrepared()}, active=${this.isPipActive}`);
    this.pipConfig = {
      context: context as common.UIAbilityContext,
      componentController: this.xComponentController,
      templateType: PiPWindow.PiPTemplateType.VIDEO_CALL,
      contentWidth: 720,
      contentHeight: 1280,
      customUIController: this.nodeController
    };
    if (!this.pipController) {
      try {
        CallUILog.info(TAG, 'pip controller create start');
        this.pipController = await PiPWindow.create(this.pipConfig);
        this.registerControllerCallbacks();
        CallUILog.info(TAG, 'pip controller create success');
      } catch (err) {
        const error = err as BusinessError;
        CallUILog.error(TAG, `pip init failed code=${error.code}, message=${error.message}`);
        this.pipController = undefined;
        return false;
      }
    } else {
      CallUILog.info(TAG, 'pip controller reuse prepared=true');
    }
    return true;
  }

  async setAutoStartEnabled(enabled: boolean): Promise<void> {
    if (this.pipController) {
      this.pipController.setAutoStartEnabled(enabled);
      CallUILog.info(TAG, `pip autoStart=${enabled}, prepared=true, active=${this.isPipActive}`);
    } else {
      CallUILog.info(TAG, `pip autoStart.skip enabled=${enabled}, reason=controller_null`);
    }
  }

  async startPip(
    context: common.Context,
    trigger: FloatWindowTrigger,
    autoStartAllowed: boolean
  ): Promise<boolean> {
    CallUILog.info(TAG,
      `floatWindow.start.request trigger=${trigger}, type=video, prepared=${this.isPipPrepared()}, active=${this.isPipActive}`);
    if (CallState.instance.callType !== NECallType.VIDEO) {
      CallUILog.warn(TAG, `startPip ignored, callType=${CallState.instance.callType}`);
      return false;
    }
    if (CallState.instance.remoteUserList.length > 0) {
      const remote = CallState.instance.remoteUserList[0];
      this.nodeController.updateDisplay(!(remote.videoAvailable ?? false), remote.avatar ?? '', !this.isRemoteViewAttached);
    }
    const initialized = await this.init(context);
    if (!initialized || !this.pipController) {
      CallUILog.warn(TAG,
        `floatWindow.start.failed trigger=${trigger}, reason=init_failed, initialized=${initialized}, prepared=${this.isPipPrepared()}`);
      return false;
    }

    try {
      if (trigger === FloatWindowTrigger.MANUAL) {
        this.pipController.setAutoStartEnabled(autoStartAllowed);
        CallUILog.info(TAG, `pip autoStart=${autoStartAllowed}, reason=manual_start`);
      }
      this.isRestoring = false;
      this.isRestoreCallbackDispatched = false;
      this.isStoppingByApp = false;
      this.cancelRemoteViewRefresh('start');
      await this.pipController.startPiP();
      this.isPipActive = true;
      this.registerCallStateListener();
      this.refreshRemoteDisplay('start');
      CallUILog.info(TAG, `floatWindow.start.success trigger=${trigger}, type=video`);
      return true;
    } catch (err) {
      const error = err as BusinessError;
      this.isPipActive = false;
      CallUILog.error(TAG, `floatWindow.start.failed trigger=${trigger}, type=video, code=${error.code}, message=${error.message}`);
      return false;
    }
  }

  async stopPip(reason: string): Promise<void> {
    if (!this.pipController) {
      CallUILog.info(TAG, `floatWindow.stop.skip reason=${reason}, type=video, prepared=false`);
      this.isPipActive = false;
      return;
    }
    CallUILog.info(TAG,
      `floatWindow.stop reason=${reason}, type=video, prepared=${this.isPipPrepared()}, active=${this.isPipActive}`);
    try {
      this.isStoppingByApp = true;
      this.pipController.setAutoStartEnabled(false);
      await this.pipController.stopPiP();
      CallUILog.info(TAG, `floatWindow.stop.success reason=${reason}, type=video`);
    } catch (err) {
      const error = err as BusinessError;
      CallUILog.error(TAG, `floatWindow.stop.failed reason=${reason}, type=video, code=${error.code}, message=${error.message}`);
    } finally {
      this.isPipActive = false;
      this.unregisterCallStateListener();
      this.cancelRemoteViewRefresh('stop');
    }
  }

  release(): void {
    CallUILog.info(TAG,
      `pip release start prepared=${this.isPipPrepared()}, active=${this.isPipActive}, restoring=${this.isRestoring}, stoppingByApp=${this.isStoppingByApp}`);
    try {
      this.pipController?.off('stateChange');
      this.pipController?.off('controlPanelActionEvent');
    } catch (e) {
      CallUILog.warn(TAG, `release callback cleanup failed: ${String(e)}`);
    }
    this.pipController = undefined;
    this.pipConfig = undefined;
    this.isPipActive = false;
    this.isRestoring = false;
    this.isRestoreCallbackDispatched = false;
    this.isStoppingByApp = false;
    this.isRemoteViewAttached = false;
    this.unregisterCallStateListener();
    this.cancelRemoteViewRefresh('release');
    this.nodeController.dispose();
    this.restoreCallback = null;
    this.restoreCompletedCallback = null;
    this.stoppedCallback = null;
    this.startedCallback = null;
    CallUILog.info(TAG, 'pip release completed prepared=false');
  }

  private handleRemoteViewLoaded(): void {
    this.isRemoteViewAttached = true;
    this.cancelRemoteViewRefresh('loaded');
    CallUILog.info(TAG, `pip remote view attached active=${this.isPipActive}, isOpen=${CallState.instance.isOpenFloatWindow}`);
  }

  private handleRemoteViewDestroyed(): void {
    this.isRemoteViewAttached = false;
    CallUILog.info(TAG,
      `pip remote view detached active=${this.isPipActive}, restoring=${this.isRestoring}, stoppingByApp=${this.isStoppingByApp}, isOpen=${CallState.instance.isOpenFloatWindow}`);
    this.scheduleRemoteViewRefresh('destroyed');
  }

  private scheduleRemoteViewRefresh(reason: string): void {
    if (!this.shouldRefreshRemoteView()) {
      CallUILog.info(TAG,
        `pip remote view refresh skipped reason=${reason}, active=${this.isPipActive}, restoring=${this.isRestoring}, stoppingByApp=${this.isStoppingByApp}, isOpen=${CallState.instance.isOpenFloatWindow}, callStatus=${CallState.instance.selfUser.callStatus}, callType=${CallState.instance.callType}`);
      return;
    }
    if (this.remoteViewRefreshTimer !== -1) {
      CallUILog.info(TAG, `pip remote view refresh pending reason=${reason}`);
      return;
    }
    this.remoteViewRefreshTimer = setTimeout(() => {
      this.remoteViewRefreshTimer = -1;
      if (!this.shouldRefreshRemoteView() || this.isRemoteViewAttached) {
        CallUILog.info(TAG,
          `pip remote view refresh canceled reason=${reason}, attached=${this.isRemoteViewAttached}, active=${this.isPipActive}, restoring=${this.isRestoring}, stoppingByApp=${this.isStoppingByApp}`);
        return;
      }
      this.refreshRemoteDisplay(reason);
    }, 300) as number;
    CallUILog.info(TAG, `pip remote view refresh scheduled reason=${reason}`);
  }

  private refreshRemoteDisplay(reason: string): void {
    if (CallState.instance.remoteUserList.length > 0) {
      const remote = CallState.instance.remoteUserList[0];
      const forceRebuild = !this.isRemoteViewAttached;
      CallUILog.info(TAG,
        `pip remote view display update reason=${reason}, userId=${remote.id}, videoAvailable=${remote.videoAvailable}, attached=${this.isRemoteViewAttached}, forceRebuild=${forceRebuild}`);
      this.nodeController.updateDisplay(!(remote.videoAvailable ?? false), remote.avatar ?? '', forceRebuild);
    } else {
      this.nodeController.rebuildRemoteView(reason);
    }
  }

  private handleCallStateChanged(): void {
    if (!this.shouldRefreshRemoteDisplayByState()) {
      return;
    }
    this.refreshRemoteDisplay('state');
  }

  private shouldRefreshRemoteDisplayByState(): boolean {
    return this.isPipActive &&
      !this.isRestoring &&
      !this.isStoppingByApp &&
      CallState.instance.isOpenFloatWindow &&
      CallState.instance.selfUser.callStatus === NECallStatus.ACCEPT &&
      CallState.instance.callType === NECallType.VIDEO;
  }

  private registerCallStateListener(): void {
    if (this.isStateEventRegistered) {
      return;
    }
    NEEventNotify.getInstance().register(setStateEvent, this.stateEventCallback);
    this.isStateEventRegistered = true;
    CallUILog.info(TAG, 'pip state listener registered');
  }

  private unregisterCallStateListener(): void {
    if (!this.isStateEventRegistered) {
      return;
    }
    NEEventNotify.getInstance().unregister(setStateEvent, this.stateEventCallback);
    this.isStateEventRegistered = false;
    CallUILog.info(TAG, 'pip state listener unregistered');
  }

  private shouldRefreshRemoteView(): boolean {
    return this.isPipActive &&
      !this.isRestoring &&
      !this.isStoppingByApp &&
      CallState.instance.isOpenFloatWindow &&
      CallState.instance.selfUser.callStatus === NECallStatus.ACCEPT &&
      CallState.instance.callType === NECallType.VIDEO;
  }

  private cancelRemoteViewRefresh(reason: string): void {
    if (this.remoteViewRefreshTimer !== -1) {
      clearTimeout(this.remoteViewRefreshTimer);
      this.remoteViewRefreshTimer = -1;
      CallUILog.info(TAG, `pip remote view refresh canceled reason=${reason}`);
    }
  }

  private registerControllerCallbacks(): void {
    if (!this.pipController) {
      return;
    }
    this.pipController.on('stateChange', (state: PiPWindow.PiPState, reason: string) => {
      CallUILog.info(TAG,
        `pip stateChange state=${state}, reason=${reason}, prepared=${this.isPipPrepared()}, active=${this.isPipActive}, isRestoring=${this.isRestoring}, isStoppingByApp=${this.isStoppingByApp}`);
      switch (state) {
        case PiPWindow.PiPState.ABOUT_TO_START:
        case PiPWindow.PiPState.STARTED:
          this.isPipActive = true;
          this.registerCallStateListener();
          this.refreshRemoteDisplay('state_started');
          this.startedCallback?.();
          break;
        case PiPWindow.PiPState.ABOUT_TO_RESTORE:
          this.isRestoring = true;
          if (!this.isRestoreCallbackDispatched) {
            this.isRestoreCallbackDispatched = true;
            CallUILog.info(TAG, 'pip restore dispatch at about_to_restore');
            this.restoreCallback?.();
          } else {
            CallUILog.info(TAG, 'pip restore already dispatched');
          }
          break;
        case PiPWindow.PiPState.ABOUT_TO_STOP:
          this.isPipActive = false;
          this.unregisterCallStateListener();
          break;
        case PiPWindow.PiPState.STOPPED:
        case PiPWindow.PiPState.ERROR:
          this.isPipActive = false;
          this.unregisterCallStateListener();
          if (!this.isRestoring && !this.isStoppingByApp) {
            this.stoppedCallback?.();
          } else {
            CallUILog.info(TAG,
              `pip stopped ignored state=${state}, restoring=${this.isRestoring}, stoppingByApp=${this.isStoppingByApp}`);
            if (this.isRestoring) {
              if (!this.isRestoreCallbackDispatched) {
                this.isRestoreCallbackDispatched = true;
                this.restoreCallback?.();
              }
              CallUILog.info(TAG, `pip restore completed state=${state}`);
              this.restoreCompletedCallback?.();
            }
          }
          this.isRestoring = false;
          this.isRestoreCallbackDispatched = false;
          this.isStoppingByApp = false;
          CallUILog.info(TAG,
            `pip stateChange reset flags state=${state}, active=${this.isPipActive}, restoring=${this.isRestoring}, stoppingByApp=${this.isStoppingByApp}`);
          break;
      }
    });
    this.pipController.on('controlPanelActionEvent', (event: PiPWindow.PiPActionEventType, status?: number) => {
      CallUILog.info(TAG, `pip action event=${event}, status=${status}`);
    });
    CallUILog.info(TAG, 'pip controller callbacks registered');
  }
}

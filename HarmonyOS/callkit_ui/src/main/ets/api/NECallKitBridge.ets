// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { audio } from '@kit.AudioKit';
import { common, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import {
  LogLevel,
  NIMInitializeOptions,
  NIMInterface,
  V2NIMProvidedServiceType
} from '@nimsdk/base';
import { V2NIMMessageServiceImpl } from '@nimsdk/message';
import { NIMSdk } from '@nimsdk/nim';
import { V2NIMSignallingServiceImpl } from '@nimsdk/signalling';
import { V2NIMUserServiceImpl } from '@nimsdk/user';
import {
  NECallConfig,
  NECallEngine,
  NECallEngineDelegate,
  NECallInfo,
  NECallParam,
  NECallType,
  NEExtraConfig,
  NESetupConfig
} from '@yunxin/callkit';
import { NECallRole, NECallStatus, NECamera } from '../CallDefine';
import {
  NEIncomingBannerController,
  NEIncomingBannerShowResult
} from '../banner/NEIncomingBannerController';
import {
  NEHostIncomingBannerActionAdapter,
  NEIncomingBannerAction
} from '../banner/NEIncomingBannerActionAdapter';
import {
  refreshCallLayoutVideoViewsEvent,
  setStateEvent,
  setStateEventOnCallBegin,
  setStateEventOnCallTypeChange
} from '../data/Constants';
import { NEEventNotify } from '../event/EventNotify';
import { CallManager } from '../impl/CallManager';
import { NECallRenderConfig, NECallRenderConfigHolder } from '../impl/NECallRenderConfig';
import { NECallLayout } from '../layout/NECallLayout';
import { CallState } from '../impl/CallState';
import { FloatWindowTrigger } from '../impl/FloatWindowTrigger';
import { NECallFloatingController } from '../floating/NECallFloatingController';
import {
  NECallFloatingRestoreSource,
  NEHostCallFloatingRouteAdapter
} from '../floating/NECallFloatingRouteAdapter';
import { NECallPresentationCoordinator } from '../presentation/NECallPresentationCoordinator';
import { PermissionUtils } from '../utils/PermissionUtils';
import { CallUILog } from '../utils/CallUILog';
import { IncomingCallBannerContentLoader } from '../widget/IncomingCallBannerWidget';
import {
  NECallKitBridgeInitOptions,
  NECallKitFailCallback,
  NECallKitSuccessCallback,
  NECallPresentationMode,
  NEFloatWindowObserver,
  NEHangupParam,
  NESwitchParam
} from './NECallKitBridgeModels';

const BRIDGE_ERROR_INVALID_PARAM = -10001;
const BRIDGE_ERROR_NOT_INITIALIZED = -10002;
const BRIDGE_ERROR_NOT_LOGGED_IN = -10003;
const BRIDGE_ERROR_UNSUPPORTED = -10004;
const HOST_INCOMING_CALL_BANNER_ROUTE_NAME = 'incomingCallBannerPage';

interface NECallBridgeError extends Error {
  code?: number;
}

class NECallBridgeCompletion<T> {
  private _completed: boolean = false;
  private readonly _onSuccess?: NECallKitSuccessCallback<T>;
  private readonly _onFail?: NECallKitFailCallback;

  constructor(onSuccess?: NECallKitSuccessCallback<T>, onFail?: NECallKitFailCallback) {
    this._onSuccess = onSuccess;
    this._onFail = onFail;
  }

  success(data?: T): void {
    if (this._completed) { return; }
    this._completed = true;
    this._onSuccess?.(data);
  }

  fail(code: number, message: string): void {
    if (this._completed) { return; }
    this._completed = true;
    this._onFail?.(code, message);
  }
}

export class NECallKitBridge {
  private static readonly _instance: NECallKitBridge = new NECallKitBridge();
  private static _servicesRegistered: boolean = false;

  private _lifecycleQueue: Promise<void> = Promise.resolve();
  private _nextPresentationSessionId: number = 0;
  private _ownedPresentationSessionId: number | null = null;
  private _context: common.UIAbilityContext | null = null;
  private _appKey: string = '';
  private _frameWork: string = 'UniApp-uts';
  private _channel: string = 'dcloud';
  private _currentUserRtcUid: number = 0;
  private _configuredPresentationMode: NECallPresentationMode = NECallPresentationMode.NATIVE;
  private _nim: NIMInterface | null = null;
  private _accountId: string = '';
  private _initialized: boolean = false;
  private _loggedIn: boolean = false;
  private _incomingBannerEnabled: boolean = false;
  private _autoFloatingWindowWhenHomeEnabled: boolean = false;
  private _hostCallConnectedObserverRegistered: boolean = false;
  private _pendingFloatingRestoreSessionId: number | null = null;
  private _pendingFloatingRestoreCallId: string = '';
  private _floatWindowObservers: Set<NEFloatWindowObserver> = new Set<NEFloatWindowObserver>();
  private _callDelegates: Set<NECallEngineDelegate> = new Set<NECallEngineDelegate>();
  private readonly _incomingBannerController: NEIncomingBannerController =
    NEIncomingBannerController.getInstance();
  private readonly _hostBannerActionAdapter: NEHostIncomingBannerActionAdapter;
  private readonly _hostBannerContentLoader: IncomingCallBannerContentLoader;
  private readonly _floatingController: NECallFloatingController =
    NECallFloatingController.getInstance();
  private readonly _hostFloatingRouteAdapter: NEHostCallFloatingRouteAdapter;
  private readonly _hostCallConnectedCallback: () => void = () => {
    this.prepareHostAutoPipIfNeeded();
  };

  private constructor() {
    this._hostBannerContentLoader = async (subWin: window.Window): Promise<void> => {
      await import('../pages/IncomingCallBannerPage');
      await subWin.loadContentByName(HOST_INCOMING_CALL_BANNER_ROUTE_NAME);
    };
    this._hostBannerActionAdapter = new NEHostIncomingBannerActionAdapter(
      (callId: string, action: NEIncomingBannerAction): void => {
        this.notifyIncomingBannerAction(callId, action);
      }
    );
    this._hostFloatingRouteAdapter = new NEHostCallFloatingRouteAdapter(
      (_callId: string, _trigger: FloatWindowTrigger): void => {
      },
      (callId: string, _source: NECallFloatingRestoreSource): void => {
        const sessionId = this._ownedPresentationSessionId;
        if (sessionId === null || CallState.instance.callId !== callId) {
          return;
        }
        this._pendingFloatingRestoreSessionId = sessionId;
        this._pendingFloatingRestoreCallId = callId;
        for (const observer of this._floatWindowObservers) {
          observer.tapFloatWindow();
        }
        this.bringAppToForeground().catch(() => {});
      },
      (callId: string, _source: NECallFloatingRestoreSource): void => {
        const sessionId = this._pendingFloatingRestoreSessionId;
        const pendingCallId = this._pendingFloatingRestoreCallId;
        this._pendingFloatingRestoreSessionId = null;
        this._pendingFloatingRestoreCallId = '';
        if (sessionId === null || pendingCallId !== callId ||
          this._ownedPresentationSessionId !== sessionId ||
          CallState.instance.callId !== callId) {
          return;
        }
        NEEventNotify.getInstance().notify(refreshCallLayoutVideoViewsEvent, {});
      },
      (callId: string): void => {
        if (CallState.instance.callId === callId &&
          CallState.instance.selfUser.callStatus === NECallStatus.ACCEPT) {
          CallManager.instance.hangup().then(() => {});
        }
      }
    );
  }

  static getInstance(): NECallKitBridge {
    return NECallKitBridge._instance;
  }

  initWithAppKey(options: NECallKitBridgeInitOptions): Promise<void> {
    return this.enqueue((): Promise<void> => this.initInternal(options));
  }

  loginWithAccountId(
    accountId: string,
    token: string,
    onSuccess?: NECallKitSuccessCallback<void>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<void>(onSuccess, onFail);
    this.enqueue((): Promise<void> => this.loginInternal(accountId, token))
      .then(() => completion.success())
      .catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  logoutOnSuccess(
    onSuccess?: NECallKitSuccessCallback<void>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<void>(onSuccess, onFail);
    this.enqueue((): Promise<void> => this.logoutInternal())
      .then(() => completion.success())
      .catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  hasPermissionWithCallType(
    callType: NECallType,
    onSuccess?: NECallKitSuccessCallback<void>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<void>(onSuccess, onFail);
    if (!this._context || (callType !== NECallType.AUDIO && callType !== NECallType.VIDEO)) {
      completion.fail(BRIDGE_ERROR_INVALID_PARAM, 'Invalid context or call type');
      return;
    }
    PermissionUtils.requestMediaPermissions(this._context, callType)
      .then((code: number) => {
        if (code === 0) {
          completion.success();
        } else {
          completion.fail(code, PermissionUtils.getPermissionDeniedMessage(code));
        }
      })
      .catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  callWithParam(
    param: NECallParam,
    onSuccess?: NECallKitSuccessCallback<NECallInfo>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<NECallInfo>(onSuccess, onFail);
    if (!this._loggedIn) {
      completion.fail(BRIDGE_ERROR_NOT_LOGGED_IN, 'Bridge is not logged in');
      return;
    }
    CallManager.instance.call(param).then(async (result) => {
      if (result.code !== 0) {
        completion.fail(result.code, result.message);
        return;
      }
      completion.success((await NECallEngine.getInstance().getCallInfo()) ?? undefined);
    }).catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  acceptOnSuccess(
    onSuccess?: NECallKitSuccessCallback<NECallInfo>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<NECallInfo>(onSuccess, onFail);
    CallManager.instance.accept().then(async (result) => {
      if (result.code !== 0) {
        completion.fail(result.code, result.message);
        return;
      }
      NEEventNotify.getInstance().notify(setStateEvent, {});
      completion.success((await NECallEngine.getInstance().getCallInfo()) ?? undefined);
    }).catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  hangupWithParam(
    param: NEHangupParam,
    onSuccess?: NECallKitSuccessCallback<void>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<void>(onSuccess, onFail);
    CallManager.instance.hangup(param.channelId ?? '', param.extraString).then((result) => {
      if (result.code === 0) {
        completion.success();
      } else {
        completion.fail(result.code, result.message);
      }
    }).catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  switchCallTypeWithParam(
    param: NESwitchParam,
    onSuccess?: NECallKitSuccessCallback<void>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<void>(onSuccess, onFail);
    NECallEngine.getInstance().switchCallType(param.callType, param.state).then((result) => {
      if (result.code === 0) {
        completion.success();
      } else {
        completion.fail(result.code, result.message ?? 'Switch call type failed');
      }
    }).catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  setTimeout(second: number): void {
    NECallEngine.getInstance().setTimeout(Math.max(1, Math.floor(second)));
  }

  enableLocalVideo(enable: boolean): number {
    return NECallEngine.getInstance().enableLocalVideo(enable);
  }

  muteLocalVideo(mute: boolean): number {
    const result = NECallEngine.getInstance().muteLocalVideo(mute);
    if (result === 0) {
      CallState.instance.isCameraOpen = !mute;
      CallState.instance.selfUser.videoAvailable = !mute;
      NEEventNotify.getInstance().notify(setStateEvent, {});
    }
    return result;
  }

  muteLocalAudio(mute: boolean): number {
    const result = NECallEngine.getInstance().muteLocalAudio(mute);
    if (result === 0) {
      CallState.instance.isMicrophoneMute = mute;
      NEEventNotify.getInstance().notify(setStateEvent, {});
    }
    return result;
  }

  switchCamera(camera: number): number {
    if (camera !== NECamera.FRONT && camera !== NECamera.BACK) {
      return BRIDGE_ERROR_INVALID_PARAM;
    }
    if (CallState.instance.camera === camera) {
      return 0;
    }
    const result = NECallEngine.getInstance().switchCamera();
    if (result === 0) {
      CallState.instance.camera = camera;
      NEEventNotify.getInstance().notify(setStateEvent, {});
    }
    return result;
  }

  isSpeakerphoneOn(): boolean {
    return CallState.instance.isEnableSpeaker;
  }

  setSpeakerphoneOn(enable: boolean): number {
    const result = NECallEngine.getInstance().setSpeakerphoneOn(enable);
    if (result !== 0) {
      return result;
    }
    CallState.instance.isEnableSpeaker = enable;
    audio.getAudioManager().getRoutingManager()
      .setCommunicationDevice(audio.CommunicationDeviceType.SPEAKER, enable)
      .catch((): void => {});
    NEEventNotify.getInstance().notify(setStateEvent, {});
    return result;
  }

  async setCallConfig(config: NECallConfig): Promise<void> {
    const result = await NECallEngine.getInstance().setCallConfig(
      config.enableOffline,
      config.enableSwitchVideoConfirm,
      config.enableSwitchAudioConfirm
    );
    if (result.code !== 0) {
      throw new Error(result.message ?? 'Set call config failed');
    }
  }

  getCallConfig(): Promise<NECallConfig | null> {
    return NECallEngine.getInstance().getCallConfig();
  }

  getCallInfo(): Promise<NECallInfo | null> {
    return NECallEngine.getInstance().getCallInfo();
  }

  switchView(): void {
    const layout: NECallLayout | null = NECallLayout.getActiveLayout();
    if (layout !== null) {
      layout.switchView();
    }
  }

  setRenderConfig(config: NECallRenderConfig): void {
    CallUILog.info('NECallKitBridge',
      `setRenderConfig(mode:${config.nativeRenderMode}, avatar:${config.showAvatar}, bg:${config.showBackground}, nickname:${config.showNickname}, tips:${config.showCallTips}, cameraOff:${config.showCameraOffTips})`);
    NECallRenderConfigHolder.update(config);
  }

  setIncomingBannerEnabled(enable: boolean): void {
    this._incomingBannerEnabled = enable;
    if (!enable) {
      this._incomingBannerController.dismiss(
        undefined,
        'hostPolicyDisabled',
        this._hostBannerActionAdapter
      ).then(() => {});
    }
  }

  async showIncomingBanner(): Promise<void> {
    if (!this._initialized || !this._context) {
      throw this.bridgeError(BRIDGE_ERROR_NOT_INITIALIZED, 'Bridge is not initialized');
    }
    if (!this._loggedIn) {
      throw this.bridgeError(BRIDGE_ERROR_NOT_LOGGED_IN, 'Bridge is not logged in');
    }
    if (!this._incomingBannerEnabled) {
      throw this.bridgeError(BRIDGE_ERROR_UNSUPPORTED, 'Incoming banner is disabled');
    }
    if (CallState.instance.callId.length === 0 ||
      CallState.instance.isGroupCall() ||
      CallState.instance.selfUser.callRole !== NECallRole.CALLED ||
      CallState.instance.selfUser.callStatus !== NECallStatus.WAITING) {
      throw this.bridgeError(BRIDGE_ERROR_INVALID_PARAM, 'No active 1v1 incoming invitation');
    }

    const caller = CallState.instance.caller;
    const result = await this._incomingBannerController.show({
      callId: CallState.instance.callId,
      context: this._context,
      callerInfo: {
        accountId: caller.id ?? '',
        displayName: caller.nickname && caller.nickname.length > 0
          ? caller.nickname
          : (caller.id ?? ''),
        avatarUrl: caller.avatar && caller.avatar.length > 0 ? caller.avatar : undefined,
        callType: CallState.instance.callType === NECallType.VIDEO ? 1 : 0
      }
    }, this._hostBannerActionAdapter, this._hostBannerContentLoader);
    if (result === NEIncomingBannerShowResult.BUSY) {
      throw this.bridgeError(BRIDGE_ERROR_UNSUPPORTED, 'Another incoming banner is already visible');
    }
  }

  cancelIncomingBanner(): void {
    this._incomingBannerController.dismiss(
      CallState.instance.callId,
      'hostCancel',
      this._hostBannerActionAdapter
    ).then(() => {});
  }

  startFloatWindow(
    onSuccess?: NECallKitSuccessCallback<void>,
    onFail?: NECallKitFailCallback
  ): void {
    const completion = new NECallBridgeCompletion<void>(onSuccess, onFail);
    if (!this._context || !this._loggedIn ||
      CallState.instance.callId.length === 0 ||
      CallState.instance.selfUser.callStatus !== NECallStatus.ACCEPT) {
      completion.fail(BRIDGE_ERROR_INVALID_PARAM, 'No connected call is available for floating window');
      return;
    }
    this._floatingController.start(
      this._context,
      CallState.instance.callId,
      CallState.instance.callType,
      FloatWindowTrigger.MANUAL,
      this._hostFloatingRouteAdapter
    ).then((success: boolean) => {
      if (success) {
        completion.success();
      } else {
        completion.fail(BRIDGE_ERROR_UNSUPPORTED, 'Start floating window failed');
      }
    }).catch((error: Error) => completion.fail(this.errorCode(error), error.message));
  }

  stopFloatWindow(): void {
    this._floatingController.stopFloatWindow().then(() => {});
  }

  isFloatWindowVisible(): boolean {
    return this._floatingController.isVisible();
  }

  refreshCallLayoutVideoViews(): void {
    NEEventNotify.getInstance().notify(refreshCallLayoutVideoViewsEvent, {});
  }

  setAutoFloatingWindowWhenHomeEnabled(
    enable: boolean,
    floatingWindowEnabled: boolean = true
  ): void {
    const effectiveEnable = enable && floatingWindowEnabled;
    this._autoFloatingWindowWhenHomeEnabled = effectiveEnable;
    CallManager.instance.enableFloatingWindow(floatingWindowEnabled);
    CallManager.instance.enableFloatingWindowOutOfApp(effectiveEnable);
    if (!effectiveEnable) {
      this._floatingController.setAutoStartEnabled(false, this._hostFloatingRouteAdapter);
      return;
    }
    this.prepareHostAutoPipIfNeeded();
  }

  handleAppEnterBackground(): void {
    CallManager.instance.handleAppEnterBackground();
  }

  handleAppEnterForeground(): void {
    CallManager.instance.handleAppEnterForeground();
  }

  private prepareHostAutoPipIfNeeded(): void {
    if (!this._autoFloatingWindowWhenHomeEnabled ||
      this._configuredPresentationMode !== NECallPresentationMode.HOST_MANAGED ||
      this._ownedPresentationSessionId === null || !this._context ||
      CallState.instance.callId.length === 0 ||
      CallState.instance.selfUser.callStatus !== NECallStatus.ACCEPT ||
      CallState.instance.callType !== NECallType.VIDEO) {
      return;
    }
    this._floatingController.prepareAutoPip(
      this._context,
      CallState.instance.callId,
      this._hostFloatingRouteAdapter
    ).then(() => {});
  }

  async bringAppToForeground(): Promise<void> {
    if (!this._context) {
      throw new Error('Bridge is not initialized');
    }
    const want: Want = {
      bundleName: this._context.abilityInfo.bundleName,
      abilityName: this._context.abilityInfo.name
    };
    await this._context.startAbility(want);
  }

  addFloatWindowObserver(observer: NEFloatWindowObserver): void {
    this._floatWindowObservers.add(observer);
  }

  removeFloatWindowObserver(observer: NEFloatWindowObserver): void {
    this._floatWindowObservers.delete(observer);
  }

  addCallDelegate(delegate: NECallEngineDelegate): void {
    if (this._callDelegates.has(delegate)) {
      return;
    }
    this._callDelegates.add(delegate);
    NECallEngine.getInstance().addCallDelegate(delegate);
  }

  removeCallDelegate(delegate: NECallEngineDelegate): void {
    if (!this._callDelegates.delete(delegate)) {
      return;
    }
    NECallEngine.getInstance().removeCallDelegate(delegate);
  }

  destroy(): Promise<void> {
    return this.enqueue((): Promise<void> => this.destroyInternal());
  }

  getVersion(): string {
    return '4.8.8';
  }

  private enqueue(operation: () => Promise<void>): Promise<void> {
    const result = this._lifecycleQueue.then(operation);
    this._lifecycleQueue = result.catch((): void => {});
    return result;
  }

  private async initInternal(options: NECallKitBridgeInitOptions): Promise<void> {
    if (!options.context || options.appKey.trim().length === 0) {
      throw new Error('Invalid Bridge init options');
    }
    const requestedMode = options.presentationMode ?? NECallPresentationMode.NATIVE;
    if (this._initialized) {
      if (!this.matchesCurrentInitOptions(options)) {
        throw new Error('Cannot change Bridge init options before destroy');
      }
      if (this._ownedPresentationSessionId === null) {
        this.acquirePresentationSession(requestedMode);
      }
      return;
    }

    const sessionId = this.acquirePresentationSession(requestedMode);
    try {
      this._context = options.context;
      this._appKey = options.appKey;
      this._frameWork = options.frameWork ?? 'UniApp-uts';
      this._channel = options.channel ?? 'dcloud';
      this._currentUserRtcUid = options.currentUserRtcUid ?? 0;
      this._configuredPresentationMode = requestedMode;
      this._initialized = true;
    } catch (error) {
      this.releasePresentationSession(sessionId);
      if (error instanceof Error) {
        throw error;
      }
      throw new Error(String(error));
    }
  }

  private matchesCurrentInitOptions(options: NECallKitBridgeInitOptions): boolean {
    return options.context === this._context &&
      options.appKey === this._appKey &&
      (options.frameWork ?? 'UniApp-uts') === this._frameWork &&
      (options.channel ?? 'dcloud') === this._channel &&
      (options.currentUserRtcUid ?? 0) === this._currentUserRtcUid &&
      (options.presentationMode ?? NECallPresentationMode.NATIVE) === this._configuredPresentationMode;
  }

  private async loginInternal(accountId: string, token: string): Promise<void> {
    if (!this._initialized || !this._context) {
      throw new Error('Bridge must be initialized before login');
    }
    if (accountId.trim().length === 0 || token.length === 0) {
      throw new Error('Account ID and token are required');
    }
    if (this._ownedPresentationSessionId === null) {
      this.acquirePresentationSession(this._configuredPresentationMode);
    }

    const nim = this.getOrCreateNim();
    const currentAccount = nim.loginService.getLoginUser();
    if (this._loggedIn && currentAccount === accountId && this._accountId === accountId) {
      return;
    }

    const sessionId = this._ownedPresentationSessionId;
    try {
      if (currentAccount.length > 0 && currentAccount !== accountId) {
        CallManager.instance.releaseEngine();
        await NECallEngine.getInstance().destroy();
        await nim.loginService.logout();
        NECallPresentationCoordinator.getInstance().setPresentationMode(
          this._configuredPresentationMode
        );
      }
      if (nim.loginService.getLoginUser() !== accountId) {
        await nim.loginService.login(accountId, token);
      }
      const extraConfig = new NEExtraConfig();
      extraConfig.frameWork = this._frameWork;
      extraConfig.channel = this._channel;
      extraConfig.currentUserRtcUid = this._currentUserRtcUid;
      const setupConfig = new NESetupConfig(this._context, nim, this._appKey, accountId, extraConfig);
      await CallManager.instance.setupEngine(setupConfig);
      this._accountId = accountId;
      this._loggedIn = true;
    } catch (error) {
      this._accountId = '';
      this._loggedIn = false;
      const loginError = error instanceof Error ? error : new Error(String(error));
      try {
        CallManager.instance.releaseEngine();
        await NECallEngine.getInstance().destroy();
        if (nim.loginService.getLoginUser().length > 0) {
          await nim.loginService.logout();
        }
      } catch (_cleanupError) {
      } finally {
        if (sessionId !== null) {
          this.releasePresentationSession(sessionId);
        }
      }
      throw loginError;
    }
  }

  private async logoutInternal(): Promise<void> {
    NECallRenderConfigHolder.reset();
    const sessionId = this._ownedPresentationSessionId;
    await this._incomingBannerController.dismiss(
      undefined,
      'bridgeLogout',
      this._hostBannerActionAdapter
    );
    await this._floatingController.disposeForCallEnd(CallState.instance.callId);
    this.removeOwnedCallDelegates();
    this._floatWindowObservers.clear();
    this._accountId = '';
    this._loggedIn = false;
    try {
      CallManager.instance.releaseEngine();
      await NECallEngine.getInstance().destroy();
    } finally {
      try {
        if (this._nim && this._nim.loginService.getLoginUser().length > 0) {
          await this._nim.loginService.logout();
        }
      } finally {
        if (sessionId !== null) {
          this.releasePresentationSession(sessionId);
        }
      }
    }
  }

  private async destroyInternal(): Promise<void> {
    try {
      await this.logoutInternal();
    } finally {
      const sessionId = this._ownedPresentationSessionId;
      if (sessionId !== null) {
        this.releasePresentationSession(sessionId);
      }
      this._nim = null;
      this._context = null;
      this._appKey = '';
      this._frameWork = 'UniApp-uts';
      this._channel = 'dcloud';
      this._currentUserRtcUid = 0;
      this._configuredPresentationMode = NECallPresentationMode.NATIVE;
      this._initialized = false;
      this._incomingBannerEnabled = false;
      this._autoFloatingWindowWhenHomeEnabled = false;
    }
  }

  private acquirePresentationSession(mode: NECallPresentationMode): number {
    const sessionId = ++this._nextPresentationSessionId;
    this._ownedPresentationSessionId = sessionId;
    NECallPresentationCoordinator.getInstance().setPresentationMode(mode);
    if (mode === NECallPresentationMode.HOST_MANAGED) {
      this._floatingController.setPreferredRouteAdapter(this._hostFloatingRouteAdapter);
      if (!this._hostCallConnectedObserverRegistered) {
        NEEventNotify.getInstance().register(
          setStateEventOnCallBegin,
          this._hostCallConnectedCallback
        );
        NEEventNotify.getInstance().register(
          setStateEventOnCallTypeChange,
          this._hostCallConnectedCallback
        );
        this._hostCallConnectedObserverRegistered = true;
      }
    }
    return sessionId;
  }

  private releasePresentationSession(sessionId: number): void {
    if (this._ownedPresentationSessionId !== sessionId) {
      return;
    }
    this._ownedPresentationSessionId = null;
    this._pendingFloatingRestoreSessionId = null;
    this._pendingFloatingRestoreCallId = '';
    if (this._hostCallConnectedObserverRegistered) {
      NEEventNotify.getInstance().unregister(
        setStateEventOnCallBegin,
        this._hostCallConnectedCallback
      );
      NEEventNotify.getInstance().unregister(
        setStateEventOnCallTypeChange,
        this._hostCallConnectedCallback
      );
      this._hostCallConnectedObserverRegistered = false;
    }
    this._floatingController.clearPreferredRouteAdapter(this._hostFloatingRouteAdapter);
    NECallPresentationCoordinator.getInstance().resetToNative();
  }

  private getOrCreateNim(): NIMInterface {
    if (!this._context || this._appKey.length === 0) {
      throw new Error('Bridge is not initialized');
    }
    if (this._nim) {
      return this._nim;
    }
    this.registerNimServices();
    const options: NIMInitializeOptions = {
      appkey: this._appKey,
      logLevel: LogLevel.Info,
      isOpenConsoleLog: false
    };
    this._nim = NIMSdk.newInstance(this._context, options);
    return this._nim;
  }

  private registerNimServices(): void {
    if (NECallKitBridge._servicesRegistered) {
      return;
    }
    NIMSdk.registerCustomServices(
      V2NIMProvidedServiceType.V2NIM_PROVIDED_SERVICE_MESSAGE,
      (core, serviceName, serviceConfig) => new V2NIMMessageServiceImpl(core, serviceName, serviceConfig)
    );
    NIMSdk.registerCustomServices(
      V2NIMProvidedServiceType.V2NIM_PROVIDED_SERVICE_USER,
      (core, serviceName, serviceConfig) => new V2NIMUserServiceImpl(core, serviceName, serviceConfig)
    );
    NIMSdk.registerCustomServices(
      V2NIMProvidedServiceType.V2NIM_PROVIDED_SERVICE_SIGNALLING,
      (core, serviceName, serviceConfig) => new V2NIMSignallingServiceImpl(core, serviceName, serviceConfig)
    );
    NECallKitBridge._servicesRegistered = true;
  }

  private removeOwnedCallDelegates(): void {
    for (const delegate of this._callDelegates) {
      NECallEngine.getInstance().removeCallDelegate(delegate);
    }
    this._callDelegates.clear();
  }

  private notifyIncomingBannerAction(callId: string, action: NEIncomingBannerAction): void {
    if (CallState.instance.callId !== callId) {
      return;
    }
    for (const observer of this._floatWindowObservers) {
      observer.tapIncomingBanner?.(action);
    }
  }

  private bridgeError(code: number, message: string): NECallBridgeError {
    const error = new Error(message) as NECallBridgeError;
    error.code = code;
    return error;
  }

  private errorCode(error: Error): number {
    const candidate = error as NECallBridgeError;
    return candidate.code ?? BRIDGE_ERROR_UNSUPPORTED;
  }
}

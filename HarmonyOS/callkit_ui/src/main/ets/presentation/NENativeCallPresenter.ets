// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { media } from '@kit.MediaKit';
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import router from '@ohos.router';
import { CallingBellFeature } from '../impl/CallingBellFeature';
import { CallUILog } from '../utils/CallUILog';
import { INECallPresenter, NECallPresentationState } from './INECallPresenter';

interface NECallingPageReturnTarget {
  index: number;
  name: string;
  path: string;
  routeToken: number;
}

interface NECallingPageRouteParams {
  neCallRouteToken: number;
  neCallCallId: string;
}

export class NECallNativePresentationActions {
  private readonly _beforeOpenCallingPage: () => void;
  private readonly _currentCallId: () => string;

  constructor(beforeOpenCallingPage: () => void, currentCallId: () => string) {
    this._beforeOpenCallingPage = beforeOpenCallingPage;
    this._currentCallId = currentCallId;
  }

  beforeOpenCallingPage(): void {
    this._beforeOpenCallingPage();
  }

  currentCallId(): string {
    return this._currentCallId();
  }
}

export class NENativeCallPresenter implements INECallPresenter {
  private static readonly _instance: NENativeCallPresenter = new NENativeCallPresenter();
  private static readonly _tag: string = 'NENativeCallPresenter';
  private _actions: NECallNativePresentationActions | null = null;
  private _isRinging: boolean = false;
  private _uiContext: UIContext | null = null;
  private _isCallingPageClosedForFloating: boolean = false;
  private _callingPageReturnTarget: NECallingPageReturnTarget | null = null;
  private _callingPageRouteTokenSequence: number = 0;
  private _callingPageRouteToken: number | null = null;
  private _callingPageRouteSessionGeneration: number = 0;
  private _terminalCloseRequestedGeneration: number | null = null;
  private _terminalCloseCompletedGeneration: number | null = null;
  private _pendingCallingPagePushGeneration: number | null = null;
  private _hasActiveRouteSession: boolean = false;

  private constructor() {}

  static getInstance(): NENativeCallPresenter {
    return NENativeCallPresenter._instance;
  }

  setActions(actions: NECallNativePresentationActions): void {
    this._actions = actions;
  }

  setUIContext(uiContext: UIContext): void {
    this._uiContext = uiContext;
  }

  clearRouteContext(expectedGeneration?: number): void {
    if (expectedGeneration !== undefined &&
      expectedGeneration !== this._callingPageRouteSessionGeneration) {
      return;
    }
    this._callingPageRouteSessionGeneration += 1;
    this._hasActiveRouteSession = false;
    this._uiContext = null;
    this._isCallingPageClosedForFloating = false;
    this._callingPageReturnTarget = null;
    this._callingPageRouteToken = null;
    this._terminalCloseRequestedGeneration = null;
    this._terminalCloseCompletedGeneration = null;
    this._pendingCallingPagePushGeneration = null;
  }

  setContext(context: common.Context): void {
    CallingBellFeature.instance.setContext(context);
  }

  setCustomIncomingRingtone(source: media.AVFileDescriptor | string): void {
    CallingBellFeature.instance.setCustomIncomingRingtone(source);
  }

  async onIncoming(state: NECallPresentationState): Promise<void> {
    this.beginPresentation(state);
  }

  async onOutgoing(state: NECallPresentationState): Promise<void> {
    this.beginPresentation(state);
  }

  async onConnected(state: NECallPresentationState): Promise<void> {
    if (state.stopRingtone) {
      await CallingBellFeature.instance.stopRing();
      this._isRinging = false;
    }
  }

  async onEnded(state: NECallPresentationState): Promise<void> {
    const routeSessionGeneration = this._callingPageRouteSessionGeneration;
    if (state.stopRingtone) {
      await CallingBellFeature.instance.stopRing();
      this._isRinging = false;
    }
    if (state.closeCallingPage) {
      if (!this._hasActiveRouteSession ||
        routeSessionGeneration !== this._callingPageRouteSessionGeneration) {
        CallUILog.info(NENativeCallPresenter._tag,
          `closeCallingPage.skip reason=stale_session generation=${routeSessionGeneration}`);
        return;
      }
      let closed = true;
      if (!this._isCallingPageClosedForFloating) {
        closed = this.closeCallingPage();
      } else {
        this._terminalCloseRequestedGeneration = routeSessionGeneration;
        this._terminalCloseCompletedGeneration = routeSessionGeneration;
        CallUILog.info(NENativeCallPresenter._tag,
          'closeCallingPage.skip reason=already_closed_for_floating');
      }
      if (closed) {
        this.clearRouteContext(routeSessionGeneration);
      }
    }
  }

  reset(): void {
    if (this._isRinging) {
      CallingBellFeature.instance.stopRing();
    }
    this._isRinging = false;
  }

  private beginPresentation(state: NECallPresentationState): void {
    if (state.playRingtone) {
      this._isRinging = true;
      CallingBellFeature.instance.startRing();
    }
    if (state.openCallingPage) {
      this.launchCallingPage(state.uiContext);
    }
  }

  launchCallingPage(uiContext?: UIContext): void {
    if (uiContext !== undefined) {
      this._uiContext = uiContext;
    }
    this._callingPageRouteSessionGeneration += 1;
    this._hasActiveRouteSession = true;
    this._callingPageRouteTokenSequence += 1;
    this._callingPageRouteToken = this._callingPageRouteTokenSequence;
    this._callingPageReturnTarget = null;
    this._terminalCloseRequestedGeneration = null;
    this._terminalCloseCompletedGeneration = null;
    this._pendingCallingPagePushGeneration = null;
    this.captureCallingPageReturnTarget(this._callingPageRouteToken);
    this.openCallingPage();
  }

  private openCallingPage(): void {
    const routeSessionGeneration = this._callingPageRouteSessionGeneration;
    const routeToken = this._callingPageRouteToken ?? undefined;
    const callId = this._actions?.currentCallId() ?? '';
    const uiContext = this._uiContext;
    this._isCallingPageClosedForFloating = false;
    this._actions?.beforeOpenCallingPage();
    this._pendingCallingPagePushGeneration = routeSessionGeneration;
    this.pushNamedRoute('callMainPage', 'calling page', routeToken, callId)
      .then((succeeded: boolean) => {
        if (!this._hasActiveRouteSession ||
          routeSessionGeneration !== this._callingPageRouteSessionGeneration) {
          if (succeeded) {
            this.closeStaleCallingPageIfTop(routeToken, uiContext ?? undefined);
          }
          return;
        }
        if (this._pendingCallingPagePushGeneration === routeSessionGeneration) {
          this._pendingCallingPagePushGeneration = null;
        }
        if (succeeded && this._terminalCloseRequestedGeneration === routeSessionGeneration &&
          this.closeCallingPage()) {
          this.clearRouteContext(routeSessionGeneration);
        }
      });
  }

  closeCallingPage(expectedRouteToken?: number): boolean {
    const routeSessionGeneration = this._callingPageRouteSessionGeneration;
    if (!this._hasActiveRouteSession) {
      CallUILog.info(NENativeCallPresenter._tag,
        `closeCallingPage.skip reason=inactive_session generation=${routeSessionGeneration}`);
      return true;
    }
    if (expectedRouteToken !== undefined &&
      expectedRouteToken !== this._callingPageRouteToken) {
      CallUILog.info(NENativeCallPresenter._tag,
        `closeCallingPage.skip reason=stale_route token=${expectedRouteToken}`);
      return false;
    }
    if (this._terminalCloseCompletedGeneration === routeSessionGeneration) {
      CallUILog.info(NENativeCallPresenter._tag,
        `closeCallingPage.skip reason=already_closed generation=${routeSessionGeneration}`);
      return true;
    }
    this._terminalCloseRequestedGeneration = routeSessionGeneration;
    try {
      if (this._callingPageReturnTarget) {
        if (!this.isCallingPageReturnTargetValid()) {
          if (this._pendingCallingPagePushGeneration === routeSessionGeneration) {
            CallUILog.info(NENativeCallPresenter._tag,
              `closeCallingPage.defer generation=${routeSessionGeneration}`);
            return false;
          }
          CallUILog.warn(NENativeCallPresenter._tag,
            'closeCallingPage.skip reason=invalid_return_target');
          return false;
        }
        const targetIndex = this._callingPageReturnTarget.index;
        if (this._uiContext) {
          this._uiContext.getRouter().back(targetIndex);
        } else {
          router.back(targetIndex);
        }
        CallUILog.info(NENativeCallPresenter._tag,
          `closeCallingPage: router.back(${targetIndex}) called`);
        this._terminalCloseCompletedGeneration = routeSessionGeneration;
        return true;
      }
      if (this._pendingCallingPagePushGeneration === routeSessionGeneration) {
        CallUILog.info(NENativeCallPresenter._tag,
          `closeCallingPage.defer generation=${routeSessionGeneration}`);
        return false;
      }
      if (this._uiContext) {
        this._uiContext.getRouter().back();
      } else {
        router.back();
      }
      CallUILog.info(NENativeCallPresenter._tag, 'closeCallingPage: router.back() called');
      this._terminalCloseCompletedGeneration = routeSessionGeneration;
      return true;
    } catch (error) {
      CallUILog.error(NENativeCallPresenter._tag,
        `closeCallingPage: router.back() failed: ${String(error)}`);
      return false;
    }
  }

  launchGroupCallPage(uiContext?: UIContext): void {
    if (uiContext !== undefined) {
      this._uiContext = uiContext;
    }
    this.pushNamedRoute('groupCallLaunchPage', 'group call launch page');
  }

  closeCallingPageForFloating(uiContext?: UIContext): boolean {
    if (uiContext !== undefined) {
      this._uiContext = uiContext;
    }
    if (this._isCallingPageClosedForFloating) {
      CallUILog.info(NENativeCallPresenter._tag,
        'closeCallingPageForFloating.skip reason=already_closed');
      return true;
    }
    try {
      const routerLength = parseInt(
        this._uiContext?.getRouter().getLength() ?? router.getLength(),
        10
      ) || 0;
      CallUILog.info(NENativeCallPresenter._tag,
        `closeCallingPageForFloating routerLength=${routerLength}`);
      if (routerLength <= 1) {
        CallUILog.info(NENativeCallPresenter._tag,
          'closeCallingPageForFloating.skip reason=no_previous_route');
        return false;
      }
      if (this._uiContext) {
        this._uiContext.getRouter().back();
      } else {
        router.back();
      }
      this._isCallingPageClosedForFloating = true;
      CallUILog.info(NENativeCallPresenter._tag, 'closeCallingPageForFloating.success');
      return true;
    } catch (error) {
      CallUILog.error(NENativeCallPresenter._tag,
        `closeCallingPageForFloating failed: ${String(error)}`);
      return false;
    }
  }

  restoreCallingPageFromFloating(): boolean {
    if (!this._hasActiveRouteSession || !this._isCallingPageClosedForFloating) {
      return false;
    }
    const routeToken = this._callingPageRouteToken;
    if (routeToken === null || !this.captureCallingPageReturnTarget(routeToken)) {
      return false;
    }
    this.openCallingPage();
    return true;
  }

  private captureCallingPageReturnTarget(routeToken: number): boolean {
    const previousTarget = this._callingPageReturnTarget;
    try {
      const state = this._uiContext
        ? this._uiContext.getRouter().getState()
        : router.getState();
      this._callingPageReturnTarget = {
        index: state.index,
        name: state.name,
        path: state.path,
        routeToken
      };
      CallUILog.info(NENativeCallPresenter._tag,
        `captureCallingPageReturnTarget index=${state.index}, name=${state.name}, path=${state.path}, ` +
        `routeToken=${routeToken}`);
      return true;
    } catch (error) {
      this._callingPageReturnTarget = previousTarget;
      CallUILog.error(NENativeCallPresenter._tag,
        `captureCallingPageReturnTarget failed: ${String(error)}`);
      return false;
    }
  }

  private isCallingPageReturnTargetValid(): boolean {
    const target = this._callingPageReturnTarget;
    if (!target) {
      return false;
    }
    try {
      const routeLength = parseInt(
        this._uiContext?.getRouter().getLength() ?? router.getLength(),
        10
      ) || 0;
      if (routeLength <= target.index) {
        return false;
      }
      const targetState = this._uiContext
        ? this._uiContext.getRouter().getStateByIndex(target.index)
        : router.getStateByIndex(target.index);
      if (!targetState || targetState.index !== target.index || targetState.name !== target.name) {
        return false;
      }
      for (let index = target.index + 1; index <= routeLength; index++) {
        const callingPageState = this._uiContext
          ? this._uiContext.getRouter().getStateByIndex(index)
          : router.getStateByIndex(index);
        const routeParams = callingPageState?.params as NECallingPageRouteParams | undefined;
        if (routeParams?.neCallRouteToken === target.routeToken) {
          return true;
        }
      }
    } catch (error) {
      CallUILog.error(NENativeCallPresenter._tag,
        `isCallingPageReturnTargetValid failed: ${String(error)}`);
    }
    return false;
  }

  private closeStaleCallingPageIfTop(routeToken?: number, uiContext?: UIContext): void {
    if (routeToken === undefined) {
      return;
    }
    try {
      const state = uiContext
        ? uiContext.getRouter().getState()
        : router.getState();
      const routeParams = state?.params as NECallingPageRouteParams | undefined;
      if (routeParams?.neCallRouteToken !== routeToken) {
        return;
      }
      if (uiContext) {
        uiContext.getRouter().back();
      } else {
        router.back();
      }
      CallUILog.info(NENativeCallPresenter._tag,
        `closeStaleCallingPageIfTop.success routeToken=${routeToken}`);
    } catch (error) {
      CallUILog.error(NENativeCallPresenter._tag,
        `closeStaleCallingPageIfTop failed: ${String(error)}`);
    }
  }

  private pushNamedRoute(
    name: string,
    description: string,
    routeToken?: number,
    callId: string = ''
  ): Promise<boolean> {
    try {
      const route: router.NamedRouterOptions = routeToken === undefined
        ? { name }
        : { name, params: { neCallRouteToken: routeToken, neCallCallId: callId } };
      const result = this._uiContext
        ? this._uiContext.getRouter().pushNamedRoute(route)
        : router.pushNamedRoute(route);
      return result.then((): boolean => true).catch((error: Error): boolean => {
          CallUILog.error(NENativeCallPresenter._tag,
            `open ${description} failed: ${String(error)}`);
          return false;
        });
    } catch (error) {
      CallUILog.error(NENativeCallPresenter._tag,
        `open ${description} exception: ${String(error)}`);
      return Promise.resolve(false);
    }
  }
}

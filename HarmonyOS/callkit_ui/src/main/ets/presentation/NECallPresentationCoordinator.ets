// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { media } from '@kit.MediaKit';
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { NECallPresentationMode } from '../api/NECallKitBridgeModels';
import { INECallPresenter, NECallPresentationState } from './INECallPresenter';
import { NEHostManagedCallPresenter } from './NEHostManagedCallPresenter';
import { NECallNativePresentationActions, NENativeCallPresenter } from './NENativeCallPresenter';

export class NECallPresentationCoordinator {
  private static readonly _instance: NECallPresentationCoordinator =
    new NECallPresentationCoordinator();
  private readonly _nativePresenter: NENativeCallPresenter = NENativeCallPresenter.getInstance();
  private readonly _hostPresenter: NEHostManagedCallPresenter = NEHostManagedCallPresenter.getInstance();
  private _presentationMode: NECallPresentationMode = NECallPresentationMode.NATIVE;
  private _currentPresenter: INECallPresenter = NENativeCallPresenter.getInstance();

  private constructor() {}

  static getInstance(): NECallPresentationCoordinator {
    return NECallPresentationCoordinator._instance;
  }

  get presentationMode(): NECallPresentationMode {
    return this._presentationMode;
  }

  setNativeActions(actions: NECallNativePresentationActions): void {
    this._nativePresenter.setActions(actions);
  }

  setNativeContext(context: common.Context): void {
    this._nativePresenter.setContext(context);
  }

  setNativeUIContext(uiContext: UIContext): void {
    this._nativePresenter.setUIContext(uiContext);
  }

  clearNativeRouteContext(expectedGeneration?: number): void {
    this._nativePresenter.clearRouteContext(expectedGeneration);
  }

  openNativeCallingPage(uiContext?: UIContext): void {
    this._nativePresenter.launchCallingPage(uiContext);
  }

  closeNativeCallingPage(expectedRouteToken?: number): boolean {
    return this._nativePresenter.closeCallingPage(expectedRouteToken);
  }

  openNativeGroupCallPage(uiContext?: UIContext): void {
    this._nativePresenter.launchGroupCallPage(uiContext);
  }

  closeNativeCallingPageForFloating(uiContext?: UIContext): boolean {
    return this._nativePresenter.closeCallingPageForFloating(uiContext);
  }

  restoreNativeCallingPageFromFloating(): boolean {
    return this._nativePresenter.restoreCallingPageFromFloating();
  }

  setCustomIncomingRingtone(source: media.AVFileDescriptor | string): void {
    this._nativePresenter.setCustomIncomingRingtone(source);
  }

  setPresentationMode(mode: NECallPresentationMode): void {
    if (this._presentationMode === mode) {
      return;
    }
    this._currentPresenter.reset();
    this._presentationMode = mode;
    this._currentPresenter = mode === NECallPresentationMode.HOST_MANAGED
      ? this._hostPresenter
      : this._nativePresenter;
  }

  async onIncoming(state: NECallPresentationState): Promise<void> {
    await this._currentPresenter.onIncoming(state);
  }

  async onOutgoing(state: NECallPresentationState): Promise<void> {
    await this._currentPresenter.onOutgoing(state);
  }

  async onConnected(state: NECallPresentationState): Promise<void> {
    await this._currentPresenter.onConnected(state);
  }

  async onEnded(state: NECallPresentationState): Promise<void> {
    const presenter = this._currentPresenter;
    await presenter.onEnded(state);
    presenter.reset();
  }

  resetToNative(): void {
    this._currentPresenter.reset();
    this._nativePresenter.clearRouteContext();
    this._presentationMode = NECallPresentationMode.NATIVE;
    this._currentPresenter = this._nativePresenter;
    this._currentPresenter.reset();
  }
}

// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { window } from '@kit.ArkUI';
import { FloatWindowTrigger } from '../impl/FloatWindowTrigger';

const AUDIO_FLOAT_WINDOW_ROUTE_NAME = 'audioFloatWindowPage';

export enum NECallFloatingRestoreSource {
  IN_APP_FLOAT = 'inAppFloat',
  SYSTEM_PIP = 'systemPip'
}

export interface INECallFloatingRouteAdapter {
  readonly syncCallTypeWhileFloating: boolean;
  readonly loadAudioFloatWindowContent?: (subWin: window.Window) => Promise<void>;
  onFloatingStarted(callId: string, trigger: FloatWindowTrigger): void;
  onRestoreRequested(callId: string, source: NECallFloatingRestoreSource): void;
  onRestoreCompleted(callId: string, source: NECallFloatingRestoreSource): void;
  onSystemPipStopped(callId: string): void;
}

export class NENativeCallFloatingRouteAdapter implements INECallFloatingRouteAdapter {
  readonly syncCallTypeWhileFloating: boolean = false;
  private readonly _started: (callId: string, trigger: FloatWindowTrigger) => void;
  private readonly _restore: (callId: string, source: NECallFloatingRestoreSource) => void;
  private readonly _systemStopped: (callId: string) => void;

  constructor(
    started: (callId: string, trigger: FloatWindowTrigger) => void,
    restore: (callId: string, source: NECallFloatingRestoreSource) => void,
    systemStopped: (callId: string) => void
  ) {
    this._started = started;
    this._restore = restore;
    this._systemStopped = systemStopped;
  }

  onFloatingStarted(callId: string, trigger: FloatWindowTrigger): void {
    this._started(callId, trigger);
  }

  onRestoreRequested(callId: string, source: NECallFloatingRestoreSource): void {
    this._restore(callId, source);
  }

  onRestoreCompleted(_callId: string, _source: NECallFloatingRestoreSource): void {
  }

  onSystemPipStopped(callId: string): void {
    this._systemStopped(callId);
  }
}

export class NEHostCallFloatingRouteAdapter implements INECallFloatingRouteAdapter {
  readonly syncCallTypeWhileFloating: boolean = true;
  readonly loadAudioFloatWindowContent: (subWin: window.Window) => Promise<void>;
  private readonly _started: (callId: string, trigger: FloatWindowTrigger) => void;
  private readonly _restore: (callId: string, source: NECallFloatingRestoreSource) => void;
  private readonly _restoreCompleted: (callId: string, source: NECallFloatingRestoreSource) => void;
  private readonly _systemStopped: (callId: string) => void;

  constructor(
    started: (callId: string, trigger: FloatWindowTrigger) => void,
    restore: (callId: string, source: NECallFloatingRestoreSource) => void,
    restoreCompleted: (callId: string, source: NECallFloatingRestoreSource) => void,
    systemStopped: (callId: string) => void
  ) {
    this._started = started;
    this._restore = restore;
    this._restoreCompleted = restoreCompleted;
    this._systemStopped = systemStopped;
    this.loadAudioFloatWindowContent = async (subWin: window.Window): Promise<void> => {
      await import('../pages/AudioFloatWindowPage');
      await subWin.loadContentByName(AUDIO_FLOAT_WINDOW_ROUTE_NAME);
    };
  }

  onFloatingStarted(callId: string, trigger: FloatWindowTrigger): void {
    this._started(callId, trigger);
  }

  onRestoreRequested(callId: string, source: NECallFloatingRestoreSource): void {
    this._restore(callId, source);
  }

  onRestoreCompleted(callId: string, source: NECallFloatingRestoreSource): void {
    this._restoreCompleted(callId, source);
  }

  onSystemPipStopped(callId: string): void {
    this._systemStopped(callId);
  }
}

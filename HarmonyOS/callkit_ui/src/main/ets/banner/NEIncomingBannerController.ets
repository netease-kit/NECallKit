// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { CallUILog } from '../utils/CallUILog';
import {
  CallerInfo,
  IncomingCallBannerContentLoader,
  IncomingCallBannerWidget
} from '../widget/IncomingCallBannerWidget';
import {
  INEIncomingBannerActionAdapter,
  NEIncomingBannerAction,
  NEIncomingBannerActionOutcome
} from './NEIncomingBannerActionAdapter';

export interface NEIncomingBannerSnapshot {
  callId: string;
  callerInfo: CallerInfo;
  context: Context;
}

export enum NEIncomingBannerShowResult {
  SHOWN = 0,
  IDEMPOTENT = 1,
  BUSY = 2
}

export class NEIncomingBannerController {
  private static readonly _instance: NEIncomingBannerController = new NEIncomingBannerController();
  private static readonly _tag: string = 'NEIncomingBannerController';

  private _widget: IncomingCallBannerWidget | null = null;
  private _callId: string = '';
  private _visible: boolean = false;
  private _actionAdapter: INEIncomingBannerActionAdapter | null = null;
  private _actionInProgress: boolean = false;
  private _dismissPromise: Promise<void> | null = null;

  private constructor() {
  }

  static getInstance(): NEIncomingBannerController {
    return NEIncomingBannerController._instance;
  }

  async show(
    snapshot: NEIncomingBannerSnapshot,
    actionAdapter: INEIncomingBannerActionAdapter,
    contentLoader?: IncomingCallBannerContentLoader
  ): Promise<NEIncomingBannerShowResult> {
    if (this._dismissPromise) {
      await this._dismissPromise;
    }
    if (snapshot.callId.length === 0) {
      throw new Error('Cannot show an incoming banner without a callId');
    }
    if (this._visible) {
      if (snapshot.callId === this._callId) {
        return NEIncomingBannerShowResult.IDEMPOTENT;
      }
      return NEIncomingBannerShowResult.BUSY;
    }

    const widget = new IncomingCallBannerWidget(snapshot.context);
    this._widget = widget;
    this._callId = snapshot.callId;
    this._visible = true;
    this._actionAdapter = actionAdapter;

    try {
      await widget.show(
        snapshot.callerInfo,
        () => this.dispatchAction(snapshot.callId, NEIncomingBannerAction.ACCEPT),
        () => this.dispatchAction(snapshot.callId, NEIncomingBannerAction.REJECT),
        () => this.dispatchAction(snapshot.callId, NEIncomingBannerAction.OPEN),
        contentLoader
      );
      if (!widget.isShowing()) {
        throw new Error('Incoming banner window was not created');
      }
      return NEIncomingBannerShowResult.SHOWN;
    } catch (error) {
      if (this._widget === widget && this._callId === snapshot.callId) {
        await this.dismiss(snapshot.callId, 'showFailed', actionAdapter);
      }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async dismiss(
    callId?: string,
    reason: string = 'explicit',
    expectedAdapter?: INEIncomingBannerActionAdapter
  ): Promise<boolean> {
    if (this._dismissPromise) {
      await this._dismissPromise;
      return false;
    }
    if (!this._visible) {
      return false;
    }
    if (callId !== undefined && callId.length > 0 && this._callId !== callId) {
      return false;
    }
    if (expectedAdapter !== undefined && this._actionAdapter !== expectedAdapter) {
      return false;
    }

    const activeCallId = this._callId;
    const widget = this._widget;
    const dismissPromise = widget ? widget.dismiss() : Promise.resolve();
    this._visible = false;
    this._actionInProgress = false;
    this._actionAdapter = null;
    this._dismissPromise = dismissPromise;
    try {
      await dismissPromise;
    } finally {
      if (this._dismissPromise === dismissPromise) {
        this._dismissPromise = null;
      }
    }
    if (this._callId !== activeCallId || this._widget !== widget) {
      return false;
    }
    CallUILog.info(NEIncomingBannerController._tag,
      `dismissIncomingBanner callId=${activeCallId} reason=${reason}`);
    this.clearState();
    return true;
  }

  isVisible(callId?: string): boolean {
    if (!this._visible) {
      return false;
    }
    return callId === undefined || callId.length === 0 || callId === this._callId;
  }

  currentCallId(): string {
    return this._callId;
  }

  private dispatchAction(callId: string, action: NEIncomingBannerAction): void {
    this.handleAction(callId, action).catch((error: Error) => {
      CallUILog.error(NEIncomingBannerController._tag,
        `banner action failed callId=${callId} action=${action} error=${error.message}`);
    });
  }

  private async handleAction(callId: string, action: NEIncomingBannerAction): Promise<void> {
    if (this._callId !== callId) {
      return;
    }
    if (this._actionInProgress) {
      return;
    }
    const actionAdapter = this._actionAdapter;
    if (!actionAdapter) {
      return;
    }
    this._actionInProgress = true;

    let outcome = NEIncomingBannerActionOutcome.DISMISS;
    try {
      outcome = await actionAdapter.performAction(callId, action);
    } catch (error) {
      CallUILog.error(NEIncomingBannerController._tag,
        `perform banner action failed callId=${callId} action=${action} error=${String(error)}`);
    }
    if (this._callId !== callId || this._actionAdapter !== actionAdapter) {
      return;
    }
    const dismissed = await this.dismiss(callId, `action_${action}`, actionAdapter);
    if (dismissed) {
      actionAdapter.afterDismiss(callId, action, outcome);
    }
  }

  private clearState(): void {
    this._widget = null;
    this._callId = '';
    this._visible = false;
    this._actionAdapter = null;
    this._actionInProgress = false;
  }
}

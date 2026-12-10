// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

export enum NEIncomingBannerAction {
  ACCEPT = 'accept',
  REJECT = 'reject',
  OPEN = 'open'
}

export enum NEIncomingBannerActionOutcome {
  DISMISS = 0,
  DISMISS_AND_OPEN = 1
}

export interface INEIncomingBannerActionAdapter {
  performAction(
    callId: string,
    action: NEIncomingBannerAction
  ): Promise<NEIncomingBannerActionOutcome>;

  afterDismiss(
    callId: string,
    action: NEIncomingBannerAction,
    outcome: NEIncomingBannerActionOutcome
  ): void;
}

export class NENativeIncomingBannerActionAdapter implements INEIncomingBannerActionAdapter {
  private readonly _accept: () => Promise<boolean>;
  private readonly _reject: () => Promise<void>;
  private readonly _open: () => void;

  constructor(
    accept: () => Promise<boolean>,
    reject: () => Promise<void>,
    open: () => void
  ) {
    this._accept = accept;
    this._reject = reject;
    this._open = open;
  }

  async performAction(
    _callId: string,
    action: NEIncomingBannerAction
  ): Promise<NEIncomingBannerActionOutcome> {
    if (action === NEIncomingBannerAction.ACCEPT) {
      const accepted = await this._accept();
      return accepted
        ? NEIncomingBannerActionOutcome.DISMISS_AND_OPEN
        : NEIncomingBannerActionOutcome.DISMISS;
    }
    if (action === NEIncomingBannerAction.REJECT) {
      await this._reject();
      return NEIncomingBannerActionOutcome.DISMISS;
    }
    if (action === NEIncomingBannerAction.OPEN) {
      return NEIncomingBannerActionOutcome.DISMISS_AND_OPEN;
    }
    return NEIncomingBannerActionOutcome.DISMISS;
  }

  afterDismiss(
    _callId: string,
    _action: NEIncomingBannerAction,
    outcome: NEIncomingBannerActionOutcome
  ): void {
    if (outcome === NEIncomingBannerActionOutcome.DISMISS_AND_OPEN) {
      this._open();
    }
  }
}

export class NEHostIncomingBannerActionAdapter implements INEIncomingBannerActionAdapter {
  private readonly _notify: (callId: string, action: NEIncomingBannerAction) => void;

  constructor(notify: (callId: string, action: NEIncomingBannerAction) => void) {
    this._notify = notify;
  }

  async performAction(
    callId: string,
    action: NEIncomingBannerAction
  ): Promise<NEIncomingBannerActionOutcome> {
    this._notify(callId, action);
    return NEIncomingBannerActionOutcome.DISMISS;
  }

  afterDismiss(
    _callId: string,
    _action: NEIncomingBannerAction,
    _outcome: NEIncomingBannerActionOutcome
  ): void {
  }
}

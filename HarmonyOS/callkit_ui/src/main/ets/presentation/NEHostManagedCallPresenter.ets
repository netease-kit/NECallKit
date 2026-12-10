// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { INECallPresenter, NECallPresentationState } from './INECallPresenter';

export class NEHostManagedCallPresenter implements INECallPresenter {
  private static readonly _instance: NEHostManagedCallPresenter = new NEHostManagedCallPresenter();

  private constructor() {}

  static getInstance(): NEHostManagedCallPresenter {
    return NEHostManagedCallPresenter._instance;
  }

  async onIncoming(_state: NECallPresentationState): Promise<void> {}

  async onOutgoing(_state: NECallPresentationState): Promise<void> {}

  async onConnected(_state: NECallPresentationState): Promise<void> {}

  async onEnded(_state: NECallPresentationState): Promise<void> {}

  reset(): void {}
}

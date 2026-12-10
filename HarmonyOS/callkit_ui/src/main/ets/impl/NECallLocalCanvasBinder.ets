// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { NECallEngine, NECallType, NEErrorCode, NERtcConstants } from '@yunxin/callkit';
import common from '@ohos.app.ability.common';
import { NECallFloatingController } from '../floating/NECallFloatingController';
import { CallUILog } from '../utils/CallUILog';
import { PermissionUtils } from '../utils/PermissionUtils';

export class NECallLocalCanvasBinder {
  private static readonly instance: NECallLocalCanvasBinder = new NECallLocalCanvasBinder();
  private static readonly tag: string = 'NECallLocalCanvasBinder';
  private context: common.Context | null = null;
  private readonly floatingController: NECallFloatingController = NECallFloatingController.getInstance();

  private constructor() {
  }

  static getInstance(): NECallLocalCanvasBinder {
    return NECallLocalCanvasBinder.instance;
  }

  async setupLocalView(viewId: string, shouldApply?: () => boolean): Promise<void> {
    CallUILog.info(NECallLocalCanvasBinder.tag, `setupLocalView(viewId:${viewId})`);
    if ((shouldApply !== undefined && !shouldApply()) ||
      this.floatingController.shouldKeepVideoCanvas(viewId)) {
      CallUILog.info(NECallLocalCanvasBinder.tag,
        'setupLocalView skipped while system PiP owns the video canvas');
      return;
    }

    const canvas: NERtcConstants.NERtcVideoCanvas = {
      canvasId: viewId,
      scalingMode: NERtcConstants.NERtcVideoScalingMode.kNERtcVideoScaleCropFill
    };
    if (viewId.length > 0) {
      const code = await PermissionUtils.requestMediaPermissions(this.context!, NECallType.VIDEO);
      if (code !== NEErrorCode.SUCCESS) {
        CallUILog.error(NECallLocalCanvasBinder.tag, 'call: video permission denied');
      }
    }
    if ((shouldApply !== undefined && !shouldApply()) ||
      this.floatingController.shouldKeepVideoCanvas(viewId)) {
      CallUILog.info(NECallLocalCanvasBinder.tag,
        `setupLocalView skipped stale or non-owning request, viewId=${viewId}`);
      return;
    }
    NECallEngine.getInstance().setupLocalView(canvas);
  }

  setContext(context: common.Context): void {
    this.context = context;
  }
}

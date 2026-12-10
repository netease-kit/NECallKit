// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { window } from '@kit.ArkUI';
import { CallUILog } from '../utils/CallUILog';
import {
  AUDIO_FLOAT_WINDOW_NAME,
  FloatWindowManager
} from './FloatWindowManager';
import {
  FloatWindowConstants,
  FloatWindowPosition,
  FloatWindowUtils
} from '../utils/FloatWindowUtils';

const TAG = 'AudioFloatWindowContent';

@Component
export struct AudioFloatWindowContent {
  @StorageProp('float_start_time') startTime: number = 0;
  @StorageProp('float_top_safe_area') topSafeArea: number = 0;
  @StorageProp('float_bottom_safe_area') bottomSafeArea: number = 0;

  @State callDuration: string = '00:00';
  private timerInterval: number = -1;
  private panOption: PanGestureOptions = new PanGestureOptions({ direction: PanDirection.All });
  private floatWin: window.Window | null = null;
  private windowPosition: FloatWindowPosition = { x: 0, y: 0 };
  private isDragging: boolean = false;

  aboutToAppear(): void {
    try {
      this.floatWin = window.findWindow(AUDIO_FLOAT_WINDOW_NAME);
    } catch (e) {
      this.floatWin = null;
    }
    const pos = FloatWindowManager.getInstance().getWindowPosition();
    this.windowPosition = { x: pos.x, y: pos.y };
    this.startTimer();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  private startTimer(): void {
    this.updateDuration();
    this.timerInterval = setInterval(() => {
      this.updateDuration();
    }, 1000) as number;
  }

  private stopTimer(): void {
    if (this.timerInterval !== -1) {
      clearInterval(this.timerInterval);
      this.timerInterval = -1;
    }
  }

  private updateDuration(): void {
    if (this.startTime > 0) {
      const elapsed = Math.max(0, Math.floor(Date.now() / 1000) - this.startTime);
      const minutes = Math.floor(elapsed / 60);
      const seconds = elapsed % 60;
      this.callDuration = `${minutes.toString().padStart(2, '0')}:${seconds.toString().padStart(2, '0')}`;
    } else {
      this.callDuration = '通话中';
    }
  }

  build() {
    Column() {
      Image($r('app.media.ic_float_audio'))
        .width(35)
        .height(35)
        .margin({ top: 12 })
      Text(this.callDuration)
        .fontSize(12)
        .fontColor('#29CC85')
        .fontWeight(FontWeight.Medium)
        .margin({ top: 6 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.White)
    .borderRadius(FloatWindowConstants.FLOAT_WIN_BORDER_RADIUS)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Center)
    .shadow({
      radius: 12,
      color: 'rgba(0, 0, 0, 0.15)',
      offsetX: 0,
      offsetY: 4
    })
    .gesture(
      PanGesture(this.panOption)
        .onActionStart(() => {
          this.isDragging = true;
          if (!this.floatWin) {
            try {
              this.floatWin = window.findWindow(AUDIO_FLOAT_WINDOW_NAME);
            } catch (e) {
              this.floatWin = null;
            }
          }
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.floatWin) {
            FloatWindowUtils.dragToMove(
              event,
              this.floatWin,
              this.windowPosition,
              this.topSafeArea,
              this.bottomSafeArea
            );
            FloatWindowManager.getInstance().updateWindowPosition(this.windowPosition.x, this.windowPosition.y);
          }
        })
        .onActionEnd(() => {
          this.isDragging = false;
          FloatWindowManager.getInstance().performEdgeSnap();
          const pos = FloatWindowManager.getInstance().getWindowPosition();
          this.windowPosition = { x: pos.x, y: pos.y };
        })
    )
    .onClick(() => {
      CallUILog.info(TAG, `audioFloatWindow.tap dragging=${this.isDragging}`);
      if (!this.isDragging) {
        FloatWindowManager.getInstance().onFloatWindowTapped();
      }
    })
  }
}

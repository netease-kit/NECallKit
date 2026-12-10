// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { display, window } from '@kit.ArkUI';
import { CallUILog } from './CallUILog';

const TAG = 'FloatWindowUtils';

export interface FloatWindowPosition {
  x: number;
  y: number;
}

export class FloatWindowConstants {
  static readonly AUDIO_FLOAT_WIN_WIDTH: number = 72;
  static readonly AUDIO_FLOAT_WIN_HEIGHT: number = 72;
  static readonly FLOAT_WIN_BORDER_RADIUS: number = 12;
  static readonly FLOAT_WIN_MARGIN: number = 16;
  static readonly INIT_POSITION_Y: number = 200;
  static readonly CHANGE_FOCUS_DELAY: number = 100;
}

export class FloatWindowUtils {
  static getScreenWidth(): number {
    return display.getDefaultDisplaySync().width;
  }

  static getScreenHeight(): number {
    return display.getDefaultDisplaySync().height;
  }

  static vp2px(vp: number): number {
    const density = display.getDefaultDisplaySync().densityPixels;
    return Math.ceil(vp * density);
  }

  static dragToMove(
    event: GestureEvent,
    floatWin: window.Window,
    position: FloatWindowPosition,
    topSafeArea: number,
    bottomSafeArea: number
  ): void {
    const screenHeight = FloatWindowUtils.getScreenHeight();
    const winHeight = floatWin.getWindowProperties().windowRect.height;
    const bottomY = screenHeight - bottomSafeArea - winHeight;

    position.x += event.offsetX;
    if (position.y > topSafeArea && position.y < bottomY) {
      position.y += event.offsetY;
    } else if (position.y <= topSafeArea && event.offsetY > 0) {
      position.y += event.offsetY;
    } else if (position.y >= bottomY && event.offsetY < 0) {
      position.y += event.offsetY;
    }

    const screenWidth = FloatWindowUtils.getScreenWidth();
    const winWidth = floatWin.getWindowProperties().windowRect.width;
    position.x = Math.max(0, Math.min(position.x, screenWidth - winWidth));
    position.y = Math.max(topSafeArea, Math.min(position.y, bottomY));
    try {
      floatWin.moveWindowTo(position.x, position.y);
    } catch (e) {
      CallUILog.error(TAG, `dragToMove error: ${String(e)}`);
    }
  }

  static edgeDetermination(floatWin: window.Window, position: FloatWindowPosition): void {
    const screenWidth = FloatWindowUtils.getScreenWidth();
    const winWidth = floatWin.getWindowProperties().windowRect.width;
    if (position.x + winWidth / 2 < screenWidth / 2) {
      position.x = 0;
    } else {
      position.x = screenWidth - winWidth;
    }
    try {
      floatWin.moveWindowTo(position.x, position.y);
      CallUILog.debug(TAG, `edgeDetermination moved to (${position.x}, ${position.y})`);
    } catch (e) {
      CallUILog.error(TAG, `edgeDetermination error: ${String(e)}`);
    }
  }

  static changeFocusToMain(windowStage: window.WindowStage, subWindowName: string): void {
    setTimeout(() => {
      try {
        const subWin = window.findWindow(subWindowName);
        const subWindowId = subWin.getWindowProperties().id;
        const mainWindowId = windowStage.getMainWindowSync().getWindowProperties().id;
        window.shiftAppWindowFocus(subWindowId, mainWindowId);
      } catch (e) {
        CallUILog.error(TAG, `changeFocusToMain error: ${String(e)}`);
      }
    }, FloatWindowConstants.CHANGE_FOCUS_DELAY);
  }

  static async getStatusBarHeight(mainWindow: window.Window): Promise<number> {
    try {
      const avoidArea = await mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      return avoidArea.topRect.height;
    } catch (e) {
      CallUILog.error(TAG, `getStatusBarHeight error: ${String(e)}`);
      return 0;
    }
  }

  static async getNavigationBarHeight(mainWindow: window.Window): Promise<number> {
    try {
      const avoidArea = await mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      return avoidArea.bottomRect.height;
    } catch (e) {
      CallUILog.error(TAG, `getNavigationBarHeight error: ${String(e)}`);
      return 0;
    }
  }
}

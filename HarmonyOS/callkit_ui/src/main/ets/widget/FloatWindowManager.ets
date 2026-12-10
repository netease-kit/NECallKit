// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { display, window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { CallState } from '../impl/CallState';
import { FloatWindowTrigger } from '../impl/FloatWindowTrigger';
import { CallUILog } from '../utils/CallUILog';
import { FloatWindowConstants, FloatWindowPosition, FloatWindowUtils } from '../utils/FloatWindowUtils';
import { BannerWindowStore } from './IncomingCallBannerWidget';

const TAG = 'FloatWindowManager';
export const AUDIO_FLOAT_WINDOW_NAME = 'callkit_audio_float';
const DEFAULT_AUDIO_FLOAT_WINDOW_PAGE = 'pages/AudioFloatWindowPage';

export type AudioFloatWindowContentLoader = (subWin: window.Window) => Promise<void>;

export class AudioFloatWindowCallbackStore {
  static onTap: (() => void) | null = null;

  static clear(): void {
    AudioFloatWindowCallbackStore.onTap = null;
  }
}

export class FloatWindowManager {
  private static inst: FloatWindowManager | null = null;
  private floatWin: window.Window | null = null;
  private windowStage: window.WindowStage | null = null;
  private windowPosition: FloatWindowPosition = { x: 0, y: 0 };
  private topSafeArea: number = 0;
  private bottomSafeArea: number = 0;
  private isStarting: boolean = false;
  private audioFloatWindowPage: string = DEFAULT_AUDIO_FLOAT_WINDOW_PAGE;
  private restoreCallback: (() => void) | null = null;

  private constructor() {}

  static getInstance(): FloatWindowManager {
    if (!FloatWindowManager.inst) {
      FloatWindowManager.inst = new FloatWindowManager();
    }
    return FloatWindowManager.inst;
  }

  setRestoreCallback(callback: () => void): void {
    this.restoreCallback = callback;
  }

  setAudioFloatWindowPage(pagePath: string): void {
    if (pagePath.length > 0) {
      this.audioFloatWindowPage = pagePath;
    }
  }

  setAudioFloatWindowContentPath(contentPath: string): void {
    this.setAudioFloatWindowPage(contentPath);
  }

  private async loadAudioFloatWindowContent(
    subWin: window.Window,
    contentLoader?: AudioFloatWindowContentLoader
  ): Promise<void> {
    if (contentLoader) {
      await contentLoader(subWin);
      return;
    }
    await subWin.setUIContent(this.audioFloatWindowPage, null);
  }

  isFloatWindowShowing(): boolean {
    return this.floatWin !== null;
  }

  getWindowPosition(): FloatWindowPosition {
    return this.windowPosition;
  }

  getTopSafeArea(): number {
    return this.topSafeArea;
  }

  getBottomSafeArea(): number {
    return this.bottomSafeArea;
  }

  async showFloatWindow(
    context: common.Context,
    trigger: FloatWindowTrigger,
    contentLoader?: AudioFloatWindowContentLoader
  ): Promise<boolean> {
    if (this.floatWin) {
      CallUILog.info(TAG, `floatWindow.start.request trigger=${trigger}, already showing`);
      return true;
    }
    if (this.isStarting) {
      CallUILog.info(TAG, `floatWindow.start.request trigger=${trigger}, already starting`);
      return false;
    }

    let createdWin: window.Window | null = null;
    this.isStarting = true;
    try {
      const windowStage = BannerWindowStore.windowStage ??
        (context as common.UIAbilityContext).windowStage;
      if (!windowStage) {
        CallUILog.error(TAG, `floatWindow.start.failed trigger=${trigger}, windowStage not set`);
        return false;
      }
      this.windowStage = windowStage;

      const winWidthVp = FloatWindowConstants.AUDIO_FLOAT_WIN_WIDTH;
      const winHeightVp = FloatWindowConstants.AUDIO_FLOAT_WIN_HEIGHT;
      const density = display.getDefaultDisplaySync().densityPixels;
      const winWidthPx = Math.ceil(winWidthVp * density);
      const winHeightPx = Math.ceil(winHeightVp * density);

      const mainWindow = await windowStage.getMainWindow();
      const props = mainWindow.getWindowProperties();
      const screenWidth = props.windowRect.width;
      this.topSafeArea = await FloatWindowUtils.getStatusBarHeight(mainWindow);
      this.bottomSafeArea = await FloatWindowUtils.getNavigationBarHeight(mainWindow);

      AppStorage.setOrCreate('float_top_safe_area', this.topSafeArea);
      AppStorage.setOrCreate('float_bottom_safe_area', this.bottomSafeArea);
      AppStorage.setOrCreate('float_start_time', CallState.instance.startTime);

      AudioFloatWindowCallbackStore.onTap = () => {
        this.onFloatWindowTapped();
      };

      const subWin = await windowStage.createSubWindow(AUDIO_FLOAT_WINDOW_NAME);
      if (!subWin) {
        CallUILog.error(TAG, `floatWindow.start.failed trigger=${trigger}, createSubWindow returned null`);
        AudioFloatWindowCallbackStore.clear();
        return false;
      }
      createdWin = subWin;
      this.floatWin = subWin;

      await this.loadAudioFloatWindowContent(subWin, contentLoader);
      await subWin.setWindowBackgroundColor('#00000000');
      await subWin.resize(winWidthPx, winHeightPx);

      const marginPx = Math.ceil(FloatWindowConstants.FLOAT_WIN_MARGIN * density);
      const initYPx = this.topSafeArea + Math.ceil(FloatWindowConstants.INIT_POSITION_Y * density);
      this.windowPosition = {
        x: screenWidth - winWidthPx - marginPx,
        y: initYPx
      };
      AppStorage.setOrCreate('float_position_x', this.windowPosition.x);
      AppStorage.setOrCreate('float_position_y', this.windowPosition.y);

      await subWin.moveWindowTo(this.windowPosition.x, this.windowPosition.y);
      await subWin.showWindow();
      FloatWindowUtils.changeFocusToMain(windowStage, AUDIO_FLOAT_WINDOW_NAME);
      CallUILog.info(TAG, `floatWindow.start.success trigger=${trigger}, position=(${this.windowPosition.x},${this.windowPosition.y})`);
      return true;
    } catch (e) {
      CallUILog.error(TAG, `floatWindow.start.failed trigger=${trigger}, error=${String(e)}`);
      if (createdWin) {
        try {
          await createdWin.destroyWindow();
        } catch (destroyErr) {
          CallUILog.warn(TAG, `floatWindow.start.cleanup failed: ${String(destroyErr)}`);
        }
      }
      this.floatWin = null;
      this.windowStage = null;
      AudioFloatWindowCallbackStore.clear();
      return false;
    } finally {
      this.isStarting = false;
    }
  }

  updateWindowPosition(x: number, y: number): void {
    this.windowPosition.x = x;
    this.windowPosition.y = y;
    AppStorage.setOrCreate('float_position_x', x);
    AppStorage.setOrCreate('float_position_y', y);
  }

  performEdgeSnap(): void {
    if (!this.floatWin) {
      return;
    }
    FloatWindowUtils.edgeDetermination(this.floatWin, this.windowPosition);
    AppStorage.setOrCreate('float_position_x', this.windowPosition.x);
    AppStorage.setOrCreate('float_position_y', this.windowPosition.y);
    if (this.windowStage) {
      FloatWindowUtils.changeFocusToMain(this.windowStage, AUDIO_FLOAT_WINDOW_NAME);
    }
  }

  async hideFloatWindow(reason: string): Promise<void> {
    if (!this.floatWin) {
      CallUILog.info(TAG, `floatWindow.stop.skip reason=${reason}, window=null`);
      return;
    }
    CallUILog.info(TAG, `floatWindow.stop reason=${reason}`);
    try {
      await this.floatWin.destroyWindow();
      CallUILog.info(TAG, `floatWindow.stop.success reason=${reason}`);
    } catch (e) {
      CallUILog.error(TAG, `floatWindow.stop.failed reason=${reason}, error=${String(e)}`);
    } finally {
      this.floatWin = null;
      this.windowStage = null;
      AudioFloatWindowCallbackStore.clear();
    }
  }

  onFloatWindowTapped(): void {
    CallUILog.info(TAG,
      `floatWindow.restore.request callback=${this.restoreCallback ? 'set' : 'null'}, showing=${this.floatWin !== null}, position=(${this.windowPosition.x},${this.windowPosition.y})`);
    this.restoreCallback?.();
  }
}

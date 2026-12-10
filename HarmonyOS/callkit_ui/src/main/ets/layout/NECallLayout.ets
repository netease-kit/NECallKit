// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { BuilderNode, FrameNode, NodeController, UIContext } from '@kit.ArkUI';
import { NECallEngineStatus, NECallType } from '@yunxin/callkit';
import { NERtcVideoView } from '@nertc/nertc_sdk';
import { CallManager } from '../impl/CallManager';
import { NECallRenderConfig, NECallRenderConfigHolder } from '../impl/NECallRenderConfig';
import { NECallLocalCanvasBinder } from '../impl/NECallLocalCanvasBinder';
import { CallUILog } from '../utils/CallUILog';
import {
  INECallLayoutStateProvider,
  NECallLayoutSnapshot,
  NECallLayoutStateObserver,
  NEDefaultCallLayoutStateProvider
} from './NECallLayoutStateProvider';

const CALL_LAYOUT_LOCAL_CANVAS_ID: string = 'necall_layout_local_canvas';
const CALL_LAYOUT_REMOTE_CANVAS_ID: string = 'necall_layout_remote_canvas';
const CALL_LAYOUT_CONNECTED_BIG_CANVAS_ID: string = 'necall_layout_connected_big_canvas';
const CALL_LAYOUT_CONNECTED_SMALL_CANVAS_ID: string = 'necall_layout_connected_small_canvas';
let nextCallLayoutCanvasOwnerId: number = 0;
let activeCallLayoutInstance: NECallLayout | null = null;
let activeCallLayoutCanvasOwnerId: number = 0;
const CALL_LAYOUT_AVATAR_COLORS: string[] = [
  '#60CFA7', '#53C3F3', '#537FF4', '#854FE2', '#BE65D9', '#E9749D', '#F9B751'
];

let loggedRenderConfig: boolean = false;

function getCallUIConfig(): NECallRenderConfig {
  const config: NECallRenderConfig | null = NECallRenderConfigHolder.get();
  if (config === null) {
    return {};
  }
  if (!loggedRenderConfig) {
    loggedRenderConfig = true;
    CallUILog.info('NECallLayout',
      `renderConfig(mode:${config.nativeRenderMode}, avatar:${config.showAvatar}, bg:${config.showBackground}, nickname:${config.showNickname}, tips:${config.showCallTips}, cameraOff:${config.showCameraOffTips})`);
  }
  return config;
}

// 显隐布尔值已由调用方（UTS 层）按「模式默认值 + 显式覆盖」解析完成。
function canShowAvatar(): boolean {
  return getCallUIConfig().showAvatar !== false;
}

function canShowBackground(): boolean {
  return getCallUIConfig().showBackground !== false;
}

function canShowNickname(): boolean {
  return getCallUIConfig().showNickname !== false;
}

function canShowCallTips(): boolean {
  return getCallUIConfig().showCallTips !== false;
}

function canShowCameraOffTips(): boolean {
  return getCallUIConfig().showCameraOffTips !== false;
}

@Observed
export class NECallSmallVideoPosition {
  offsetX: number = 0;
  offsetY: number = 0;

  update(offsetX: number, offsetY: number): void {
    this.offsetX = offsetX;
    this.offsetY = offsetY;
  }

  reset(): void {
    this.update(0, 0);
  }
}

@Observed
export class NECallLayoutBuilderParams {
  snapshot: NECallLayoutSnapshot = new NECallLayoutSnapshot();
  isLocalBig: boolean = false;
  localCanvasId: string = CALL_LAYOUT_LOCAL_CANVAS_ID;
  remoteCanvasId: string = CALL_LAYOUT_REMOTE_CANVAS_ID;
  connectedBigCanvasId: string = CALL_LAYOUT_CONNECTED_BIG_CANVAS_ID;
  connectedSmallCanvasId: string = CALL_LAYOUT_CONNECTED_SMALL_CANVAS_ID;
  smallVideoPosition: NECallSmallVideoPosition = new NECallSmallVideoPosition();
  onSwitch: () => void = () => {};
  onLocalLoaded: () => void = () => {};
  onLocalDestroyed: () => void = () => {};
  onRemoteLoaded: () => void = () => {};
  onRemoteDestroyed: () => void = () => {};
  onConnectedBigLoaded: () => void = () => {};
  onConnectedBigDestroyed: () => void = () => {};
  onConnectedSmallLoaded: () => void = () => {};
  onConnectedSmallDestroyed: () => void = () => {};
}

@Observed
export class NECallLayoutRenderModel {
  readonly params: NECallLayoutBuilderParams = new NECallLayoutBuilderParams();
  readonly smallVideoPosition: NECallSmallVideoPosition = new NECallSmallVideoPosition();
  private nodeParams: NECallLayoutBuilderParams = new NECallLayoutBuilderParams();
  private readonly canvasOwnerId: number;
  private readonly localCanvasId: string;
  private readonly remoteCanvasId: string;
  private connectedBigCanvasId: string;
  private connectedSmallCanvasId: string;
  private readonly isCanvasOwnerActive: () => boolean;
  private nextCanvasRevision: number = 0;
  private localCanvasRevision: number = 0;
  private remoteCanvasRevision: number = 0;
  private connectedCanvasGeneration: number = 0;
  private connectedBigCanvasLoaded: boolean = false;
  private connectedSmallCanvasLoaded: boolean = false;
  private localCanvasTargetId: string = '';
  private remoteCanvasTargetId: string = '';
  private disposed: boolean = false;

  constructor(
    canvasOwnerId: number = 0,
    isCanvasOwnerActive: () => boolean = () => false
  ) {
    this.canvasOwnerId = canvasOwnerId;
    this.localCanvasId = `${CALL_LAYOUT_LOCAL_CANVAS_ID}_${canvasOwnerId}`;
    this.remoteCanvasId = `${CALL_LAYOUT_REMOTE_CANVAS_ID}_${canvasOwnerId}`;
    this.connectedBigCanvasId = `${CALL_LAYOUT_CONNECTED_BIG_CANVAS_ID}_${canvasOwnerId}_0`;
    this.connectedSmallCanvasId = `${CALL_LAYOUT_CONNECTED_SMALL_CANVAS_ID}_${canvasOwnerId}_0`;
    this.isCanvasOwnerActive = isCanvasOwnerActive;
  }

  update(
    snapshot: NECallLayoutSnapshot,
    isLocalBig: boolean,
    onSwitch: () => void
  ): void {
    if (this.disposed) {
      return;
    }
    const wasConnectedVideo = this.isConnectedVideo(this.params.snapshot);
    const isConnectedVideo = this.isConnectedVideo(snapshot);
    if (wasConnectedVideo && !isConnectedVideo) {
      this.clearConnectedCanvasBindings();
    }
    if (!wasConnectedVideo && isConnectedVideo) {
      this.prepareConnectedCanvasGeneration();
    }
    const revision = ++this.nextCanvasRevision;
    const connectedCanvasGeneration = this.connectedCanvasGeneration;
    const remoteUserId = snapshot.remoteUserId;
    const params = new NECallLayoutBuilderParams();
    params.snapshot = snapshot;
    params.isLocalBig = isLocalBig;
    params.localCanvasId = this.localCanvasId;
    params.remoteCanvasId = this.remoteCanvasId;
    params.connectedBigCanvasId = this.connectedBigCanvasId;
    params.connectedSmallCanvasId = this.connectedSmallCanvasId;
    params.smallVideoPosition = this.smallVideoPosition;
    params.onSwitch = onSwitch;
    params.onLocalLoaded = () => this.handleLocalLoaded(revision);
    params.onLocalDestroyed = () => this.handleLocalDestroyed(revision);
    params.onRemoteLoaded = () => this.handleRemoteLoaded(revision, remoteUserId);
    params.onRemoteDestroyed = () => this.handleRemoteDestroyed(revision, remoteUserId);
    params.onConnectedBigLoaded =
      () => this.handleConnectedCanvasLoaded(true, revision, connectedCanvasGeneration);
    params.onConnectedBigDestroyed =
      () => this.handleConnectedCanvasDestroyed(true, connectedCanvasGeneration);
    params.onConnectedSmallLoaded =
      () => this.handleConnectedCanvasLoaded(false, revision, connectedCanvasGeneration);
    params.onConnectedSmallDestroyed =
      () => this.handleConnectedCanvasDestroyed(false, connectedCanvasGeneration);
    this.nodeParams = params;

    this.params.localCanvasId = params.localCanvasId;
    this.params.remoteCanvasId = params.remoteCanvasId;
    this.params.connectedBigCanvasId = params.connectedBigCanvasId;
    this.params.connectedSmallCanvasId = params.connectedSmallCanvasId;
    this.params.smallVideoPosition = params.smallVideoPosition;
    this.params.onSwitch = params.onSwitch;
    this.params.onLocalLoaded = params.onLocalLoaded;
    this.params.onLocalDestroyed = params.onLocalDestroyed;
    this.params.onRemoteLoaded = params.onRemoteLoaded;
    this.params.onRemoteDestroyed = params.onRemoteDestroyed;
    this.params.onConnectedBigLoaded = params.onConnectedBigLoaded;
    this.params.onConnectedBigDestroyed = params.onConnectedBigDestroyed;
    this.params.onConnectedSmallLoaded = params.onConnectedSmallLoaded;
    this.params.onConnectedSmallDestroyed = params.onConnectedSmallDestroyed;
    this.params.snapshot = snapshot;
    this.params.isLocalBig = isLocalBig;
    this.refreshConnectedCanvasBindings(snapshot, isLocalBig, revision);
  }

  getNodeParams(): NECallLayoutBuilderParams {
    return this.nodeParams;
  }

  dispose(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.localCanvasRevision = 0;
    this.remoteCanvasRevision = 0;
    this.connectedBigCanvasLoaded = false;
    this.connectedSmallCanvasLoaded = false;
    this.localCanvasTargetId = '';
    this.remoteCanvasTargetId = '';
  }

  clearCanvasBindings(remoteUserId: string): void {
    if (this.disposed || !this.isCanvasOwnerActive()) {
      return;
    }
    this.localCanvasRevision = 0;
    this.remoteCanvasRevision = 0;
    this.localCanvasTargetId = '';
    this.remoteCanvasTargetId = '';
    CallManager.instance.setupLocalView('');
    CallManager.instance.setupRemoteView(remoteUserId, '');
  }

  refreshCanvasBindings(snapshot: NECallLayoutSnapshot): void {
    if (this.disposed || !this.isCanvasOwnerActive()) {
      return;
    }
    if (this.isConnectedVideo(snapshot)) {
      this.refreshConnectedCanvasBindings(
        snapshot,
        this.params.isLocalBig,
        this.nextCanvasRevision
      );
      return;
    }
    if (snapshot.localVideoAvailable && this.localCanvasRevision > 0) {
      const revision = this.localCanvasRevision;
      NECallLocalCanvasBinder.getInstance().setupLocalView(
        this.localCanvasId,
        () => !this.disposed && this.isCanvasOwnerActive() &&
          this.localCanvasRevision === revision
      );
    }
    if (snapshot.remoteVideoAvailable && this.remoteCanvasRevision > 0) {
      CallManager.instance.setupRemoteView(snapshot.remoteUserId, this.remoteCanvasId);
    }
  }

  private handleLocalLoaded(revision: number): void {
    if (this.disposed || !this.isCanvasOwnerActive()) {
      return;
    }
    this.localCanvasRevision = revision;
    NECallLocalCanvasBinder.getInstance().setupLocalView(
      this.localCanvasId,
      () => !this.disposed && this.isCanvasOwnerActive() &&
        this.localCanvasRevision === revision
    );
  }

  private handleLocalDestroyed(revision: number): void {
    if (this.disposed || !this.isCanvasOwnerActive() ||
      this.localCanvasRevision !== revision) {
      return;
    }
    this.localCanvasRevision = 0;
    CallManager.instance.setupLocalView('');
  }

  private handleRemoteLoaded(revision: number, remoteUserId: string): void {
    if (this.disposed || !this.isCanvasOwnerActive()) {
      return;
    }
    this.remoteCanvasRevision = revision;
    CallManager.instance.setupRemoteView(remoteUserId, this.remoteCanvasId);
  }

  private handleRemoteDestroyed(revision: number, remoteUserId: string): void {
    if (this.disposed || !this.isCanvasOwnerActive() ||
      this.remoteCanvasRevision !== revision) {
      return;
    }
    this.remoteCanvasRevision = 0;
    CallManager.instance.setupRemoteView(remoteUserId, '');
  }

  private isConnectedVideo(snapshot: NECallLayoutSnapshot): boolean {
    return snapshot.callType === NECallType.VIDEO &&
      snapshot.callStatus === NECallEngineStatus.STATE_DIALOG;
  }

  private prepareConnectedCanvasGeneration(): void {
    this.connectedCanvasGeneration += 1;
    this.connectedBigCanvasId =
      `${CALL_LAYOUT_CONNECTED_BIG_CANVAS_ID}_${this.canvasOwnerId}_${this.connectedCanvasGeneration}`;
    this.connectedSmallCanvasId =
      `${CALL_LAYOUT_CONNECTED_SMALL_CANVAS_ID}_${this.canvasOwnerId}_${this.connectedCanvasGeneration}`;
    this.connectedBigCanvasLoaded = false;
    this.connectedSmallCanvasLoaded = false;
    this.localCanvasTargetId = '';
    this.remoteCanvasTargetId = '';
  }

  private isConnectedCanvasLoaded(viewId: string): boolean {
    return viewId === this.connectedBigCanvasId ?
      this.connectedBigCanvasLoaded : this.connectedSmallCanvasLoaded;
  }

  private refreshConnectedCanvasBindings(
    snapshot: NECallLayoutSnapshot,
    isLocalBig: boolean,
    revision: number
  ): void {
    if (!this.isConnectedVideo(snapshot) || !this.isCanvasOwnerActive()) {
      return;
    }
    const localViewId = isLocalBig ? this.connectedBigCanvasId : this.connectedSmallCanvasId;
    const remoteViewId = isLocalBig ? this.connectedSmallCanvasId : this.connectedBigCanvasId;

    if (this.isConnectedCanvasLoaded(localViewId)) {
      this.localCanvasRevision = revision;
      this.localCanvasTargetId = snapshot.localVideoAvailable ? localViewId : '';
      if (snapshot.localVideoAvailable) {
        NECallLocalCanvasBinder.getInstance().setupLocalView(
          localViewId,
          () => !this.disposed && this.isCanvasOwnerActive() &&
            this.localCanvasRevision === revision &&
            this.localCanvasTargetId === localViewId
        );
      } else {
        CallManager.instance.setupLocalView('');
      }
    }

    if (this.isConnectedCanvasLoaded(remoteViewId)) {
      this.remoteCanvasRevision = revision;
      this.remoteCanvasTargetId = snapshot.remoteVideoAvailable ? remoteViewId : '';
      if (snapshot.remoteVideoAvailable) {
        CallManager.instance.setupRemoteView(snapshot.remoteUserId, remoteViewId);
      } else {
        CallManager.instance.setupRemoteView(snapshot.remoteUserId, '');
      }
    }
  }

  private clearConnectedCanvasBindings(): void {
    if (this.disposed || !this.isCanvasOwnerActive()) {
      return;
    }
    this.localCanvasRevision = 0;
    this.remoteCanvasRevision = 0;
    this.connectedBigCanvasLoaded = false;
    this.connectedSmallCanvasLoaded = false;
    this.localCanvasTargetId = '';
    this.remoteCanvasTargetId = '';
    CallManager.instance.setupLocalView('');
    CallManager.instance.setupRemoteView(this.params.snapshot.remoteUserId, '');
  }

  private handleConnectedCanvasLoaded(
    isBig: boolean,
    revision: number,
    connectedCanvasGeneration: number
  ): void {
    if (this.disposed || !this.isCanvasOwnerActive() ||
      connectedCanvasGeneration !== this.connectedCanvasGeneration) {
      return;
    }
    if (isBig) {
      this.connectedBigCanvasLoaded = true;
    } else {
      this.connectedSmallCanvasLoaded = true;
    }
    this.refreshConnectedCanvasBindings(
      this.params.snapshot,
      this.params.isLocalBig,
      revision
    );
  }

  private handleConnectedCanvasDestroyed(isBig: boolean, connectedCanvasGeneration: number): void {
    if (this.disposed || !this.isCanvasOwnerActive() ||
      connectedCanvasGeneration !== this.connectedCanvasGeneration) {
      return;
    }
    if (isBig) {
      this.connectedBigCanvasLoaded = false;
    } else {
      this.connectedSmallCanvasLoaded = false;
    }
  }
}

function callLayoutAvatarLabel(userId: string, name: string): string {
  const displayName = name.length > 0 ? name : userId;
  if (displayName.length < 2) {
    return '';
  }
  return displayName.slice(Math.max(0, displayName.length - 2));
}

function callLayoutAvatarColor(userId: string): string {
  let hash: number = 0;
  for (let i: number = 0; i < userId.length; i++) {
    hash = (hash * 31 + userId.charCodeAt(i)) >>> 0;
  }
  const index: number = hash % CALL_LAYOUT_AVATAR_COLORS.length;
  return CALL_LAYOUT_AVATAR_COLORS[index];
}

@Builder
function callLayoutAvatar(
  avatar: string,
  userId: string,
  name: string,
  size: number,
  borderRadius: number,
  fontSize: number
) {
  if (avatar.length > 0) {
    Image(avatar)
      .width(size)
      .height(size)
      .borderRadius(borderRadius)
      .objectFit(ImageFit.Cover)
  } else {
    Stack({ alignContent: Alignment.Center }) {
      Text(callLayoutAvatarLabel(userId, name))
        .fontSize(fontSize)
        .fontColor(Color.White)
        .textAlign(TextAlign.Center)
    }
    .width(size)
    .height(size)
    .borderRadius(borderRadius)
    .backgroundColor(callLayoutAvatarColor(userId))
  }
}

@Builder
function callLayoutBackground(avatar: string, userId: string, name: string) {
  Stack() {
    if (canShowBackground()) {
      if (avatar.length > 0) {
        Image(avatar)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .blur(80)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Text(callLayoutAvatarLabel(userId, name))
            .fontSize(200)
            .fontColor(Color.White)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(callLayoutAvatarColor(userId))
        .blur(80)
      }
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0, 0, 0, 0.35)')
    }
  }
  .width('100%')
  .height('100%')
  .backgroundColor(Color.Black)
}

@Builder
function callLayoutPlaceholder(avatar: string, userId: string, name: string) {
  Stack({ alignContent: Alignment.Center }) {
    callLayoutBackground(avatar, userId, name)
    Column() {
      if (canShowAvatar()) {
        callLayoutAvatar(avatar, userId, name, 90, 45, 20)
      }
      if (canShowNickname()) {
        Text(name)
          .fontSize(20)
          .fontColor(Color.White)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .height(30)
          .margin({ top: 20 })
      }
    }
    .width('100%')
    .height(140)
    .alignItems(HorizontalAlign.Center)
    .translate({ y: -25 })
  }
  .width('100%')
  .height('100%')
  .backgroundColor(Color.Black)
}

@Builder
function callLayoutCameraOffPlaceholder(
  status: Resource,
  compact: boolean
) {
  Stack({ alignContent: Alignment.Center }) {
    if (canShowCameraOffTips()) {
      if (compact) {
        Text(status)
          .fontSize(11)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .maxLines(3)
          .padding({ left: 10, right: 10 })
      } else {
        Text(status)
          .fontSize(20)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .padding({ left: 20, right: 20 })
      }
    }
  }
  .width('100%')
  .height('100%')
  .backgroundColor('#555555')
}

@Builder
function callLayoutWaitingStatus(snapshot: NECallLayoutSnapshot) {
  if (canShowCallTips()) {
    if (snapshot.callStatus === NECallEngineStatus.STATE_CALL_OUT) {
      Text($r('app.string.call_status_waiting_caller'))
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
    } else if (snapshot.callType === NECallType.VIDEO) {
      Text($r('app.string.call_status_waiting_video_callee'))
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
    } else {
      Text($r('app.string.call_status_waiting_callee'))
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
    }
  }
}

@Builder
function callLayoutWaitingUserInfo(snapshot: NECallLayoutSnapshot, compact: boolean) {
  if (compact) {
    Row() {
      Column() {
        if (canShowNickname()) {
          Text($r('app.string.call_status_calling_user', snapshot.remoteUserName))
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .height(25)
            .width('100%')
            .textAlign(TextAlign.End)
        }
        Column() {
          callLayoutWaitingStatus(snapshot)
        }
        .width('100%')
        .height(20)
        .alignItems(HorizontalAlign.End)
      }
      .alignItems(HorizontalAlign.End)
      .layoutWeight(1)
      .margin({ top: 5, right: 8 })
      if (canShowAvatar()) {
        callLayoutAvatar(
          snapshot.remoteAvatar,
          snapshot.remoteUserId,
          snapshot.remoteUserName,
          60,
          4,
          20
        )
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .justifyContent(FlexAlign.End)
    .padding({ top: 50, right: 20, left: 20 })
    .position({ top: 0, left: 0 })
  } else {
    Column() {
      if (canShowNickname()) {
        Text(snapshot.remoteUserName)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (canShowAvatar()) {
        Column() {
          callLayoutAvatar(
            snapshot.remoteAvatar,
            snapshot.remoteUserId,
            snapshot.remoteUserName,
            90,
            4,
            20
          )
        }
        .margin({ top: 10 })
      }
      Column() {
        callLayoutWaitingStatus(snapshot)
      }
      .margin({ top: 10 })
    }
    .width('100%')
    .height('100%')
    .padding({ top: 160, left: 20, right: 20 })
    .alignItems(HorizontalAlign.Center)
  }
}

@Builder
function callLayoutAudioWaitingUserInfo(snapshot: NECallLayoutSnapshot) {
  Column() {
    if (canShowNickname()) {
      if (snapshot.callStatus === NECallEngineStatus.STATE_CALL_OUT) {
        Text($r('app.string.call_status_calling_user', snapshot.remoteUserName))
          .fontSize(20)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .height(22)
      } else {
        Text(snapshot.remoteUserName)
          .fontSize(20)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .height(22)
      }
    }
    if (canShowAvatar()) {
      Column() {
        callLayoutAvatar(
          snapshot.remoteAvatar,
          snapshot.remoteUserId,
          snapshot.remoteUserName,
          90,
          4,
          20
        )
      }
      .margin({ top: 10 })
    }
    if (canShowCallTips()) {
      if (snapshot.callStatus === NECallEngineStatus.STATE_CALL_OUT) {
        Text($r('app.string.call_status_waiting_caller'))
          .fontSize(14)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .height(16)
          .margin({ top: 10 })
      } else {
        Text($r('app.string.call_status_waiting_callee'))
          .fontSize(14)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .height(16)
          .margin({ top: 10 })
      }
    }
  }
  .width('100%')
  .height(148)
  .padding({ left: 20, right: 20 })
  .alignItems(HorizontalAlign.Center)
  .translate({ y: -103 })
}

@Builder
function callLayoutAudio(params: NECallLayoutBuilderParams) {
  if (params.snapshot.callStatus === NECallEngineStatus.STATE_DIALOG) {
    callLayoutPlaceholder(
      params.snapshot.remoteAvatar,
      params.snapshot.remoteUserId,
      params.snapshot.remoteUserName
    )
  } else {
    Stack() {
      callLayoutBackground(
        params.snapshot.remoteAvatar,
        params.snapshot.remoteUserId,
        params.snapshot.remoteUserName
      )
      if (params.snapshot.callStatus === NECallEngineStatus.STATE_CALL_OUT) {
        callLayoutAudioWaitingUserInfo(params.snapshot)
      } else if (params.snapshot.callStatus === NECallEngineStatus.STATE_INVITED) {
        callLayoutAudioWaitingUserInfo(params.snapshot)
      }
    }
    .width('100%')
    .height('100%')
  }
}

@Builder
function callLayoutWaitingVideoSurface(params: NECallLayoutBuilderParams) {
  if (params.snapshot.localVideoAvailable) {
    NERtcVideoView({
      canvasId: params.localCanvasId,
      onLoad: () => {
        params.onLocalLoaded();
      },
      onDestroy: () => {
        params.onLocalDestroyed();
      }
    })
      .width('100%')
      .height('100%')
  } else {
    callLayoutCameraOffPlaceholder(
      $r('app.string.call_status_local_camera_closed'),
      false
    )
  }
}

@Builder
function callLayoutVideoCallerWaiting(params: NECallLayoutBuilderParams) {
  Stack() {
    callLayoutWaitingVideoSurface(params)
    callLayoutWaitingUserInfo(params.snapshot, true)
  }
  .width('100%')
  .height('100%')
}

@Builder
function callLayoutVideoCalleeWaiting(params: NECallLayoutBuilderParams) {
  Stack() {
    callLayoutWaitingVideoSurface(params)
    callLayoutWaitingUserInfo(params.snapshot, false)
  }
  .width('100%')
  .height('100%')
}

@Builder
function callLayoutLocalSurface(params: NECallLayoutBuilderParams, compact: boolean) {
  if (params.snapshot.localVideoAvailable) {
    NERtcVideoView({
      canvasId: params.localCanvasId,
      onLoad: () => {
        params.onLocalLoaded();
      },
      onDestroy: () => {
        params.onLocalDestroyed();
      }
    })
      .width('100%')
      .height('100%')
  } else {
    callLayoutCameraOffPlaceholder(
      $r('app.string.call_status_local_camera_closed'),
      compact
    )
  }
}

@Builder
function callLayoutRemoteSurface(params: NECallLayoutBuilderParams, compact: boolean) {
  if (params.snapshot.remoteVideoAvailable) {
    NERtcVideoView({
      canvasId: params.remoteCanvasId,
      onLoad: () => {
        params.onRemoteLoaded();
      },
      onDestroy: () => {
        params.onRemoteDestroyed();
      }
    })
      .width('100%')
      .height('100%')
  } else {
    callLayoutCameraOffPlaceholder(
      $r('app.string.call_status_remote_camera_closed'),
      compact
    )
  }
}

@Component
struct NECallSmallVideoSurface {
  @ObjectLink params: NECallLayoutBuilderParams;
  @ObjectLink smallVideoPosition: NECallSmallVideoPosition;

  build() {
    Stack() {
      if (this.params.isLocalBig) {
        callLayoutRemoteSurface(this.params, true)
      } else {
        callLayoutLocalSurface(this.params, true)
      }
    }
    .width(90)
    .height(160)
    .position({ top: 40, right: 16 })
    .translate({ x: this.smallVideoPosition.offsetX, y: this.smallVideoPosition.offsetY })
    .borderRadius(8)
    .clip(true)
    .onClick(() => this.params.onSwitch())
  }
}

@Component
struct NECallConnectedVideoSlot {
  @ObjectLink params: NECallLayoutBuilderParams;
  @ObjectLink smallVideoPosition: NECallSmallVideoPosition;
  isBig: boolean = false;

  private isLocal(): boolean {
    return this.isBig === this.params.isLocalBig;
  }

  private isVideoAvailable(): boolean {
    return this.isLocal() ?
      this.params.snapshot.localVideoAvailable :
      this.params.snapshot.remoteVideoAvailable;
  }

  build() {
    Stack() {
      NERtcVideoView({
        canvasId: this.isBig ?
          this.params.connectedBigCanvasId : this.params.connectedSmallCanvasId,
        onLoad: () => {
          if (this.isBig) {
            this.params.onConnectedBigLoaded();
          } else {
            this.params.onConnectedSmallLoaded();
          }
        },
        onDestroy: () => {
          if (this.isBig) {
            this.params.onConnectedBigDestroyed();
          } else {
            this.params.onConnectedSmallDestroyed();
          }
        }
      })
        .width('100%')
        .height('100%')
      if (!this.isVideoAvailable()) {
        callLayoutCameraOffPlaceholder(
          this.isLocal() ?
            $r('app.string.call_status_local_camera_closed') :
            $r('app.string.call_status_remote_camera_closed'),
          !this.isBig
        )
      }
    }
    .width(this.isBig ? '100%' : 90)
    .height(this.isBig ? '100%' : 160)
    .position({
      top: this.isBig ? 0 : 40,
      right: this.isBig ? 0 : 16
    })
    .translate({
      x: this.isBig ? 0 : this.smallVideoPosition.offsetX,
      y: this.isBig ? 0 : this.smallVideoPosition.offsetY
    })
    .borderRadius(this.isBig ? 0 : 8)
    .clip(!this.isBig)
    .zIndex(this.isBig ? 0 : 1)
    .hitTestBehavior(HitTestMode.None)
  }
}

@Component
struct NECallConnectedVideoLayout {
  @ObjectLink params: NECallLayoutBuilderParams;
  @ObjectLink smallVideoPosition: NECallSmallVideoPosition;

  build() {
    Stack() {
      NECallConnectedVideoSlot({
        params: this.params,
        smallVideoPosition: this.smallVideoPosition,
        isBig: true
      })
      NECallConnectedVideoSlot({
        params: this.params,
        smallVideoPosition: this.smallVideoPosition,
        isBig: false
      })
    }
    .width('100%')
    .height('100%')
  }
}

@Builder
function callLayoutBuilder(params: NECallLayoutBuilderParams) {
  Stack() {
    if (params.snapshot.callStatus === NECallEngineStatus.STATE_IDLE) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Black)
    } else if (params.snapshot.callType === NECallType.AUDIO) {
      callLayoutAudio(params)
    } else if (params.snapshot.callStatus === NECallEngineStatus.STATE_CALL_OUT) {
      callLayoutVideoCallerWaiting(params)
    } else if (params.snapshot.callStatus === NECallEngineStatus.STATE_INVITED) {
      callLayoutVideoCalleeWaiting(params)
    } else {
      if (params.isLocalBig) {
        callLayoutLocalSurface(params, false)
      } else {
        callLayoutRemoteSurface(params, false)
      }
      NECallSmallVideoSurface({
        params: params,
        smallVideoPosition: params.smallVideoPosition
      })
    }
  }
  .width('100%')
  .height('100%')
  .backgroundColor(Color.Black)
}

@Component
struct NECallLayoutContent {
  @ObjectLink params: NECallLayoutBuilderParams;

  build() {
    if (this.params.snapshot.callType === NECallType.VIDEO &&
      this.params.snapshot.callStatus === NECallEngineStatus.STATE_DIALOG) {
      NECallConnectedVideoLayout({
        params: this.params,
        smallVideoPosition: this.params.smallVideoPosition
      })
    } else {
      callLayoutBuilder(this.params)
    }
  }
}

@Component
export struct NECallLayoutView {
  @ObjectLink model: NECallLayoutRenderModel;

  build() {
    NECallLayoutContent({
      params: this.model.params
    })
  }
}

class NECallLayoutNodeController extends NodeController {
  private layoutNode: BuilderNode<[NECallLayoutBuilderParams]> | null = null;
  private uiContext: UIContext | null = null;
  private readonly wrapBuilder: WrappedBuilder<[NECallLayoutBuilderParams]> = wrapBuilder(callLayoutBuilder);
  private readonly model: NECallLayoutRenderModel;
  private disposed: boolean = false;

  constructor(model: NECallLayoutRenderModel) {
    super();
    this.model = model;
  }

  makeNode(uiContext: UIContext): FrameNode | null {
    this.uiContext = uiContext;
    this.layoutNode = new BuilderNode(uiContext);
    this.layoutNode.build(this.wrapBuilder, this.model.getNodeParams());
    return this.layoutNode.getFrameNode() ?? null;
  }

  update(): void {
    if (this.disposed) {
      return;
    }
    if (this.layoutNode !== null && this.uiContext !== null) {
      this.layoutNode.update(this.model.getNodeParams());
    }
  }

  dispose(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.layoutNode?.dispose();
    this.layoutNode = null;
    this.uiContext = null;
  }
}

export class NECallLayout {
  private readonly stateProvider: INECallLayoutStateProvider;
  private readonly renderModel: NECallLayoutRenderModel;
  private readonly nodeController: NECallLayoutNodeController;
  private readonly canvasOwnerId: number;
  private snapshot: NECallLayoutSnapshot;
  private isLocalBig: boolean = false;
  private renderRevision: number = 0;
  private readonly renderObservers: Array<(revision: number) => void> = [];
  private disposed: boolean = false;
  private readonly stateObserver: NECallLayoutStateObserver = (forceRender?: boolean) => {
    this.refresh(forceRender === true);
  };

  constructor(stateProvider?: INECallLayoutStateProvider) {
    this.canvasOwnerId = ++nextCallLayoutCanvasOwnerId;
    activeCallLayoutCanvasOwnerId = this.canvasOwnerId;
    activeCallLayoutInstance = this;
    this.stateProvider = stateProvider ?? new NEDefaultCallLayoutStateProvider();
    this.renderModel = new NECallLayoutRenderModel(
      this.canvasOwnerId,
      () => this.isCanvasOwnerActive()
    );
    this.nodeController = new NECallLayoutNodeController(this.renderModel);
    this.snapshot = this.stateProvider.getSnapshot();
    this.stateProvider.addObserver(this.stateObserver);
    this.updateRenderModel();
  }

  get callType(): NECallType {
    return this.snapshot.callType;
  }

  get callStatus(): NECallEngineStatus {
    return this.snapshot.callStatus;
  }

  getNodeController(): NodeController {
    return this.nodeController;
  }

  getRenderModel(): NECallLayoutRenderModel {
    return this.renderModel;
  }

  getRenderRevision(): number {
    return this.renderRevision;
  }

  addRenderObserver(observer: (revision: number) => void): void {
    if (this.disposed || this.renderObservers.indexOf(observer) >= 0) {
      return;
    }
    this.renderObservers.push(observer);
  }

  removeRenderObserver(observer: (revision: number) => void): void {
    const index = this.renderObservers.indexOf(observer);
    if (index >= 0) {
      this.renderObservers.splice(index, 1);
    }
  }

  moveSmallVideo(offsetX: number, offsetY: number): void {
    if (this.disposed || this.snapshot.callType !== NECallType.VIDEO ||
      this.snapshot.callStatus !== NECallEngineStatus.STATE_DIALOG) {
      return;
    }
    this.renderModel.smallVideoPosition.update(offsetX, offsetY);
  }

  static getActiveLayout(): NECallLayout | null {
    return activeCallLayoutInstance;
  }

  /**
   * 主被叫画面（大/小窗）互换。默认点击切换行为保持不变。
   */
  switchView(): void {
    this.switchVideoSize();
  }

  dispose(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    if (activeCallLayoutInstance === this) {
      activeCallLayoutInstance = null;
    }
    this.stateProvider.removeObserver(this.stateObserver);
    this.renderObservers.length = 0;
    if (this.isCanvasOwnerActive()) {
      this.renderModel.clearCanvasBindings(this.snapshot.remoteUserId);
      activeCallLayoutCanvasOwnerId = 0;
    }
    this.renderModel.dispose();
    this.nodeController.dispose();
  }

  private isCanvasOwnerActive(): boolean {
    return activeCallLayoutCanvasOwnerId === this.canvasOwnerId;
  }

  private refresh(forceRender: boolean = false): void {
    if (this.disposed) {
      return;
    }
    const previousStatus = this.snapshot.callStatus;
    const nextSnapshot = this.stateProvider.getSnapshot();
    // Call state is cleaned before the host page is disposed; retain its final frame until then.
    if (previousStatus !== NECallEngineStatus.STATE_IDLE &&
      nextSnapshot.callStatus === NECallEngineStatus.STATE_IDLE) {
      return;
    }
    if (this.snapshot.equals(nextSnapshot)) {
      if (forceRender) {
        this.renderModel.refreshCanvasBindings(nextSnapshot);
      }
      return;
    }
    this.snapshot = nextSnapshot;
    if (this.snapshot.callType !== NECallType.VIDEO ||
      this.snapshot.callStatus !== NECallEngineStatus.STATE_DIALOG) {
      this.renderModel.smallVideoPosition.reset();
    }
    if (previousStatus !== NECallEngineStatus.STATE_DIALOG &&
      this.snapshot.callStatus === NECallEngineStatus.STATE_DIALOG) {
      this.isLocalBig = false;
    }
    this.updateRenderModel();
  }

  private switchVideoSize(): void {
    if (this.disposed || this.snapshot.callType !== NECallType.VIDEO ||
      this.snapshot.callStatus !== NECallEngineStatus.STATE_DIALOG) {
      return;
    }
    this.isLocalBig = !this.isLocalBig;
    this.updateRenderModel();
  }

  private updateRenderModel(): void {
    this.renderModel.update(
      this.snapshot,
      this.isLocalBig,
      () => this.switchVideoSize()
    );
    this.nodeController.update();
    this.renderRevision++;
    this.notifyRenderObservers();
  }

  private notifyRenderObservers(): void {
    const observers = this.renderObservers.slice();
    for (const observer of observers) {
      observer(this.renderRevision);
    }
  }
}

export {
  INECallLayoutStateProvider,
  NECallLayoutSnapshot,
  NECallLayoutStateObserver,
  NEDefaultCallLayoutStateProvider
} from './NECallLayoutStateProvider';

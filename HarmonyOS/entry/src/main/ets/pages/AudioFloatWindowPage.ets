// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import { AudioFloatWindowContent } from '@yunxin/callkit_ui/src/main/ets/widget/AudioFloatWindowContent';

@Entry
@Component
struct AudioFloatWindowPage {
  build() {
    Stack() {
      AudioFloatWindowContent()
    }
    .width('100%')
    .height('100%')
  }
}

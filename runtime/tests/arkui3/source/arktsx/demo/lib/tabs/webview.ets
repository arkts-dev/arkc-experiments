/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { Column, SizePolicy } from "arktsx.ui"
import { WebView, WebViewStyle } from "arktsx.webview"

/**
 * Embedded browser demo: a WebView filling the tab. On mobile the browser is a
 * native overlay (Android WebView / OHOS ArkWeb / iOS WKWebView); on desktop it
 * is a WebKitGTK snapshot composited into the Skia scene.
 */
@memo
export function TabWebView(): void {
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        WebView(undefined, {
            initialUrl: "https://www.huawei.com",
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        } as WebViewStyle)
    }
}

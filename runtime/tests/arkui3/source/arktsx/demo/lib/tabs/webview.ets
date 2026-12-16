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
import { rememberMutableState } from "arkui.incremental.runtime"
import { Column, SizePolicy, Text } from "arktsx.ui"
import { WebView, WebViewStyle } from "arktsx.webview"

// Linux composites Chromium snapshots. Mobile and macOS use native overlays.
@memo
export function TabWebView(): void {
    const failure = rememberMutableState<string | undefined>(undefined)
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
        const message = failure.value
        if (message !== undefined) {
            Text(message)
        } else {
            WebView(undefined, {
                initialUrl: "https://www.huawei.com",
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            } as WebViewStyle, {
                onError: (_code: number, message: string) => { failure.value = message }
            })
        }
    }
}

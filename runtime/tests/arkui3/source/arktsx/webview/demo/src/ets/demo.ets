/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { memo } from "arkui.incremental.runtime.annotations"
import { remember } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    ApplicationOptions,
    Column,
    RunApplication,
    SizePolicy,
} from "arktsx.ui"
import { WebView, WebViewController } from "arktsx.webview"

@memo
function WebViewDemoApp(context: ApplicationContext): void {
    const controller = remember(() => new WebViewController())
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        WebView(controller, {
            initialUrl: "https://www.huawei.com",
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        })
    }
}

function demoOptions(width: int, height: int): ApplicationOptions {
    return {
        appTitle: "WebView Demo",
        frameWidth: width,
        frameHeight: height,
        enableDebug: true,
    }
}

export function main(): void {
    RunApplication(WebViewDemoApp, demoOptions(1024, 768))
}

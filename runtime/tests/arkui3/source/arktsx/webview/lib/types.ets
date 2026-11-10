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

import { Color, Style } from "arktsx.ui"

/**
 * Style for the `WebView` component. On desktop the browser is rendered into
 * an `ImageCore` fed by `VideoTexture`; on mobile the component reserves layout
 * space for a native browser overlay placed by the platform backend.
 */
export interface WebViewStyle extends Style {
  initialUrl?: string
  html?: string
  baseUrl?: string
  javascriptEnabled?: boolean
  userAgent?: string
  backgroundColor?: Color
}

/** A single message delivered from the page via a registered script handler. */
export interface WebScriptMessage {
  name: string
  body: string
}

/** Page lifecycle callbacks, diffed from the polled controller state. */
export interface WebViewCallbacks {
  onPageStarted?: (url: string) => void
  onPageFinished?: (url: string) => void
  onProgressChanged?: (progress: number) => void
  onTitleChanged?: (title: string) => void
  onUrlChanged?: (url: string) => void
  onError?: (code: number, message: string) => void
}

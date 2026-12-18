/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import {
    LocalizedStrings,
    withLocalizedStrings,
} from "arktsx.ui/i18n"

// Re-export the framework's i18n surface so a deck imports everything from one
// place: subclass `LocalizedStrings` per locale, call `tr("key")` in slide
// content, and pass the active instance to `PresentationOptions.strings`.
export {
    Locale,
    LocalizedStringKey,
    LocalizedStrings,
    LocalizedStringsDelegate,
    tr,
    trKey,
    translate,
    withLocalizedStrings,
} from "arktsx.ui/i18n"

/** Provides localized strings to slide content so `tr()` resolves; without strings, slides render verbatim (keys fall back). */
@memo
export function ProvideDeckStrings(strings: LocalizedStrings | undefined, @memo content: () => void): void {
    if (strings === undefined) {
        content()
        return
    }
    // A @memo param never narrows for codegen, so assert once into an alias.
    // @SuppressWarnings("redundant-non-null-assertion")
    const resolved: LocalizedStrings = strings!
    withLocalizedStrings(resolved, content)
}

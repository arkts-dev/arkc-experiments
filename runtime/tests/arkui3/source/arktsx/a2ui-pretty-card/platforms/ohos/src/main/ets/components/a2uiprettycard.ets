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

import { ArktsXComponent } from "arktsxcomponent"

/**
 * Embeds the a2ui-pretty-card ArkUI3 app. The endpoint is forwarded to the
 * app as user data: the app entry function receives it (parsed from JSON) as
 * `userData.tryGetString("endpoint")`.
 *
 *     Column(undefined) {
 *         A2UIPrettyCard({ endpoint: "ws://host:4000/smarty/ws" })
 *     }
 */
interface CardOptions {
    endpoint: string
}

@Component
export struct A2UIPrettyCard {
    endpoint: string = ''
    private userData: CardOptions = { endpoint: "" }

    aboutToAppear(): void {
        this.userData = { endpoint: this.endpoint }
    }

    build() {
        ArktsXComponent({
            appEntryClass: "arktsx.a2ui-pretty-card.main.MainLauncher",
            userData: this.userData,
        })
    }
}

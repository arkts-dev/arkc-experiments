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

// Platform app entry for the scene demo. On OHOS the launcher page loads the
// class by fully-qualified name (`arktsx.scene.main.SceneDemoLauncher`, see
// platforms/ohos/entry/src/main/ets/pages/Index.ets) and drives it through
// start/enter/stop — the same AppEntryLauncher contract chat and demo use.

import {
    AppEntryLauncher,
    ApplicationEntry,
    applicationEntry,
    ApplicationOptions,
    UserView,
} from "arktsx.ui"
import { SceneDemoApp } from "./demo"

export class SceneDemoLauncher extends AppEntryLauncher {
    static start(width: long, height: long): void {
        AppEntryLauncher.start(new SceneDemoUserView(width, height))
    }
}

export class SceneDemoUserView extends UserView {
    private width: long
    private height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
    }

    getApp(): ApplicationEntry {
        return applicationEntry(SceneDemoApp)
    }

    getOptions(): ApplicationOptions {
        return {
            appTitle: "Scene Demo",
            frameWidth: this.width.toInt(),
            frameHeight: this.height.toInt(),
            enableDebug: true,
        }
    }
}

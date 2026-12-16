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

import {
    AppEntry,
    ApplicationEntry,
    applicationEntry,
    ApplicationOptions,
    sleep,
    UserView,
} from "arktsx.ui"
import { Libc } from "arktsx.libc"
import { MyApplication, isHeadless } from "./main"

export function main(): void {
    let iterations = isHeadless() ? 10 : -1
    const app = AppEntry.start(new MediaDemoUserView(1024, 768))
    while (AppEntry.enter(app) && iterations != 0) {
        sleep(1)
        if (iterations > 0) iterations--
    }
    AppEntry.stop(app)
    Libc.exit(0)
}

export class MediaDemoLauncher {
    static start(width: long, height: long, userData: string): void {
        AppEntry.start(new MediaDemoUserView(width, height), userData)
    }
}

class MediaDemoUserView extends UserView {
    private width: long
    private height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
    }

    getApp(): ApplicationEntry {
        return applicationEntry(MyApplication)
    }

    getOptions(): ApplicationOptions {
        return {
            appTitle: "Media Demo",
            frameWidth: this.width.toInt(),
            frameHeight: this.height.toInt(),
            headless: isHeadless(),
            enableDebug: true,
            onDeinitApp: () => {
                console.log('[MEDIA-DEMO] on deinit app')
            }
        }
    }
}

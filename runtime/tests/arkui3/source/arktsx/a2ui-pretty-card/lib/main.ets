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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    AppEntryLauncher,
    ApplicationContext,
    ApplicationEntry,
    ApplicationOptions,
    Column,
    RunApplication,
    Alignment,
    UserView,
    Image,
    indents,
    SizePolicy,
    Text,
    getGraspProxyEnv,
    VerticalSpace
} from 'arktsx.ui'
import { Libc } from 'arktsx.libc'
import { $r } from './res/resources'

@memo
function PrettyCardApp(context: ApplicationContext, userData?: jsonx.JsonElement) {
    const endpoint = userData?.tryGetString("endpoint") ?? ""
    const endpointLabel = endpoint.length > 0 ? `endpoint:\n\n${endpoint}` : "no endpoint"
    Column({
        contentAlignment: Alignment.Center,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        // TODO: real A2UI pretty card impl is pending here
        Text(endpointLabel, { fontSize: 18, margin: indents(0, 0, 0, 20) })
        VerticalSpace(20)
        Image($r.drawables.demo, { width: 72, height: 72 })
    }
}

// Desktop entry point
function main() {
    Libc.initCrashHandlers();
    RunApplication(PrettyCardApp, {
        appTitle: "a2ui-pretty-card",
        graspUrl: getGraspProxyEnv(),
    });
}

// Mobile entry point. The native glue calls start(width, height, userData)
// with the host-supplied user data as JSON text (empty string when unset).
export class MainLauncher extends AppEntryLauncher {
    static start(width: long, height: long, userData: string): void {
        console.log(`[MainLauncher] start: width=${width} height=${height}`)
        AppEntryLauncher.start(new MainUserView(width, height), userData)
    }
}

class MainUserView extends UserView {
    private width: long
    private height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
    }

    getApp(): ApplicationEntry {
        return PrettyCardApp
    }

    getOptions(): ApplicationOptions {
        return {
            appTitle: "a2ui-pretty-card",
            bundleName: "com.arkui3.a2uiprettycard",
            frameWidth: this.width.toInt(),
            frameHeight: this.height.toInt(),
        }
    }
}

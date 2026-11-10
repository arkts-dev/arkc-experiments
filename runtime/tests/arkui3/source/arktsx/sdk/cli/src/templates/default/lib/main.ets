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
    ApplicationEntry,
    ApplicationOptions,
    AssetBundle,
    Column,
    FontFamily,
    RunApplication,
    Alignment,
    Text,
    UserView,
    Button,
    Image,
    SizePolicy,
    VerticalSpace,
    getGraspProxyEnv
} from 'arktsx.ui'
import {
    rememberAsyncState,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import { Libc } from 'arktsx.libc'
import { $r } from './res/resources'

class AppInfoData {
    about: string
    version: string

    constructor(about: string, version: string) {
        this.about = about
        this.version = version
    }
}

async function loadAppInfo(path: string): Promise<AppInfoData> {
    const text = await AssetBundle.shared.loadString(path)
    const element = JSON.parseJsonElement(text)
    const about = element.tryGetElement("about")
    const version = element.tryGetElement("version")
    return new AppInfoData(
        about !== undefined && about.jsonType === jsonx.JsonType.JsonString ? about.asString() : "",
        version !== undefined && version.jsonType === jsonx.JsonType.JsonString ? version.asString() : "",
    )
}


@memo
function HelloApp() {
  const name = rememberMutableState<string>("Clicked")
  const counter = rememberMutableState<number>(0)
  const info = rememberAsyncState<AppInfoData>(() => loadAppInfo($r.raw.appInfo))

  Column({
    contentGap: 10,
    contentAlignment: Alignment.Center,
    widthPolicy: SizePolicy.Stretched,
    heightPolicy: SizePolicy.Stretched,
  }) {
    Text($r.strings.greeting, {
      fontSize: 30,
      color: $r.colors.tip,
      fontFamily: FontFamily.fromUrl($r.fonts.harmonyOsSans),
    })
    Image($r.drawables.demo, { width: 72, height: 72 })
    VerticalSpace(20)
    Text(`${name.value} ${counter.value} times`, {
        fontSize: 24,
        color: $r.colors.text,
    })
    Button({
      text: $r.strings.clickMe,
      onClick: () => {
        counter.value = counter.value + 1
      }
    })
    VerticalSpace(20)
    Text(info.value?.about ?? "...", {
      fontSize: 20,
      color: $r.colors.accent,
    })
    Text(`version ${info.value?.version ?? "..."}`, {
      fontSize: 20,
      color: $r.colors.accent,
    })
  }
}

// Desktop entry point
function main() {
    Libc.initCrashHandlers();
    RunApplication(HelloApp, {
        appTitle: "{{appName}}",
        graspUrl: getGraspProxyEnv(),
    });
}

export class MainLauncher extends AppEntryLauncher {
    static start(width: long, height: long, userData: string): void {
        console.log(`[MainLauncher] start: width=${height} height=${height}`)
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
        return HelloApp
    }

    getOptions(): ApplicationOptions {
        return {
            appTitle: "{{appName}}",
            bundleName: "{{bundleName}}",
            frameWidth: this.width.toInt(),
            frameHeight: this.height.toInt(),
        }
    }
}

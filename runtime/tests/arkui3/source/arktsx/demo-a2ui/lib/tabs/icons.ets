/* Copyright (c) 2026 Huawei Device Co., Ltd.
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
    Row,
    Column,
    MockSurface,
    Icon
} from "arktsx.a2ui" // TODO fix runtime linker error in this case
import {
    Component
} from "arktsx.ui"

@memo
export function TabIcons(): void {
    MockSurface() {
        Component({
            width: 400,
            height: 400
        }) {
            Column({}) {
                Row({}) {
                    Icon({ name: "accountcircle" })
                    Icon({ name: "add" })
                    Icon({ name: "arrowback" })
                    Icon({ name: "arrowforward" })
                    Icon({ name: "attachfile" })
                    Icon({ name: "calendartoday" })
                    Icon({ name: "call" })
                    Icon({ name: "camera" })
                    Icon({ name: "check" })
                    Icon({ name: "close" })
                }
                Row({}) {
                    Icon({ name: "delete" })
                    Icon({ name: "download" })
                    Icon({ name: "edit" })
                    Icon({ name: "event" })
                    Icon({ name: "error" })
                    Icon({ name: "fastforward" })
                    Icon({ name: "favorite" })
                    Icon({ name: "favoriteoff" })
                    Icon({ name: "folder" })
                    Icon({ name: "help" })
                }
                Row({}) {
                    Icon({ name: "home" })
                    Icon({ name: "info" })
                    Icon({ name: "locationon" })
                    Icon({ name: "lock" })
                    Icon({ name: "lockopen" })
                    Icon({ name: "mail" })
                    Icon({ name: "menu" })
                    Icon({ name: "morevert" })
                    Icon({ name: "morehoriz" })
                    Icon({ name: "notificationsoff" })
                }
                Row({}) {
                    Icon({ name: "notifications" })
                    Icon({ name: "pause" })
                    Icon({ name: "payment" })
                    Icon({ name: "person" })
                    Icon({ name: "phone" })
                    Icon({ name: "photo" })
                    Icon({ name: "play" })
                    Icon({ name: "print" })
                    Icon({ name: "refresh" })
                    Icon({ name: "rewind" })
                }
                Row({}) {
                    Icon({ name: "search" })
                    Icon({ name: "send" })
                    Icon({ name: "settings" })
                    Icon({ name: "share" })
                    Icon({ name: "shoppingcart" })
                    Icon({ name: "skipnext" })
                    Icon({ name: "skipprevious" })
                    Icon({ name: "star" })
                    Icon({ name: "starhalf" })
                    Icon({ name: "staroff" })
                }
                Row({}) {
                    Icon({ name: "stop" })
                    Icon({ name: "upload" })
                    Icon({ name: "visibility" })
                    Icon({ name: "visibilityoff" })
                    Icon({ name: "volumedown" })
                    Icon({ name: "volumemute" })
                    Icon({ name: "volumeoff" })
                    Icon({ name: "volumeup" })
                    Icon({ name: "warning" })
                }
            }
        }
    }
}

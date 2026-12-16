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

import { memo } from 'arkui.incremental.runtime.annotations'
import { contextLocal, contextLocalValue } from "arkui.incremental.runtime"
import {
    Component,
    UseStyle,
    ThemeStyle,
    AmbientTheme,
    SizePolicy,
    Text as ArkText,
    ImageByPathSVG,
    ImageStyle,
    Color
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DataBinding,
    UseA2UIStyle
} from "./types"
import { currentDynamicValueResolver } from "./state"
import {
    getIconSvgPath
} from "./icon-svgs"

export enum IconName {
    AccountCircle,
    Add,
    ArrowBack,
    ArrowForward,
    AttachFile,
    CalendarToday,
    Call,
    Camera,
    Check,
    Close,
    Delete,
    Download,
    Edit,
    Event,
    Error,
    FastForward,
    Favorite,
    FavoriteOff,
    Folder,
    Help,
    Home,
    Info,
    LocationOn,
    Lock,
    LockOpen,
    Mail,
    Menu,
    MoreVert,
    MoreHoriz,
    NotificationsOff,
    Notifications,
    Pause,
    Payment,
    Person,
    Phone,
    Photo,
    Play,
    Print,
    Refresh,
    Rewind,
    Search,
    Send,
    Settings,
    Share,
    ShoppingCart,
    SkipNext,
    SkipPrevious,
    Star,
    StarHalf,
    StarOff,
    Stop,
    Upload,
    Visibility,
    VisibilityOff,
    VolumeDown,
    VolumeMute,
    VolumeOff,
    VolumeUp,
    Warning,
    // custom icons should be placed below
    VerticalTimelinePoint,
}

/** Standalone enum parsing function */
export function parseIconName(value: string): IconName | undefined {
    switch (value.toLowerCase()) {
        case "accountcircle": return IconName.AccountCircle
        case "add": return IconName.Add
        case "arrowback": return IconName.ArrowBack
        case "arrowforward": return IconName.ArrowForward
        case "attachfile": return IconName.AttachFile
        case "calendartoday": return IconName.CalendarToday
        case "call": return IconName.Call
        case "camera": return IconName.Camera
        case "check": return IconName.Check
        case "close": return IconName.Close
        case "delete": return IconName.Delete
        case "download": return IconName.Download
        case "edit": return IconName.Edit
        case "event": return IconName.Event
        case "error": return IconName.Error
        case "fastforward": return IconName.FastForward
        case "favorite": return IconName.Favorite
        case "favoriteoff": return IconName.FavoriteOff
        case "folder": return IconName.Folder
        case "help": return IconName.Help
        case "home": return IconName.Home
        case "info": return IconName.Info
        case "locationon": return IconName.LocationOn
        case "lock": return IconName.Lock
        case "lockopen": return IconName.LockOpen
        case "mail": return IconName.Mail
        case "menu": return IconName.Menu
        case "morevert": return IconName.MoreVert
        case "morehoriz": return IconName.MoreHoriz
        case "notificationsoff": return IconName.NotificationsOff
        case "notifications": return IconName.Notifications
        case "pause": return IconName.Pause
        case "payment": return IconName.Payment
        case "person": return IconName.Person
        case "phone": return IconName.Phone
        case "photo": return IconName.Photo
        case "play": return IconName.Play
        case "print": return IconName.Print
        case "refresh": return IconName.Refresh
        case "rewind": return IconName.Rewind
        case "search": return IconName.Search
        case "send": return IconName.Send
        case "settings": return IconName.Settings
        case "share": return IconName.Share
        case "shoppingcart": return IconName.ShoppingCart
        case "skipnext": return IconName.SkipNext
        case "skipprevious": return IconName.SkipPrevious
        case "star": return IconName.Star
        case "starhalf": return IconName.StarHalf
        case "staroff": return IconName.StarOff
        case "stop": return IconName.Stop
        case "upload": return IconName.Upload
        case "visibility": return IconName.Visibility
        case "visibilityoff": return IconName.VisibilityOff
        case "volumedown": return IconName.VolumeDown
        case "volumemute": return IconName.VolumeMute
        case "volumeoff": return IconName.VolumeOff
        case "volumeup": return IconName.VolumeUp
        case "warning": return IconName.Warning
        case 'vertical-timeline-point': return IconName.VerticalTimelinePoint
        default: return undefined
    }
}

export class IconOptions extends CatalogComponentCommonOptions {
    /** Required: The name of the icon to display (enum or path object) */
    name: DynamicString

    constructor() {
        super()
        this.name = "stop"
    }

    constructor(id: string, name: DynamicString) {
        super(id)
        this.name = name
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): IconOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract name field - can be string enum or object with path
        const nameElem = jsonElement.tryGetElement("name")
        if (nameElem === undefined) {
            return undefined
        }

        // Parse as DynamicString (string or DataBinding)
        const name = DynamicParser.parseDynamicString(nameElem)
        if (name === undefined) {
            return undefined
        }

        // If it's a string, validate it's a valid icon name
        if (name instanceof string) {
            const iconName = parseIconName(name)
            if (iconName === undefined) {
                return undefined
            }
            // name is already a valid string, keep it as is
        }
        // If it's DataBinding, accept it as is

        const options = new IconOptions(commonOptions.id, name)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan
        return options
    }
}

@memo
export function Icon(options: IconOptions): void {
    let resolver = currentDynamicValueResolver()
    const iconNameStr = resolver.resolveDynamicString(options.name)
    const iconName = iconNameStr !== undefined && iconNameStr.length > 0 ? parseIconName(iconNameStr) : undefined
    UseA2UIStyle(options)
    if (iconName) {
        // ImageByPathSVG have internal logic that inherits standard themed style for Icon
        ImageByPathSVG(
            getIconSvgPath(iconName),
            undefined
        ) {
            let componentScope = contextLocal<string>("arktsx.a2ui.componentScope")
            if (componentScope?.value == "button") {
                UseStyle({
                    foreground: contextLocalValue<Color>("arktsx.a2ui.componentScopeForeground")
                })
            } else {
                // if foreground is not set, use the gray color for icons
                const color = contextLocal<Color>("arktsx.a2ui.componentScopeForeground")
                UseStyle({ foreground: color?.value ?? AmbientTheme().colors.foreground.level2 })
            }
        }
    }
}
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

import { Graphics, PlatformOS } from './generated/Graphics'
import { Key } from './key'

/** Dispatch an accessibility event to the platform a11y service. No-op on non-Android platforms. */
export function a11ySendEvent(eventType: int): void {
    Graphics.a11ySendEvent(eventType)
}

/**
 * Operating system and platform descriptor.
 */
export enum OS {
    Unknown,
    OpenHarmony,
    Harmony,
    Android,
    Linux,
    Windows,
    MacOS,
    IOS,
    Web,
}

/**
 * CPU or VM architecture.
 */
export enum CPU {
    Wasm32,
    X64,
    Arm32,
    Arm64,
    Unknown
}

function osArchPrefix(): string {
    if (Platform.os == OS.Windows)
        return ""
    else
        return "lib"
}

function osArchSuffix(): string {
    let base = "-" + Platform.osName.toLowerCase() + "-" + Platform.cpuName.toLowerCase()
    if (Platform.os == OS.Windows)
        return base + ".dll"
    else if (Platform.os == OS.MacOS)
        return base + ".dylib"
    else
        return base + ".so"
}

/**
 * Access to current platform.
 */
export class Platform {
    /**
     * OS an applications runs upon.
     */
    static get os(): OS {
        const result = PlatformOS.currentOS()
        switch (result) {
            case 0: return OS.Unknown
            case 1: return OS.OpenHarmony
            case 2: return OS.Harmony
            case 3: return OS.Android
            case 4: return OS.Linux
            case 5: return OS.Windows
            case 6: return OS.MacOS
            case 7: return OS.IOS
            case 8: return OS.Web
            default: return OS.Unknown
        }
    }
    /**
     * CPU an applications runs upon.
     */
    static get cpu(): CPU {
        const result = 2; // PlatformOS.currentOS()
        switch (result) {
            case 1: return CPU.Wasm32
            case 2: return CPU.X64
            case 3: return CPU.Arm64
            case 4: return CPU.Arm32
            default: return CPU.Unknown
        }
    }
    /**
     * The human readable OS name.
     */
    static get osName(): string {
        return OS[Platform.os]
    }
    /**
     * The human readable CPU name.
     */
    static get cpuName(): string {
        return CPU[Platform.cpu]
    }
    /**
     * Name for platform-specific native library.
     */
    static libName(name: string): string {
        return osArchPrefix() + name + osArchSuffix()
    }
    /**
     * If operating system is typically mobile.
     */
    static isMobile(): boolean {
        return Platform.os == OS.Android ||
            Platform.os == OS.OpenHarmony ||
            Platform.os == OS.IOS
    }
    /**
     * If operating system is desktop.
     */
    static isDesktop(): boolean {
        return Platform.os == OS.Windows ||
            Platform.os == OS.Linux ||
            Platform.os == OS.MacOS
    }
    /**
     * If running inside the Web browser.
     */
    static isWeb(): boolean {
        return Platform.os == OS.Web
    }

    static get defaultFontFamilies(): string[] {
        switch (Platform.os) {
        case OS.OpenHarmony: return OHOSFontFamilies
        case OS.MacOS: return MacOSFontFamilies
        case OS.IOS: return IosOSFontFamilies
        case OS.Linux: return LinuxOSFontFamilies
        case OS.Windows: return WindowsOSFontFamilies
        default: return []
        }
    }
}

export function getTimestamp(): long {
    return Date.now()
}

const OHOSFontFamilies = [
    "HarmonyOS Sans",
    "HarmonyOS Sans Condensed",
    "HarmonyOS Sans SC",
    "HarmonyOS Sans TC",
    "HarmonyOS Sans Naskh Arabic",
    "HarmonyOS Sans Naskh Arabic UI",
]

const MacOSFontFamilies = [
    "Helvetica Neue",
    "Helvetica",
    "Apple Color Emoji",
]

const IosOSFontFamilies = [
    "Helvetica Neue",
    "Helvetica",
    "Apple Color Emoji",
]

const LinuxOSFontFamilies = [
    "Noto Sans",
    "Noto Sans CJK SC",
    "Noto Sans CJK TC",
    "Noto Sans CJK JP",
    "Noto Sans CJK KR",
    "Noto Naskh Arabic",
    "Noto Sans Arabic",
    "Noto Kufi Arabic",
    "Noto Color Emoji",
    "Noto Sans Symbols 2",
    "HMOS Color Emoji",
]

const WindowsOSFontFamilies = [
    "Segoe UI",
    "Arial",
    "Segoe UI Emoji",
]

function buildGlfwKey(): Map<int, Key> {
    const map = new Map<int, Key>()
    map.set(65, Key.A)
    map.set(83, Key.S)
    map.set(68, Key.D)
    map.set(70, Key.F)
    map.set(72, Key.H)
    map.set(71, Key.G)
    map.set(90, Key.Z)
    map.set(88, Key.X)
    map.set(67, Key.C)
    map.set(86, Key.V)
    map.set(66, Key.B)
    map.set(81, Key.Q)
    map.set(87, Key.W)
    map.set(69, Key.E)
    map.set(82, Key.R)
    map.set(89, Key.Y)
    map.set(84, Key.T)
    map.set(85, Key.U)
    map.set(73, Key.I)
    map.set(80, Key.P)
    map.set(76, Key.L)
    map.set(74, Key.J)
    map.set(75, Key.K)
    map.set(78, Key.N)
    map.set(77, Key.M)
    map.set(79, Key.O)
    map.set(49, Key.Number1)
    map.set(50, Key.Number2)
    map.set(51, Key.Number3)
    map.set(52, Key.Number4)
    map.set(53, Key.Number5)
    map.set(54, Key.Number6)
    map.set(55, Key.Number7)
    map.set(56, Key.Number8)
    map.set(57, Key.Number9)
    map.set(48, Key.Number0)
    map.set(93, Key.CloseBracket)
    map.set(91, Key.OpenBracket)
    map.set(39, Key.Quote)
    map.set(59, Key.Semicolon)
    map.set(47, Key.Slash)
    map.set(44, Key.Comma)
    map.set(92, Key.Backslash)
    map.set(46, Key.Period)
    map.set(96, Key.BackQuote)
    map.set(61, Key.Equals)
    map.set(45, Key.Minus)
    map.set(257, Key.Enter)
    map.set(256, Key.Escape)
    map.set(258, Key.Tab)
    map.set(259, Key.Backspace)
    map.set(32, Key.Space)
    map.set(280, Key.CapsLock)
    map.set(340, Key.LeftShift)
    map.set(341, Key.LeftControl)
    map.set(343, Key.LeftMeta)
    map.set(342, Key.LeftAlt)
    map.set(344, Key.RightShift)
    map.set(345, Key.RightControl)
    map.set(346, Key.RightAlt)
    map.set(347, Key.RightMeta)
    map.set(348, Key.Menu)
    map.set(265, Key.Up)
    map.set(264, Key.Down)
    map.set(263, Key.Left)
    map.set(262, Key.Right)
    map.set(290, Key.F1)
    map.set(291, Key.F2)
    map.set(292, Key.F3)
    map.set(293, Key.F4)
    map.set(294, Key.F5)
    map.set(295, Key.F6)
    map.set(296, Key.F7)
    map.set(297, Key.F8)
    map.set(298, Key.F9)
    map.set(299, Key.F10)
    map.set(300, Key.F11)
    map.set(301, Key.F12)
    map.set(283, Key.PrintScreen)
    map.set(281, Key.ScrollLock)
    map.set(284, Key.Pause)
    map.set(260, Key.Insert)
    map.set(268, Key.Home)
    map.set(266, Key.PageUp)
    map.set(261, Key.Delete)
    map.set(269, Key.End)
    map.set(267, Key.PageDown)
    map.set(282, Key.NumLock)
    map.set(320, Key.Numpad0)
    map.set(321, Key.Numpad1)
    map.set(322, Key.Numpad2)
    map.set(323, Key.Numpad3)
    map.set(324, Key.Numpad4)
    map.set(325, Key.Numpad5)
    map.set(326, Key.Numpad6)
    map.set(327, Key.Numpad7)
    map.set(328, Key.Numpad8)
    map.set(329, Key.Numpad9)
    map.set(335, Key.NumpadEnter)
    map.set(334, Key.NumpadAdd)
    map.set(333, Key.NumpadSubtract)
    map.set(332, Key.NumpadMultiply)
    map.set(331, Key.NumpadDivide)
    map.set(330, Key.NumpadDecimal)
    return map
}

const GlfwKey = buildGlfwKey()

function buildAndroidKey(): Map<int, Key> {
    const map = new Map<int, Key>()
    map.set(29, Key.A)
    map.set(47, Key.S)
    map.set(32, Key.D)
    map.set(34, Key.F)
    map.set(36, Key.H)
    map.set(35, Key.G)
    map.set(54, Key.Z)
    map.set(52, Key.X)
    map.set(31, Key.C)
    map.set(50, Key.V)
    map.set(30, Key.B)
    map.set(45, Key.Q)
    map.set(51, Key.W)
    map.set(33, Key.E)
    map.set(46, Key.R)
    map.set(53, Key.Y)
    map.set(48, Key.T)
    map.set(49, Key.U)
    map.set(37, Key.I)
    map.set(44, Key.P)
    map.set(40, Key.L)
    map.set(38, Key.J)
    map.set(39, Key.K)
    map.set(42, Key.N)
    map.set(41, Key.M)
    map.set(43, Key.O)
    map.set(8, Key.Number1)
    map.set(9, Key.Number2)
    map.set(10, Key.Number3)
    map.set(11, Key.Number4)
    map.set(12, Key.Number5)
    map.set(13, Key.Number6)
    map.set(14, Key.Number7)
    map.set(15, Key.Number8)
    map.set(16, Key.Number9)
    map.set(7, Key.Number0)
    map.set(72, Key.CloseBracket)
    map.set(71, Key.OpenBracket)
    map.set(68, Key.Quote)
    map.set(74, Key.Semicolon)
    map.set(76, Key.Slash)
    map.set(55, Key.Comma)
    map.set(73, Key.Backslash)
    map.set(56, Key.Period)
    map.set(75, Key.BackQuote)
    map.set(70, Key.Equals)
    map.set(69, Key.Minus)
    map.set(66, Key.Enter)
    map.set(111, Key.Escape)
    map.set(61, Key.Tab)
    map.set(67, Key.Backspace)
    map.set(62, Key.Space)
    map.set(115, Key.CapsLock)
    map.set(59, Key.LeftShift)
    map.set(113, Key.LeftControl)
    map.set(117, Key.LeftMeta)
    map.set(57, Key.LeftAlt)
    map.set(60, Key.RightShift)
    map.set(114, Key.RightControl)
    map.set(58, Key.RightAlt)
    map.set(118, Key.RightMeta)
    map.set(82, Key.Menu)
    map.set(19, Key.Up)
    map.set(20, Key.Down)
    map.set(21, Key.Left)
    map.set(22, Key.Right)
    map.set(131, Key.F1)
    map.set(132, Key.F2)
    map.set(133, Key.F3)
    map.set(134, Key.F4)
    map.set(135, Key.F5)
    map.set(136, Key.F6)
    map.set(137, Key.F7)
    map.set(138, Key.F8)
    map.set(139, Key.F9)
    map.set(140, Key.F10)
    map.set(141, Key.F11)
    map.set(142, Key.F12)
    map.set(120, Key.PrintScreen)
    map.set(116, Key.ScrollLock)
    map.set(121, Key.Pause)
    map.set(124, Key.Insert)
    map.set(122, Key.Home)
    map.set(92, Key.PageUp)
    map.set(112, Key.Delete)
    map.set(123, Key.End)
    map.set(93, Key.PageDown)
    map.set(143, Key.NumLock)
    map.set(144, Key.Numpad0)
    map.set(145, Key.Numpad1)
    map.set(146, Key.Numpad2)
    map.set(147, Key.Numpad3)
    map.set(148, Key.Numpad4)
    map.set(149, Key.Numpad5)
    map.set(150, Key.Numpad6)
    map.set(151, Key.Numpad7)
    map.set(152, Key.Numpad8)
    map.set(153, Key.Numpad9)
    map.set(160, Key.NumpadEnter)
    map.set(157, Key.NumpadAdd)
    map.set(156, Key.NumpadSubtract)
    map.set(155, Key.NumpadMultiply)
    map.set(154, Key.NumpadDivide)
    map.set(158, Key.NumpadDecimal)
    return map
}

const AndroidKey = buildAndroidKey()

function buildIosKey(): Map<int, Key> {
    const map = new Map<int, Key>()
    map.set(4, Key.A)
    map.set(5, Key.B)
    map.set(6, Key.C)
    map.set(7, Key.D)
    map.set(8, Key.E)
    map.set(9, Key.F)
    map.set(10, Key.G)
    map.set(11, Key.H)
    map.set(12, Key.I)
    map.set(13, Key.J)
    map.set(14, Key.K)
    map.set(15, Key.L)
    map.set(16, Key.M)
    map.set(17, Key.N)
    map.set(18, Key.O)
    map.set(19, Key.P)
    map.set(20, Key.Q)
    map.set(21, Key.R)
    map.set(22, Key.S)
    map.set(23, Key.T)
    map.set(24, Key.U)
    map.set(25, Key.V)
    map.set(26, Key.W)
    map.set(27, Key.X)
    map.set(28, Key.Y)
    map.set(29, Key.Z)
    map.set(158, Key.Enter)
    map.set(42, Key.Backspace)
    /* TODO: add key */
    return map
}

const IosKey = buildIosKey()

export function keyToPlatformCode(key: int): int {
    const map = Platform.os === OS.Android ? AndroidKey : GlfwKey
    for (let code: int = 0; code < 500; code++) {
        if (map.has(code)) {
            const value = map.get(code)
            if (value !== undefined && value.valueOf() === key) {
                return code
            }
        }
    }
    return key
}

export function fromKeyCode(keyCode: int): Key {
    switch (Platform.os) {
        case OS.Android:
            if (AndroidKey.has(keyCode)) {
                return AndroidKey.get(keyCode)!
            }
            break;
        case OS.IOS:
            if(IosKey.has(keyCode)) {
                return IosKey.get(keyCode)!
            }
            break;
        default:
            if (GlfwKey.has(keyCode)) {
                return GlfwKey.get(keyCode)!
            }
            break;
    }
    return Key.Unknown
}

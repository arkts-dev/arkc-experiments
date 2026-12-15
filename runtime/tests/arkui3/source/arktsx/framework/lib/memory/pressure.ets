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

import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"
import { ImagePainterLoader } from "../graphics/imagePainter"
import { DataLoader } from "../utils/loader"

/**
 * How hard the system is asking for memory back. Values match the OHOS
 * `AbilityConstant.MemoryLevel` members (MODERATE=0, LOW=1, CRITICAL=2) so a
 * platform host can forward its level without a lookup table.
 */
export enum MemoryLevel {
    Moderate = 0,
    Low = 1,
    Critical = 2,
}

/** A cache (or anything else holding reclaimable memory) that can shrink on demand. */
export interface MemoryPressureListener {
    /**
     * `fraction` is the share of its normal budget the holder may keep: 1 is a
     * no-op (nothing to do), 0 drops everything not currently in use. The scale
     * runs the same way as `MemoryPressure.fractionFor` and `Loader.trim`.
     */
    onMemoryPressure(fraction: double, level: MemoryLevel): void
}

/** Default RSS thresholds for platforms that report nothing (desktop Linux). */
const DEFAULT_LOW_KB: long = 1536 * 1024
const DEFAULT_CRITICAL_KB: long = 3072 * 1024
/** Don't re-notify on every sampled frame while above the threshold. */
const NOTIFY_COOLDOWN_MS: long = 30000

/**
 * System memory pressure, funnelled into one place so caches can react.
 *
 * Sources, by platform:
 *   - OHOS: `EntryAbility.onMemoryLevel` → send `FrameEventType::LowMemory` /
 *     `CriticalMemory` over the peer event channel (not wired yet).
 *   - Android: `Activity.onTrimMemory` / `onLowMemory` — the host is Kotlin, so
 *     it needs an interop hop before it can call `notify` (not wired yet).
 *   - iOS: `applicationDidReceiveMemoryWarning` — same, the host is Obj-C
 *     (not wired yet).
 *   - Linux/desktop: no OS callback exists, so `observeRss` (fed by the frame
 *     loop's RSS sampling) applies thresholds instead.
 *
 * So today only the RSS path reaches `notify`; the mobile event kinds exist on
 * both sides of the channel (see `FrameEventType`) and wait for a sender in each
 * host — the enum member alone changes nothing.
 *
 * Trimming is deliberately mild and lease-aware: dropping a decoded image that a
 * mounted node is painting would blank the screen, so holders only shrink what
 * nobody is using (see `Loader.trim`).
 */
export class MemoryPressure {
    private static listeners: MemoryPressureListener[] = []
    private static level: MemoryLevel = MemoryLevel.Moderate
    private static lastNotifyMs: long = 0
    private static lastObservedLevel: MemoryLevel = MemoryLevel.Moderate
    /**
     * Thresholds, read from the environment once (0 = not read yet).
     *
     * `observeRss` runs on every RSS sample — about once a second for the life of
     * the process — and an env read is an interop call, so the two lookups happen
     * on the first sample instead of on all of them.
     */
    private static lowKb: long = 0
    private static criticalKb: long = 0

    /** Register an app-owned cache. Framework caches are handled internally. */
    static register(listener: MemoryPressureListener): void {
        MemoryPressure.listeners.push(listener)
    }

    /** Current pressure level (the last one reported). */
    static currentLevel(): MemoryLevel {
        return MemoryPressure.level
    }

    /**
     * Report system memory pressure. Idempotent per level. Runs the trims
     * synchronously, so it must be called on the UI thread — the caches it
     * touches belong to the render loop.
     */
    static notify(level: MemoryLevel, reason: string): void {
        MemoryPressure.level = level
        const fraction = MemoryPressure.fractionFor(level)
        console.log(`[MemoryPressure] ${MemoryLevel[level]} (${reason}) -> caches keep ${Math.round(fraction * 100)}%`)
        ImagePainterLoader.onMemoryPressure(fraction)
        DataLoader.onMemoryPressure(fraction)
        for (let i = 0; i < MemoryPressure.listeners.length; i++) {
            MemoryPressure.listeners[i].onMemoryPressure(fraction, level)
        }
    }

    /**
     * Feed a sampled RSS reading (desktop path). Applies the thresholds above,
     * with hysteresis so a client hovering at the line does not trim every frame.
     */
    static observeRss(rssKb: long): void {
        if (MemoryPressure.lowKb === 0) {
            MemoryPressure.lowKb = MemoryPressure.envKb("MEMORY_LOW_KB", DEFAULT_LOW_KB)
            MemoryPressure.criticalKb = MemoryPressure.envKb("MEMORY_CRITICAL_KB", DEFAULT_CRITICAL_KB)
        }
        const low = MemoryPressure.lowKb
        const critical = MemoryPressure.criticalKb
        let level = MemoryLevel.Moderate
        if (rssKb >= critical) {
            level = MemoryLevel.Critical
        } else if (rssKb >= low) {
            level = MemoryLevel.Low
        }
        if (level == MemoryPressure.lastObservedLevel && level == MemoryLevel.Moderate) return
        if (level.valueOf() < MemoryPressure.lastObservedLevel.valueOf()) {
            // Pressure eased: forget it, so the next climb notifies again.
            MemoryPressure.lastObservedLevel = level
            return
        }
        const now = Libc.gettimeofday_us() / 1000
        const cooled = now - MemoryPressure.lastNotifyMs >= NOTIFY_COOLDOWN_MS
        if (level == MemoryPressure.lastObservedLevel && !cooled) return
        MemoryPressure.lastObservedLevel = level
        MemoryPressure.lastNotifyMs = now
        MemoryPressure.notify(level, `rss ${(rssKb / 1024).toInt()} MB`)
    }

    /** Share of its normal budget a holder may keep at this level. */
    private static fractionFor(level: MemoryLevel): double {
        if (level == MemoryLevel.Critical) return 0.0
        if (level == MemoryLevel.Low) return 0.25
        return 0.5
    }

    private static envKb(name: string, fallback: long): long {
        const raw = Process.current().getEnv(name)
        if (raw.length === 0) return fallback
        const parsed = Number.parseInt(raw)
        return Number.isNaN(parsed) ? fallback : parsed.toLong()
    }
}

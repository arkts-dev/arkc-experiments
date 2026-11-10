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

import { Data, Typeface } from "arktsx.graphics"
import { DirectBuffer, existsSync } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import { ImagePainter, loadPainter } from "../graphics/imagePainter"
import { FontFamily, FontLoader } from "../graphics/fonts"
import { DataLoader } from "./loader"

/**
 * Asset bundle for loading application assets.
 *
 * Assets are resolved via the asset:// URL scheme, which is intercepted
 * by DataLoader and resolved against the configured asset root directory.
 *
 * If a path already contains a URL scheme (e.g. http://, file://),
 * it is returned as-is (pass-through).
 *
 * Usage:
 *   const bundle = new AssetBundle()
 *   const image = await bundle.loadImage("images/logo.png")
 *   const jsonStr = await bundle.loadString("config/settings.json")
 */
export class AssetBundle {
    /** Default AssetBundle instance with empty prefix. */
    static readonly shared: AssetBundle = new AssetBundle()

    /** Prefix prepended to all asset paths (e.g. ""). */
    private prefix: string

    /**
     * @param prefix Asset root prefix. Defaults to "".
     *              The prefix is normalized to end with "/".
     */
    constructor(prefix: string = "") {
        // Normalize: ensure trailing "/" for non-empty prefixes
        if (prefix.length > 0 && !prefix.endsWith("/")) {
            this.prefix = prefix + "/"
        } else {
            this.prefix = prefix
        }
    }

    /** Build the full asset:// URL for a relative path.
     *  If the path already contains a scheme (e.g. http://, file://), it is returned as-is. */
    private assetUrl(path: string): string {
        if (path.includes("://")) return path
        return `asset://${this.prefix}${path}`
    }

    /**
     * Load a string asset (JSON, text, etc.).
     * @param path Path relative to the asset root (e.g. "config/settings.json").
     */
    async loadString(path: string): Promise<string> {
        const url = this.assetUrl(path)
        const data = await DataLoader.load(url)
        const size = data.size
        if (size === 0) {
            return ""
        }
        const buffer = new DirectBuffer(data.writableData(), size)
        const usedBytes = new OutI32()
        return buffer.decodeToString(0, size, usedBytes)
    }

    /**
     * Load a raw binary data asset.
     * @param path Path relative to the asset root.
     */
    async loadData(path: string): Promise<Data> {
        const url = this.assetUrl(path)
        return DataLoader.load(url)
    }

    /**
     * Load an image asset as an ImagePainter (supports PNG, JPEG, SVG, WebP, etc.).
     * @param path Path relative to the asset root (e.g. "images/logo.png").
     */
    async loadImage(path: string): Promise<ImagePainter> {
        const url = this.assetUrl(path)
        return loadPainter(url)
    }

    /**
     * Load a font asset (TTF, OTF, WOFF, WOFF2).
     * @param path Path relative to the asset root (e.g. "fonts/Roboto.ttf").
     * @returns Typeface or undefined if loading fails.
     */
    async loadFont(path: string): Promise<Typeface | undefined> {
        const url = this.assetUrl(path)
        const fontFamily = FontFamily.fromUrl(url)
        return FontLoader.load(fontFamily)
    }

    /**
     * Check whether an asset file exists.
     * @param path Path relative to the asset root.
     */
    hasAsset(path: string): boolean {
        const url = this.assetUrl(path)
        if (url.startsWith("asset://")) {
            const relativePath = url.substring("asset://".length)
            if (DataLoader.isUnsafeAssetPath(relativePath)) {
                return false
            }
            const root = DataLoader.assetRoot ?? "."
            const filePath = `${root}/${relativePath}`
            // stat-based check: Dir.stat reports a missing file as a zeroed
            // FileStat (never throws), and it must not map the whole file
            // just to answer a boolean question.
            return existsSync(filePath)
        }
        // For non-asset URLs, try as local file path
        return existsSync(url)
    }

    /**
     * Prefetch multiple assets in the background.
     * Errors are logged but not thrown.
     * @param paths Array of paths relative to the asset root.
     */
    prefetchAssets(paths: string[]): void {
        for (const path of paths) {
            const url = this.assetUrl(path)
            // Trigger async loading in background — don't await
            DataLoader.load(url).catch((error: Error) => {
                console.log(`[AssetBundle] Prefetch failed for ${path}: ${error.message}`)
            })
        }
    }
}

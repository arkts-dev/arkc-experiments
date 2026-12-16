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

import { Loader, DataLoader } from "../utils/loader"
import { LruCache } from "../utils/cache"
import {
    Data,
    FontCollection,
    FontMgr,
    Typeface,
    TypefaceFontProvider,
    Platform,
} from "arktsx.graphics"

export interface FontCacheSizes {
    loaderCacheSize: int
    registeredCacheSize: int
}

/*
Represents a font family for use in [TextStyle.fontFamily].

Use [FontFamily.Default] for the system default. Use [FontFamily.fromUrl]
to load a custom font from a URL or file path.

```ets
Text("Hello", {
  fontFamily: FontFamily.Default
})

// Custom font
Text("Branded", {
  fontFamily: FontFamily.fromUrl("/fonts/Inter-Regular.ttf")
})
```

See also: [TextStyle.fontFamily], [FontStyle], [Typeface]
*/
export class FontFamily {
    constructor() {}

    toString(): string {
        return "Default"
    }

    private static _default: FontFamily|undefined = undefined
    static get Default(): FontFamily {
        if (!FontFamily._default) {
            FontFamily._default = new DefaultFontFamily()
        }
        return FontFamily._default!
    }

    public static fromUrl(url: string): FontFamily {
        return new UrlFontFamily(url)
    }
}

class DefaultFontFamily extends FontFamily {
    constructor() {super()}
}

class UrlFontFamily extends FontFamily {
    public url: string

    constructor(url: string) {
        super()
        this.url = url
    }

    override toString(): string {
        return this.url
    }
}

/**
 * Class to load, resolve and cache typefaces
 */

export class FontLoader {

    private static fontLoader: FontLoader = new FontLoader()
    private static loaderCacheSize: int = 100
    private static registeredCacheSize: int = 100

    static configure(loaderCacheSize?: int, registeredCacheSize?: int): void {
        if (loaderCacheSize !== undefined) {
            FontLoader.loaderCacheSize = loaderCacheSize
            FontLoader.defaultLoader.loader?.clearCache()
            FontLoader.defaultLoader.loader = undefined
        }
        if (registeredCacheSize !== undefined) {
            FontLoader.registeredCacheSize = registeredCacheSize
            // Recreate fontLoader instance with new cache size
            FontLoader.fontLoader = new FontLoader()
            // Reset loader as well
            FontLoader.fontLoader.loader = undefined
        }
    }

    /**
     * Get current cache sizes.
     * @returns Object with loaderCacheSize and registeredCacheSize
     */
    static getCacheConfig(): FontCacheSizes {
        return {
            loaderCacheSize: FontLoader.loaderCacheSize,
            registeredCacheSize: FontLoader.registeredCacheSize
        }
    }
    private loader?: Loader<Typeface | undefined>
    private typefaceProvider: TypefaceFontProvider
    private _fontCollection: FontCollection
    private defTypeface: Typeface
    private readonly registered: LruCache<Typeface>

    constructor() {
        this.registered = new LruCache<Typeface>(FontLoader.registeredCacheSize)
        this.typefaceProvider = TypefaceFontProvider.make()
        this._fontCollection = FontCollection.make()
        this._fontCollection.setDefaultFontManager(FontMgr.defaultMgr(), "sans-serif")
        // Attach the TypefaceFontProvider as the asset font manager so custom
        // fonts registered via registerTypeface() are resolvable by family name.
        // The generated ArkTS bindings model TypefaceFontProvider and FontMgr as
        // sibling classes (no inheritance), but natively SkTypefaceFontProvider
        // derives from SkFontMgr, so wrap the shared pointer as an unmanaged FontMgr.
        this._fontCollection.setAssetFontManager(new FontMgr(this.typefaceProvider.ptr, false))
        this.defTypeface = Typeface.makeDefault()
    }

    static get defaultLoader(): FontLoader {
        return FontLoader.fontLoader
    }

    static get fontCollection() : FontCollection {
        return FontLoader.defaultLoader._fontCollection
    }

     static getLoaded(fontFamily: FontFamily | undefined): Typeface | undefined {
        if (fontFamily instanceof UrlFontFamily) {
            return FontLoader.defaultLoader.registered.get(fontFamily.url)
        }
        return FontLoader.defaultLoader.defTypeface
    }

    static load(fontFamily: FontFamily | undefined): Promise<Typeface | undefined> {
        if (fontFamily instanceof UrlFontFamily) {
            if (FontLoader.defaultLoader.registered.get(fontFamily.url)) {
                return Promise.resolve(FontLoader.defaultLoader.registered.get(fontFamily.url))
            }
            return FontLoader.defaultLoader.load(fontFamily.url)
        }
        return Promise.resolve(FontLoader.defaultLoader.defTypeface)
    }


    static resolve(typeface: Typeface | undefined): string[] {
        let res: string[] = []
        if (typeface !== undefined && typeface !== FontLoader.defaultLoader.defTypeface) {
            for (let family of typeface.fontFamilies) {
                res.push(family)
            }
        }
        // add default to support fallback is not provided by platform
        for (let family of Platform.defaultFontFamilies) {
            res.push(family)
        }
        return res
    }

    /**
     * Clear FontLoader caches (both loader cache and registered typeface cache).
     */
    static clearCache(): void {
        const loader = FontLoader.defaultLoader
        loader.loader?.clearCache()
        loader.registered.clear()
    }

    /**
     * Get FontLoader cache sizes.
     * @returns Object with loaderCacheSize and registeredCacheSize
     */
    static getCacheSizes(): FontCacheSizes {
        const loader = FontLoader.defaultLoader
        return {
            loaderCacheSize: loader.loader?.getCacheSize() ?? 0,
            registeredCacheSize: loader.registered.size
        }
    }

    private load(url: string): Promise<Typeface | undefined> {
        if (!this.loader) {
            this.loader = new Loader<Typeface|undefined>(
                (url: string) => {
                    // Route through DataLoader so asset:// (AssetBundle fonts)
                    // resolves the same way images do; it also covers file://,
                    // http(s)://, bundle:// and resource:// URLs.
                    return DataLoader.load(url)
                        .then((data: Data) => Typeface.makeFromData(data, 0))
                        .then((typeface: Typeface) => {
                            typeface.fontFamilies.forEach((fontFamily: string) => {
                                this.typefaceProvider.registerTypeface(typeface, fontFamily)
                            })
                        this.registered.set(url, typeface)
                        // Same cache invalidation as registerFontFile(): the
                        // newly registered faces must shadow resolutions that
                        // were already cached.
                        this._fontCollection.clearCaches()
                        return typeface
                    })
                    .catch((e: Error) => {
                        console.error("[FontLoader] failed to load " + url + ": " + e.message)
                        return undefined
                    })
            }, FontLoader.loaderCacheSize)
        }
        return this.loader!.load(url)
    }

    /**
     * The family name default-styled text requests on this platform — the
     * first entry of [Platform.defaultFontFamilies], or undefined when the
     * platform declares none.
     */
    static get defaultFamilyName(): string | undefined {
        const families = Platform.defaultFontFamilies
        return families.length > 0 ? families[0] : undefined
    }

    /**
     * Register a font file (TTF/OTF) from a local, cwd-relative path into the
     * shared FontCollection's asset provider, synchronously. Registered
     * families shadow the platform font manager (asset managers are consulted
     * first), so text using those families renders identically on every
     * machine — the basis for deterministic golden tests on CI runners whose
     * installed font set differs from the dev machine.
     *
     * An optional `alias` registers the face under an additional family name,
     * e.g. the platform's default family, so default-styled text resolves to
     * this file too. Returns false when the file cannot be read or parsed.
     */
    static registerFontFile(path: string, alias?: string): boolean {
        const loader = FontLoader.defaultLoader
        if (loader.registered.get(path)) {
            return true
        }
        const data = FontLoader.resolveFontData(path)
        if (!data) {
            console.error("[FontLoader] font file not found: " + path)
            return false
        }
        const typeface = Typeface.makeFromData(data, 0)
        typeface.fontFamilies.forEach((fontFamily: string) => {
            loader.typefaceProvider.registerTypeface(typeface, fontFamily)
        })
        if (alias !== undefined) {
            loader.typefaceProvider.registerTypeface(typeface, alias)
        }
        loader.registered.set(path, typeface)
        // The font collection caches family→typeface resolutions per
        // (families, style); a lookup that ran before this registration
        // (e.g. an app started earlier in the same process) would keep
        // serving the pre-registration match. Drop the caches so the new
        // faces are actually consulted.
        loader._fontCollection.clearCaches()
        return true
    }

    /**
     * Resolve a font path the same way DataLoader resolves asset:// URLs: a
     * direct file read first (absolute or CWD-relative paths), then against the
     * asset root (root/<path>, then root/assets/<path>). This lets golden tests
     * reference fonts by asset-relative path ("fonts/HarmonyOS_Sans.ttf") so
     * they resolve identically on the dev machine and CI, instead of a
     * CWD-relative "../../resources/fonts/..." that only works from one cwd.
     */
    private static resolveFontData(path: string): Data | undefined {
        const direct = Data.makeFromFileName(path)
        if (direct) {
            return direct
        }
        if (path.startsWith("/") || path.startsWith("file://")) {
            return undefined
        }
        const root = DataLoader.assetRoot ?? "."
        return Data.makeFromFileName(`${root}/${path}`)
            ?? Data.makeFromFileName(`${root}/assets/${path}`)
    }
}

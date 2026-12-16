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

import { memo, memo_skip } from 'arkui.incremental.runtime.annotations'
import { Color } from "./color"
import { DataLoader, Loader } from "../utils/loader"
import {
    Canvas,
    ColorAlphaType,
    ColorInfo,
    ColorSpace,
    ColorType,
    Data,
    FilterMode,
    ClipMode,
    FilterTileMode,
    HostInterface,
    Image,
    ImageGenerator,
    ImageInfo,
    Matrix33,
    Paint,
    Shader,
    PictureRecorder,
    Rect,
    Rectangle,
    SamplingMode,
    samplingModeDefault,
    SVGDOM,
    SVGLength,
    SVGLengthUnit,
    SVGPreserveAspectRatio,
    Align,
    Scale,
    makeConcat,
    makeTranslate,
    makeScale,
    wrapCanvasBase,
} from "arktsx.graphics"
import { MutableState, rememberDisposable, rememberMutableState, RunEffect } from "arkui.incremental.runtime"

/** @internal */
export enum ImagePainterType {
    Vector,
    Raster,
    SVG,
    Custom
}
/**
 * A painter of the rectangular area within expected bounds.
 */
export interface ImagePainter {
    // @SuppressWarnings("optional-interface-property")
    readonly type?: ImagePainterType
    readonly width: number
    readonly height: number
    paint(canvas: Canvas, rect: Rect, paint: Paint, sampling?: SamplingMode, fill?: boolean): void
    paintTiled(canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void
    close(): void
}

class EmptyPainter implements ImagePainter {
    width: number = 0
    height: number = 0
    type?: ImagePainterType
    constructor() {}
    paintTiled(canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void {}
    paint(canvas: Canvas, rect: Rect, paint: Paint, sampling?: SamplingMode, fill?: boolean): void {}
    close(): void {}
}

/**
 * Holds the loader's cache entry for the url a node is currently showing, for as
 * long as that node is mounted. The loader's byte budget evicts least-recently
 * used images, and an image still on screen must not be evicted-and-closed under
 * the renderer — the lease is what tells the loader an entry is in use.
 *
 * Two rules, each learned the hard way:
 * - **Hold the incoming url before its load starts.** Between "the node asked for
 *   this url" and "the promise resolved" the entry looks unleased, so an
 *   over-budget eviction is free to take it — and the node is about to paint it.
 * - **Release the outgoing url only once the new painter is on screen.** Until
 *   then the node still paints the old painter, and the release that drops the
 *   last lease is what lets the loader close it under the renderer.
 */
class PainterLease {
    /** Loader entry (if any) whose painter is on screen now. */
    private held: string | undefined = undefined
    /** The painter on screen was made here (an inline SVG), not handed out by the loader. */
    private selfOwned: boolean = false
    /** Loader entry held for the load in flight, if any. */
    private inFlight: string | undefined = undefined

    /** Hold `url` for the load that is about to start. */
    begin(url: string): void {
        if (this.held === url) {
            // Back to the url already on screen (A → B → A within B's latency):
            // there is nothing to load, and a load still in flight for some other
            // url is no longer wanted — leaving it retained would let it commit.
            this.dropInFlight()
            return
        }
        if (this.inFlight === url) return
        this.dropInFlight()
        this.inFlight = url
        ImagePainterLoader.retainPainter(url)
    }

    /** Whether the painter on screen was made here and so is ours to close. */
    holdsSelfOwnedPainter(): boolean {
        return this.selfOwned
    }

    /** True while `url` is the load this lease is waiting for. */
    awaiting(url: string): boolean {
        return this.inFlight === url
    }

    /**
     * `url`'s painter is on screen now, and the painter it replaced is not.
     * Returns true when that replaced painter was made here (an inline SVG) and
     * is therefore the caller's to close — the loader closes only what it handed
     * out.
     */
    commitLoader(url: string): boolean {
        if (this.inFlight === url) this.inFlight = undefined
        const replacedSelfOwned = this.selfOwned
        const previous = this.held
        this.held = url
        this.selfOwned = false
        if (previous !== undefined && previous !== url) {
            ImagePainterLoader.releasePainter(previous)
        }
        return replacedSelfOwned
    }

    /**
     * An inline painter is on screen now. Returns true when the replaced painter
     * came from the loader (the loader closes that one; the caller must not).
     */
    commitSelfOwned(): boolean {
        this.dropInFlight()
        const replacedFromLoader = this.held !== undefined
        const previous = this.held
        this.held = undefined
        this.selfOwned = true
        if (previous !== undefined) ImagePainterLoader.releasePainter(previous)
        return replacedFromLoader
    }

    /** Nothing from the loader is on screen any more (a failed load). */
    releaseHeld(): void {
        this.dropInFlight()
        const url = this.held
        this.held = undefined
        this.selfOwned = false
        if (url !== undefined) ImagePainterLoader.releasePainter(url)
    }

    dispose(): void {
        this.releaseHeld()
    }

    private dropInFlight(): void {
        const url = this.inFlight
        if (url === undefined) return
        this.inFlight = undefined
        ImagePainterLoader.releasePainter(url)
    }
}

/**
 * The list form of {@link PainterLease}: every url of a list stays leased while
 * the list is on screen, and the list it replaces is released only once the new
 * one has arrived (until then the node still paints the old images).
 */
class PainterListLease {
    /** Loader entries whose painters are on screen now. */
    private held: string[] = []
    /** The list being loaded, for the supersede check. */
    private pending: string[] = []
    /** Entries held for the load in flight. */
    private inFlight: string[] = []

    /** Hold every url of the list that is about to be loaded. */
    begin(urls: ReadonlyArray<string>): void {
        this.dropInFlight()
        const expected: string[] = []
        const retained: string[] = []
        for (let i = 0; i < urls.length; i++) {
            expected.push(urls[i])
            // A url the list already shows keeps the hold it has. Retaining it
            // again would add a reference nothing ever releases — the entry stays
            // pinned after the list moves on, shrinking the byte budget for the
            // rest of the process's life.
            if (!PainterListLease.contains(this.held, urls[i])) {
                ImagePainterLoader.retainPainter(urls[i])
                retained.push(urls[i])
            }
        }
        this.pending = expected
        this.inFlight = retained
    }

    /** True while `urls` is the list this lease is waiting for. */
    awaiting(urls: ReadonlyArray<string>): boolean {
        if (this.pending.length !== urls.length) return false
        for (let i = 0; i < urls.length; i++) {
            if (this.pending[i] !== urls[i]) return false
        }
        return true
    }

    /** The list passed to `begin` is on screen now; the list it replaced may go. */
    commit(urls: ReadonlyArray<string>): void {
        const previous = this.held
        this.held = []
        for (let i = 0; i < urls.length; i++) {
            this.held.push(urls[i])
        }
        // The list is on screen: the retains taken for it are held now, not in
        // flight, so nothing is released for them here.
        this.inFlight = []
        this.pending = []
        for (let i = 0; i < previous.length; i++) {
            if (!PainterListLease.contains(this.held, previous[i])) {
                ImagePainterLoader.releasePainter(previous[i])
            }
        }
    }

    /** Nothing from the loader is on screen any more (a failed load). */
    releaseHeld(): void {
        this.dropInFlight()
        const held = this.held
        this.held = []
        for (let i = 0; i < held.length; i++) {
            ImagePainterLoader.releasePainter(held[i])
        }
    }

    dispose(): void {
        this.releaseHeld()
    }

    private static contains(urls: string[], url: string): boolean {
        for (let i = 0; i < urls.length; i++) {
            if (urls[i] === url) return true
        }
        return false
    }

    private dropInFlight(): void {
        this.pending = []
        const urls = this.inFlight
        if (urls.length === 0) return
        this.inFlight = []
        for (let i = 0; i < urls.length; i++) {
            ImagePainterLoader.releasePainter(urls[i])
        }
    }
}

/**
 * @param url - an image location
 * @param onError - an ability to handle possible error during loading
 * @returns a state that tracks the `url` parameter and loads an image on change
 */
@memo
export function imagePainterState(
    url: string,
    @memo_skip()
    onError?: (error: Error) => ImagePainter | undefined
): MutableState<ImagePainter | undefined> {
    const state = rememberMutableState<ImagePainter | undefined>(undefined)
    const lease = rememberDisposable<PainterLease>(() => new PainterLease(), (value: PainterLease | undefined) => {
        if (value === undefined) return
        // An inline SVG has no cache entry: nothing else will ever close it, so
        // the node leaving the tree has to.
        const wasSelfOwned = value.holdsSelfOwnedPainter()
        value.dispose()
        if (wasSelfOwned) state.value?.close()
    })
    RunEffect(url, (value: string) => {
        if (url.startsWith('<svg')) {
            // Inline SVG is decoded from the url itself, not from the cache, so
            // there is no entry to lease — and the painter it replaces is closed
            // here if that one was also made here (the loader closes its own).
            const next = makeSVGDataPainter(Data.makeFromString(url))
            const previous = state.value
            state.value = next
            const replacedFromLoader = lease.commitSelfOwned()
            if (!replacedFromLoader && previous !== undefined && previous !== next) {
                previous.close()
            }
        } else {
            // Hold the incoming entry across the load (it must be un-evictable
            // from the moment the node asks for it), release the outgoing one only
            // after the swap: until then this node is still painting it.
            lease.begin(value)
            loadPainter(value)
                .then(painter => {
                    // A load that the url change superseded: the node is waiting
                    // for a different image now, and painting this one would show
                    // the wrong picture until that one arrives. The painter stays
                    // in the cache, unleased.
                    if (!lease.awaiting(value)) return
                    const previous = state.value
                    state.value = painter
                    const replacedSelfOwned = lease.commitLoader(value)
                    if (replacedSelfOwned && previous !== undefined && previous !== painter) {
                        previous.close()
                    }
                })
                .catch((error: Error) => {
                    // A failure that the url change superseded says nothing about
                    // the url the node is waiting for — and releasing here would
                    // drop that load's lease while it is still in flight.
                    if (!lease.awaiting(value)) return
                    if (!onError) console.log(error)
                    state.value = onError?.(error)
                    // Nothing from the loader is shown any more.
                    lease.releaseHeld()
                })
        }
    })
    return state
}

/**
 * @param urls - a list of image locations
 * @param onError - an ability to handle possible error during loading
 * @returns a state that tracks the `urls` parameter and loads images on change
 */
@memo
export function imagePainterArrayState(
    urls: ReadonlyArray<string>,
    @memo_skip()
    onError?: (error: Error) => Array<ImagePainter> | undefined
): MutableState<Array<ImagePainter>> {
    const state = rememberMutableState<Array<ImagePainter>>([])
    const lease = rememberDisposable<PainterListLease>(() => new PainterListLease(), (value: PainterListLease | undefined) => value?.dispose())
    RunEffect(urls, (value: ReadonlyArray<string>) => {
        // Same two rules as the single-url lease: hold the incoming list across
        // the load, release the outgoing one only after the swap.
        lease.begin(value)
        loadPainters(value)
            .then(painters => {
                // Superseded by a newer list: showing this one would paint images
                // the node is not waiting for, whose leases `begin` already
                // released (see the single-url path).
                if (!lease.awaiting(value)) return
                // @SuppressWarnings("unchecked-cast")
                state.value = painters as Array<ImagePainter>
                lease.commit(value)
            })
            .catch((error: Error) => {
                if (!onError) console.log(error)
                state.value = onError?.(error) ?? []
                lease.releaseHeld()
            })
    })
    return state
}

/**
 * @param url - an image location
 * @returns promise to load the specified image
 */
export function loadPainter(url: string): Promise<ImagePainter> {
    return ImagePainterLoader.load(url)
}

/**
 * @param urls - a list of image locations
 * @returns promise to load all specified images
 */
export function loadPainters(urls: ReadonlyArray<string>): Promise<ReadonlyArray<ImagePainter>> {
    return Promise.all(urls.map(loadPainter))
}

/**
 * @param variants image location variants
 * @returns promise to load the specified image
 */
export function loadPainterVariants(
    variants: string[],
    onCompleteCallback?: (painter: ImagePainter) => void,
    onErrorCallback?: (message?: string) => void
): Promise<ImagePainter | undefined> {
    return new Promise<ImagePainter | undefined>((resolve, reject) => {
        let resolved = false
        let running: Array<Promise<void>> = []
        for (let candidate of variants) {
            running.push(loadPainter(candidate)
                .then(result => {
                    if (!resolved) {
                        resolved = true
                        // @SuppressWarnings("implicit-truthiness")
                        if (result) onCompleteCallback?.(result)
                        resolve(result)
                    }
                })
                .catch(error => {
                    onErrorCallback?.(error.message)
                })
            )
            if (resolved) break
        }
        Promise.all(running)
            .then(() => {
                if (!resolved) reject(new Error("Cannot load painter of " + variants))
            })
    })
}

/**
 * @param width - width of image to create
 * @param height - height of image to create
 * @param supplier - color supplier for every point of resulting image
 * @returns painter of the raster image within expected bounds
 */
export function makeRasterPainter(width: number, height: number, supplier?: (x: number, y: number, width: number, height: number) => Color): ImagePainter {
    if (!Number.isInteger(width) || width < 1) throw new Error("invalid width:" + width)
    if (!Number.isInteger(height) || height < 1) throw new Error("invalid height:" + height)
    const row = 4 * width
    const array = new Uint8Array(row * height)
    if (supplier) {
        let i = 0
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                const color = supplier(x, y, width, height)
                array[i++] = color.red
                array[i++] = color.green
                array[i++] = color.blue
                array[i++] = color.alpha
            }
        }
    }
    return new RasterPainter(Image.makeRaster(
        ImageInfo.create(
            ColorInfo.create(
                ColorType.RGBA_8888, ColorAlphaType.UNPREMUL, ColorSpace.makeSRGB()
            ),
            width.toInt(), height.toInt()
        ),
        array.buffer,
        row.toInt()
    ))
}

/**
 * Creates an image painter with the custom generator.
 * @param generator - an image generator
 * @returns painter of the generated raster image
 */
export function makeGeneratorPainter(generator: ImageGenerator): ImagePainter {
    return new RasterPainter(Image.makeFromGenerator(generator))
}

class RasterPainter implements ImagePainter {
    type?: ImagePainterType
    private readonly image: Image

    constructor(image: Image) {
        this.image = image
        this.type = ImagePainterType.Raster
    }
    paintTiled(canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void {
        let scaleX = ((tileRect.right - tileRect.left) / this.width).toFloat()
        let scaleY = ((tileRect.bottom - tileRect.top) / this.height).toFloat()
        let mat = makeConcat(makeTranslate(tileRect.left, tileRect.top), makeScale(scaleX, scaleY))
        let shader: Shader | undefined
        try {
            shader = this.image.makeShader(mat, FilterTileMode.REPEAT, FilterTileMode.REPEAT, sampling ?? samplingModeDefault)
            paint.shader = shader
            canvas.drawRect(dstRect.left, dstRect.top, dstRect.right, dstRect.bottom, paint)
        } catch (e) {
            console.error(`RasterPainter.paintTiled: shader/draw failed — ${e}`)
        } finally {
            paint.shader = undefined
            shader?.close()
        }

    }

    get width(): number {
        return this.image.imageInfo.width.toFloat()
    }

    get height(): number {
        return this.image.imageInfo.height.toFloat()
    }

    paint(canvas: Canvas, rect: Rect, paint: Paint, sampling?: SamplingMode, fill?: boolean): void {
        canvas.drawImageRect(
            this.image,
            Rectangle.makeWH(this.width.toFloat(), this.height.toFloat()),
            rect,
            sampling ?? samplingModeDefault,
            undefined, //paint, for now
            true
        )
    }

    close(): void {
        this.image.close()
    }
}

/**
 * Creates an image painter with given Skoala Image.
 * @param image - an image to draw
 * @returns painter of the image
 */
export function makeSkoalaImagePainter(image: Image): ImagePainter {
    return new RasterPainter(image)
}

/**
 * Creates an image painter with given SVG binary data.
 * @param svg SVG binary data
 * @throws Error if binary data cannot be decoded
 */
export function makeSVGDataPainter(svg?: Data): ImagePainter {
    return svg
        // @SuppressWarnings("redundant-non-null-assertion")
        ? new VectorPainter(SVGDOM.makeFromData(svg!))
        : new EmptyPainter()
}

class VectorPainter implements ImagePainter {
    width: number
    height: number
    type?: ImagePainterType
    private dom: SVGDOM

    constructor(dom: SVGDOM) {
        this.dom = dom
        this.type = ImagePainterType.SVG
        let root = dom.root
        // TODO handle different size units
        this.width = root.width.value
        this.height = root.height.value
    }
    paintTiled(canvas: Canvas, tileRect: Rect, dstRect: Rect, paint: Paint, sampling?: SamplingMode): void {
        let recorder = PictureRecorder.make()
        let canvasRect = Rectangle.makeWH(tileRect.right - tileRect.left, tileRect.bottom - tileRect.top)
        this.paint(wrapCanvasBase(recorder.beginRecording(canvasRect.left, canvasRect.top, canvasRect.right, canvasRect.bottom)), canvasRect, paint, sampling);
        let picture = recorder.finishRecordingAsPicture()
        let mat = makeTranslate(tileRect.left, tileRect.top)
        let shader: Shader | undefined
        try {
            shader = picture.makeShader(FilterTileMode.REPEAT, FilterTileMode.REPEAT, FilterMode.LINEAR, mat, undefined);
            paint.shader = shader
            canvas.drawRect(dstRect.left, dstRect.top, dstRect.right, dstRect.bottom, paint)
        } catch (e) {
            console.error(`VectorPainter.paintTiled: shader/draw failed — ${e}`)
        } finally {
            paint.shader = undefined
            shader?.close()
        }
        picture.close()
        recorder.close()
    }

    paint(canvas: Canvas, rect: Rect, paint: Paint, sampling?: SamplingMode, fill?: boolean): void {
        const root = this.dom.root
        if (fill === true) {
            root.setPreserveAspectRatio(
                SVGPreserveAspectRatio.create(Align.NONE, Scale.SLICE)
            )
        }
        root.setWidth(SVGLength.create(rect.right - rect.left, SVGLengthUnit.NUMBER))
        root.setHeight(SVGLength.create(rect.bottom - rect.top, SVGLengthUnit.NUMBER))
        canvas.save()
        canvas.clipRect(rect.left, rect.top, rect.right, rect.bottom, ClipMode.INTERSECT, true) // clip SVG by its ViewBox
        canvas.translate(rect.left, rect.top)
        this.dom.render(canvas)
        canvas.restore()
    }

    close(): void {
        this.dom.close()
    }
}

export class ImagePainterLoader {
    private static loader?: Loader<ImagePainter>
    private static maxCacheSize: int = 1000
    /**
     * Decoded-pixel budget for the cache. The entry count alone is a poor bound:
     * a thousand full-screen photographs is tens of gigabytes, which on a client
     * that keeps showing new imagery (signage, a browsing session) is a leak in
     * all but name. ~128 MB keeps a screen's worth of current images plus the
     * neighbours it is about to show, and evicts the rest.
     */
    private static byteBudget: int = 128 * 1024 * 1024

    /**
     * Retune the cache (a host or test setting sizes before the first image).
     *
     * The live instance is retuned in place, never replaced: a mounted node's
     * lease is owned by the *node* and holds only url strings, so it outlives any
     * loader — a fresh instance would leave the node's image unprotected, and
     * closing the old one's entries would close painters that are on screen.
     */
    static configure(maxCacheSize: int, byteBudget: int = ImagePainterLoader.byteBudget): void {
        ImagePainterLoader.maxCacheSize = maxCacheSize
        ImagePainterLoader.byteBudget = byteBudget
        ImagePainterLoader.loader?.reconfigure(maxCacheSize, byteBudget)
    }

    /**
     * The one cache instance, created on first use. Every entry point goes
     * through here so a lease taken before the first load (or after a
     * reconfiguration) is recorded on the instance that will hold the value —
     * a retain the loader never saw is a retain that cannot protect anything.
     */
    private static ensureLoader(): Loader<ImagePainter> {
        let loader = ImagePainterLoader.loader
        if (!loader) {
            ImagePainterLoader.loader = loader = new Loader<ImagePainter>(url =>
                DataLoader.load(url).then(data => {
                    try {
                        return new RasterPainter(Image.makeFromEncodedData(data))
                    } catch (e1) {
                        try {
                            return new VectorPainter(SVGDOM.makeFromData(data))
                        } catch (e2) {
                            throw new Error("Failed to load image: " + url)
                        }
                    }
                }),
                ImagePainterLoader.maxCacheSize,
                (painter: ImagePainter) => painter.close(),
                (painter: ImagePainter) => ImagePainterLoader.sizeOf(painter),
                ImagePainterLoader.byteBudget)
        }
        return loader
    }

    static load(url: string): Promise<ImagePainter> {
        return ImagePainterLoader.ensureLoader().load(url)
    }

    /**
     * Decoded footprint of a painter's pixels (the raster case; SVG renders at
     * this order too). Clamped: an image whose declared size is absurd (an SVG
     * with `width="100000"`) would otherwise overflow the int the loader keeps
     * its byte total in, and a negative total reads as "under budget" — which
     * turns the budget off exactly where it is the only protection.
     */
    private static sizeOf(painter: ImagePainter): int {
        const bytes = painter.width * painter.height * 4.0
        if (!isFinite(bytes) || bytes <= 0) return 0
        const cap: number = ImagePainterLoader.byteBudget > 0 ? ImagePainterLoader.byteBudget : bytes
        return (bytes > cap ? cap : bytes).toInt()
    }

    /**
     * Mark an image as on screen. A retained painter is never evicted out from
     * under the node painting it — eviction waits for `releasePainter`.
     */
    static retainPainter(url: string): void {
        ImagePainterLoader.ensureLoader().retain(url)
    }

    /** Release a `retainPainter`; an over-budget image closes when its last user lets go. */
    static releasePainter(url: string): void {
        ImagePainterLoader.ensureLoader().release(url)
    }

    /**
     * Clear the ImagePainterLoader cache.
     */
    static clearCache(): void {
        ImagePainterLoader.loader?.clearCache()
    }

    /**
     * Get the ImagePainterLoader cache size.
     * @returns Number of cached entries, or 0 if loader not initialized
     */
    static getCacheSize(): int {
        return ImagePainterLoader.loader?.getCacheSize() ?? 0
    }

    /**
     * Shrink the decoded-image cache under system memory pressure: `fraction` of
     * the byte budget is kept (0 = drop everything not on screen). Images a
     * mounted node is showing survive until it releases its lease.
     */
    static onMemoryPressure(fraction: double): void {
        ImagePainterLoader.loader?.trim(fraction)
    }
}

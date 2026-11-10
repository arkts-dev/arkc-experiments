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

import { ComponentNode } from "arktsx.ui"

/**
 * What a slide's video is, and where it sits on the slide — the record the
 * exporters read.
 *
 * `playPath` is the file the deck plays and `exportPath` the file a PPTX should
 * carry; they differ when the deck's decoder and the destination application
 * disagree about codecs (preso decodes AV1, PowerPoint embeds H.264). An empty
 * `exportPath` means one file serves both.
 *
 * `node` is the video's own component node, recorded so an exporter can read
 * the box it was laid out into. A PPTX poster frame is the slide's own raster —
 * the video's first frame is already painted into it — so the embedded media
 * has to land on exactly the rectangle the deck drew it at, which only the
 * laid-out node knows.
 */
export class SlideVideoRecord {
    playPath: string
    exportPath: string
    node: ComponentNode | undefined

    constructor(playPath: string = "", exportPath: string = "", node: ComponentNode | undefined = undefined) {
        this.playPath = playPath
        this.exportPath = exportPath
        this.node = node
    }

    /** The file an exporter should embed — the export override when there is one, the played file otherwise. */
    get exportSource(): string {
        return this.exportPath.length > 0 ? this.exportPath : this.playPath
    }
}

/**
 * Per-slide video registry, filled by the slide's own content as it renders.
 *
 * Slide content must be a named `@memo` function (the player renders a deck by
 * index, not by closure), so a video component cannot be handed down from the
 * deck author — it has to park what it knows somewhere a later reader can find
 * it. Same shape and same reason as [DataDeck] in `data.ets`: a class-level
 * static rather than a module-level `let`, because the player renders one deck
 * at a time and a single slot suffices.
 *
 * A slide may declare its video and its export override in either order, and a
 * slide may be re-rendered (the player keeps neighbours mounted through a
 * transition), so recording **merges** into the slide's record rather than
 * replacing it — a second render of the same slide never clears the export
 * override the first one set.
 */
export class SlideMediaDeck {
    private static videos: Array<Array<SlideVideoRecord>> = []

    /** Drops every record — a capture run starts from a clean registry. */
    static reset(): void {
        SlideMediaDeck.videos = []
    }

    /**
     * Records one video of one slide.
     *
     * A slide may carry several (a demo slide showing two recorded sessions
     * side by side), so records accumulate per slide in the order the slide
     * declares them — and that order is what an exporter numbers the media
     * parts in. Recording the same `playPath` twice updates the existing record
     * rather than adding a second copy, because a slide re-composes.
     */
    static record(slideIndex: int, playPath: string, exportPath: string, node: ComponentNode | undefined): void {
        if (slideIndex < 0) return
        const records = SlideMediaDeck.ensure(slideIndex)
        for (let i: int = 0; i < records.length; i++) {
            if (records[i].playPath == playPath) {
                if (node !== undefined) records[i].node = node
                if (exportPath.length > 0) records[i].exportPath = exportPath
                return
            }
        }
        records.push(new SlideVideoRecord(playPath, exportPath, node))
    }

    /**
     * Drops one slide's records.
     *
     * A slide can compose a video panel in a state it does not stay in — a
     * deck-side demo that flips to a fullscreen clip and back, say. The record
     * written during that state outlives it, and an exporter reading it later
     * places media on a slide that is no longer showing any. Clearing a slide's
     * records before it is captured makes the record describe the state that
     * was actually photographed.
     */
    static forget(slideIndex: int): void {
        if (slideIndex < 0 || slideIndex >= SlideMediaDeck.videos.length) return
        SlideMediaDeck.videos[slideIndex] = []
    }

    /** The slide's videos, in declaration order; empty when it has none (or has none yet). */
    static videosAt(slideIndex: int): Array<SlideVideoRecord> {
        const empty: Array<SlideVideoRecord> = []
        if (slideIndex < 0 || slideIndex >= SlideMediaDeck.videos.length) return empty
        const all = SlideMediaDeck.videos[slideIndex]
        const found: Array<SlideVideoRecord> = []
        for (let i: int = 0; i < all.length; i++) {
            if (all[i].playPath.length > 0 || all[i].exportPath.length > 0) {
                found.push(all[i])
            }
        }
        return found
    }

    private static ensure(slideIndex: int): Array<SlideVideoRecord> {
        while (SlideMediaDeck.videos.length <= slideIndex) {
            SlideMediaDeck.videos.push([])
        }
        return SlideMediaDeck.videos[slideIndex]
    }
}

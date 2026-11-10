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

import { Assert, Async } from "@koalaui/harness"
import { DirectBuffer, FileStream, readFileBinarySync } from "arktsx.io"
import { FileMode, OpenFlags } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"
import { ZipReader } from "arktsx.compress"
import { PptxWriter, SlideMedia } from "../lib/pptx"
import { SlideTransitionKind } from "../lib/transition"

const ARCHIVE_PATH: string = "/tmp/arktsx-preso-pptx.pptx"

function fakePng(seed: int): DirectBuffer {
    const buf = new DirectBuffer(4)
    buf.writeInt8(0, seed)
    buf.writeInt8(1, seed + 1)
    buf.writeInt8(2, seed + 2)
    buf.writeInt8(3, seed + 3)
    return buf
}

function decode(buf: DirectBuffer): string {
    return buf.decodeToString(0, buf.length(), new OutI32())
}

function hasEntry(reader: ZipReader, name: string): boolean {
    const entries = reader.entries()
    for (let i = 0; i < entries.length; i++) {
        if (entries[i].name === name) {
            return true
        }
    }
    return false
}

function extractText(reader: ZipReader, name: string): string {
    const buf = reader.extractByName(name)
    if (buf === undefined) {
        Assert.fail(`missing pptx entry: ${name}`)
        return ""
    }
    const text = decode(buf)
    buf.close()
    return text
}

/** Streams one archive through the real file path, one fake PNG per title. */
async function writeArchive(title: string, titles: string[], transition: SlideTransitionKind = SlideTransitionKind.None): Promise<void> {
    const stream = FileStream.open(ARCHIVE_PATH, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    const writer = new PptxWriter(stream, title, 1280, 720, transition)
    for (let i = 0; i < titles.length; i++) {
        const png = fakePng(i + 1)
        await writer.addSlide(titles[i], png)
        png.close()
    }
    await writer.finish()
    await stream.close()
}

/** Big-endian 32-bit write, for the synthetic ISO base media boxes below. */
function putBe32(buf: DirectBuffer, offset: int, value: int): void {
    buf.writeInt8(offset, (value >>> 24) & 0xFF)
    buf.writeInt8(offset + 1, (value >>> 16) & 0xFF)
    buf.writeInt8(offset + 2, (value >>> 8) & 0xFF)
    buf.writeInt8(offset + 3, value & 0xFF)
}

/** Four-character box tag, as raw ASCII bytes. */
function putTag(buf: DirectBuffer, offset: int, a: int, b: int, c: int, d: int): void {
    buf.writeInt8(offset, a)
    buf.writeInt8(offset + 1, b)
    buf.writeInt8(offset + 2, c)
    buf.writeInt8(offset + 3, d)
}

/**
 * A minimal but well-formed mp4: `ftyp`, then a `moov` holding one `mvhd` whose
 * timescale and duration are the caller's. The writer reads a media call's
 * running time out of exactly this box, so the fixture is what proves it does.
 */
function syntheticMp4(timescale: int, duration: int): DirectBuffer {
    const buf = new DirectBuffer(132)
    // ftyp: size, 'ftyp', 'isom', 4 bytes of version/flags.
    putBe32(buf, 0, 16)
    putTag(buf, 4, 0x66, 0x74, 0x79, 0x70)
    putTag(buf, 8, 0x69, 0x73, 0x6F, 0x6D)
    putBe32(buf, 12, 0)
    // moov: header then the 108-byte mvhd.
    putBe32(buf, 16, 116)
    putTag(buf, 20, 0x6D, 0x6F, 0x6F, 0x76)
    putBe32(buf, 24, 108)
    putTag(buf, 28, 0x6D, 0x76, 0x68, 0x64)
    for (let i: int = 32; i < 132; i++) {
        buf.writeInt8(i, 0)
    }
    // mvhd's body starts at 32: version+flags, creation, modification, then the
    // timescale at body+12 and the duration at body+16.
    putBe32(buf, 44, timescale)
    putBe32(buf, 48, duration)
    return buf
}

/** Streams an archive whose first slide carries a decodable-length video. */
async function writeArchiveWithMeasuredVideo(timescale: int, duration: int): Promise<void> {
    const stream = FileStream.open(ARCHIVE_PATH, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    const writer = new PptxWriter(stream, "Measured", 1280, 720)
    const png = fakePng(1)
    const clip = syntheticMp4(timescale, duration)
    await writer.addSlide("With video", png,
        [new SlideMedia("media1.mp4", 100, 200, 640, 360)], [clip])
    png.close()
    clip.close()
    await writer.finish()
    await stream.close()
}

/** Streams an archive whose first slide carries an embedded video part. */
async function writeArchiveWithVideo(title: string, fileName: string, bytes: string, media: SlideMedia): Promise<void> {
    const stream = FileStream.open(ARCHIVE_PATH, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    const writer = new PptxWriter(stream, title, 1280, 720)
    const png = fakePng(1)
    // A stand-in for the mp4: the writer stores media bytes verbatim, so the
    // test asserts the part and its type, not a decodable stream.
    const payload = new DirectBuffer(bytes.length)
    for (let i: int = 0; i < bytes.length; i++) {
        payload.writeInt8(i, bytes.charCodeAt(i).toInt())
    }
    await writer.addSlide("With video", png, [media], [payload])
    png.close()
    payload.close()
    const second = fakePng(2)
    await writer.addSlide("Without video", second)
    second.close()
    await writer.finish()
    await stream.close()
}

/** Streams an archive whose first slide carries two videos — one panel per clip. */
async function writeArchiveWithVideos(title: string): Promise<void> {
    const stream = FileStream.open(ARCHIVE_PATH, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)
    const writer = new PptxWriter(stream, title, 1280, 720)
    const png = fakePng(1)
    const first = new DirectBuffer(4)
    const second = new DirectBuffer(4)
    await writer.addSlide("Two clips", png,
        [new SlideMedia("media1-1.mp4", 10, 20, 100, 200), new SlideMedia("media1-2.mp4", 150, 20, 100, 200)],
        [first, second])
    png.close()
    first.close()
    second.close()
    await writer.finish()
    await stream.close()
}

export async function main(): Promise<void> {
    await Async.suite("preso pptx writer", async () => {
        await Async.test("streams the minimal OOXML parts, escapes titles, and sizes the slide", async () => {
            await writeArchive("My Deck", ['Intro & <Agenda> "quoted"', "Second"])
            const archive = readFileBinarySync(ARCHIVE_PATH)
            const reader = new ZipReader(archive)

            Assert.isTrue(hasEntry(reader, "[Content_Types].xml"))
            Assert.isTrue(hasEntry(reader, "_rels/.rels"))
            Assert.isTrue(hasEntry(reader, "docProps/core.xml"))
            Assert.isTrue(hasEntry(reader, "docProps/app.xml"))
            Assert.isTrue(hasEntry(reader, "ppt/presentation.xml"))
            Assert.isTrue(hasEntry(reader, "ppt/_rels/presentation.xml.rels"))
            Assert.isTrue(hasEntry(reader, "ppt/theme/theme1.xml"))
            Assert.isTrue(hasEntry(reader, "ppt/slideMasters/slideMaster1.xml"))
            Assert.isTrue(hasEntry(reader, "ppt/slideLayouts/slideLayout1.xml"))
            Assert.isTrue(hasEntry(reader, "ppt/slides/slide1.xml"))
            Assert.isTrue(hasEntry(reader, "ppt/slides/slide2.xml"))
            Assert.isTrue(hasEntry(reader, "ppt/media/image1.png"))
            Assert.isTrue(hasEntry(reader, "ppt/media/image2.png"))

            const slide1 = extractText(reader, "ppt/slides/slide1.xml")
            Assert.isTrue(slide1.indexOf("Intro &amp; &lt;Agenda&gt; &quot;quoted&quot;") >= 0)
            Assert.isTrue(slide1.indexOf('r:embed="rId2"') >= 0)

            const presentation = extractText(reader, "ppt/presentation.xml")
            Assert.isTrue(presentation.indexOf('cx="12192000" cy="6858000"') >= 0)
            Assert.isTrue(presentation.indexOf('<p:sldId id="256"') >= 0)
            Assert.isTrue(presentation.indexOf('<p:sldId id="257"') >= 0)
            // PowerPoint repairs a deck that does not declare its text styles,
            // even though both elements are optional in the schema.
            Assert.isTrue(presentation.indexOf("<p:defaultTextStyle>") >= 0,
                "the presentation carries a default text style")

            const master = extractText(reader, "ppt/slideMasters/slideMaster1.xml")
            Assert.isTrue(master.indexOf("<p:txStyles>") >= 0, "the master declares its text styles")
            Assert.isTrue(master.indexOf("<p:titleStyle>") >= 0)
            Assert.isTrue(master.indexOf("<p:bodyStyle>") >= 0)
            Assert.isTrue(master.indexOf("<p:otherStyle>") >= 0)

            // The directory leads with the parts a reader needs first, even
            // though the content types stream is written last.
            const directory = reader.entries()
            Assert.isTrue(directory[0].name == "[Content_Types].xml",
                "the content types stream leads the central directory")
            Assert.isTrue(directory[1].name == "_rels/.rels",
                "the package root relationships come second")

            const contentTypes = extractText(reader, "[Content_Types].xml")
            Assert.isTrue(contentTypes.indexOf('/ppt/slides/slide2.xml"') >= 0)

            const core = extractText(reader, "docProps/core.xml")
            Assert.isTrue(core.indexOf("My Deck") >= 0)

            archive.close()
        })

        await Async.test("embeds several slide videos, each with its own shape, relationships and click target", async () => {
            await writeArchiveWithVideos("V2")
            const archive = readFileBinarySync(ARCHIVE_PATH)
            const reader = new ZipReader(archive)

            Assert.isTrue(hasEntry(reader, "ppt/media/media1-1.mp4"))
            Assert.isTrue(hasEntry(reader, "ppt/media/media1-2.mp4"))

            const slide = extractText(reader, "ppt/slides/slide1.xml")
            // Second video takes the next shape id and the next rel pair.
            Assert.isTrue(slide.indexOf('id="4"') >= 0, "the second video has its own shape id")
            Assert.isTrue(slide.indexOf("<a:videoFile r:link=\"rId5\"/>") >= 0)
            Assert.isTrue(slide.indexOf('r:embed="rId6"') >= 0)
            Assert.isTrue(slide.indexOf('<p:spTgt spid="3"/>') >= 0)
            Assert.isTrue(slide.indexOf('<p:spTgt spid="4"/>') >= 0, "both videos are click targets")

            const rels = extractText(reader, "ppt/slides/_rels/slide1.xml.rels")
            Assert.isTrue(rels.indexOf("../media/media1-1.mp4") >= 0)
            Assert.isTrue(rels.indexOf("../media/media1-2.mp4") >= 0)

            archive.close()
        })

        await Async.test("embeds a slide video as an OOXML media part with a click-to-play picture", async () => {
            await writeArchiveWithVideo("V", "media1.mp4", "fake-mp4-bytes",
                new SlideMedia("media1.mp4", 100, 200, 640, 360))
            const archive = readFileBinarySync(ARCHIVE_PATH)
            const reader = new ZipReader(archive)

            Assert.isTrue(hasEntry(reader, "ppt/media/media1.mp4"))

            const slide = extractText(reader, "ppt/slides/slide1.xml")
            // The file is both linked (legacy) and embedded (the 2010 ext), and
            // the picture addresses it while showing the baked slide as poster.
            Assert.isTrue(slide.indexOf("<a:videoFile r:link=\"rId3\"/>") >= 0)
            Assert.isTrue(slide.indexOf("p14:media") >= 0)
            Assert.isTrue(slide.indexOf("ppaction://media") >= 0)
            Assert.isTrue(slide.indexOf('r:embed="rId4"') >= 0, "the p14:media embed points at the media relationship")
            Assert.isTrue(slide.indexOf('r:embed="rId2"') >= 0, "the poster frame is the slide's own raster")
            Assert.isTrue(slide.indexOf('id="3"') >= 0, "the video shape carries its own id")
            // The rect is the slide's own pixel space times EMU_PER_PX: 100px -> 952500 EMU.
            Assert.isTrue(slide.indexOf('x="952500" y="1905000"') >= 0)
            Assert.isTrue(slide.indexOf('cx="6096000" cy="3429000"') >= 0)
            // The poster blip is cropped to the video's own region of the slide
            // image: 100/1280 from the left, 200/720 from the top, and the rest
            // from the right and bottom.
            // In thousandths of a percent of the 1280x720 slide: 100/1280 from
            // the left, 200/720 from the top, and the remainders from the right
            // and bottom. Asserted on prefixes so the rounding rule is not
            // pinned to a particular half-up/half-even choice.
            const crop = slide.substring(slide.indexOf("<a:srcRect"))
            Assert.isTrue(crop.startsWith('<a:srcRect l="781'), "left inset is 100/1280 of the slide")
            Assert.isTrue(crop.indexOf('t="2777') >= 0, "top inset is 200/720 of the slide")
            Assert.isTrue(crop.indexOf('r="4218') >= 0, "right inset is the remaining 540/1280")
            Assert.isTrue(crop.indexOf('b="2222') >= 0, "bottom inset is the remaining 160/720")
            // Click-to-play: the video's start condition waits rather than firing
            // on entry, and the media node is the `mediacall` command PowerPoint
            // writes — the legacy `p:video` form makes it repair the file.
            Assert.isTrue(slide.indexOf("<p:timing>") >= 0)
            Assert.isTrue(slide.indexOf('delay="indefinite"') >= 0)
            Assert.isTrue(slide.indexOf('presetClass="mediacall"') >= 0)
            Assert.isTrue(slide.indexOf('cmd="playFrom(0.0)"') >= 0)
            Assert.isTrue(slide.indexOf("<p:video>") < 0)
            Assert.isTrue(slide.indexOf('<p:spTgt spid="3"/>') >= 0)

            const rels = extractText(reader, "ppt/slides/_rels/slide1.xml.rels")
            Assert.isTrue(rels.indexOf("relationships/video") >= 0)
            // The media embed's type is Microsoft's 2007 one: the
            // `officeDocument/2006/relationships/media` this used to emit is
            // not an ECMA-376 relationship type, and PowerPoint repairs the
            // file rather than resolve it.
            Assert.isTrue(rels.indexOf("http://schemas.microsoft.com/office/2007/relationships/media") >= 0)
            Assert.isTrue(rels.indexOf("officeDocument/2006/relationships/media") < 0)
            Assert.isTrue(rels.indexOf("../media/media1.mp4") >= 0)

            const contentTypes = extractText(reader, "[Content_Types].xml")
            Assert.isTrue(contentTypes.indexOf('Extension="mp4"') >= 0)
            Assert.isTrue(contentTypes.indexOf('ContentType="video/mp4"') >= 0)

            // A slide without media is untouched: no media rels, no timing, no
            // p14 namespace — the part a plain deck produced is byte-stable.
            const plain = extractText(reader, "ppt/slides/slide2.xml")
            Assert.isTrue(plain.indexOf("<p:timing>") < 0)
            Assert.isTrue(plain.indexOf("p14") < 0)
            const plainRels = extractText(reader, "ppt/slides/_rels/slide2.xml.rels")
            Assert.isTrue(plainRels.indexOf("relationships/video") < 0)

            archive.close()
        })

        await Async.test("types an .avi media part as video, not an untyped blob", async () => {
            // PowerPoint keys an embedded media part off the package `Default`
            // for its extension. A part referenced as a `video` relationship but
            // declared `application/octet-stream` is what made it offer to
            // repair a deck whose clip resolved to an `.avi`.
            await writeArchiveWithVideo("AVI", "media9-1.avi", "fake-avi-bytes",
                new SlideMedia("media9-1.avi", 10, 20, 100, 200))
            const aviBytes = readFileBinarySync(ARCHIVE_PATH)
            const aviReader = new ZipReader(aviBytes)

            const aviTypes = extractText(aviReader, "[Content_Types].xml")
            Assert.isTrue(aviTypes.indexOf('Extension="avi"') >= 0, "the avi part has a Default")
            Assert.isTrue(aviTypes.indexOf('ContentType="video/avi"') >= 0, "and it is a video type")
            Assert.isTrue(aviTypes.indexOf('Extension="avi" ContentType="application/octet-stream"') < 0,
                "never an untyped blob")

            // The slide still cites it as video, which is the contradiction the
            // content type above has to resolve.
            const aviRels = extractText(aviReader, "ppt/slides/_rels/slide1.xml.rels")
            Assert.isTrue(aviRels.indexOf("relationships/video") >= 0)

            aviBytes.close()
        })

        await Async.test("gives a media call the clip's own running time", async () => {
            await writeArchiveWithMeasuredVideo(1000, 28000)
            const archive = readFileBinarySync(ARCHIVE_PATH)
            const reader = new ZipReader(archive)
            const slide = extractText(reader, "ppt/slides/slide1.xml")
            Assert.isTrue(slide.indexOf('dur="28000"') >= 0,
                "the media call's behaviour carries the clip length")
            archive.close()
        })

        await Async.test("maps transition kinds onto <p:transition> and omits it for None", async () => {
            await writeArchive("T", ["One"], SlideTransitionKind.Slide)
            const slideArchive = readFileBinarySync(ARCHIVE_PATH)
            const slideReader = new ZipReader(slideArchive)
            const slide = extractText(slideReader, "ppt/slides/slide1.xml")
            Assert.isTrue(slide.indexOf('<p:push dir="r"/>') >= 0)
            slideArchive.close()

            await writeArchive("T", ["Two"], SlideTransitionKind.Zoom)
            const zoomArchive = readFileBinarySync(ARCHIVE_PATH)
            const zoomReader = new ZipReader(zoomArchive)
            const zoom = extractText(zoomReader, "ppt/slides/slide1.xml")
            Assert.isTrue(zoom.indexOf('<p:zoom dir="in"/>') >= 0)
            zoomArchive.close()

            await writeArchive("T", ["Three"], SlideTransitionKind.None)
            const noneArchive = readFileBinarySync(ARCHIVE_PATH)
            const noneReader = new ZipReader(noneArchive)
            const none = extractText(noneReader, "ppt/slides/slide1.xml")
            Assert.isTrue(none.indexOf("<p:transition>") < 0)
            noneArchive.close()
        })
    })
}

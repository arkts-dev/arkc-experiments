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

import { ByteStream, DirectBuffer, encodeStringToDirectBuffer } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import { METHOD_DEFLATE, METHOD_STORE, ZipStreamWriter, ZipStreamEntry } from "arktsx.compress"
import { XmlElement, xmlToString } from "arktsx.xml"
import { SlideTransitionKind } from "./transition"

/**
 * A minimal OOXML (PPTX) writer: one full-bleed picture per slide.
 *
 * A .pptx is a ZIP of OpenXML parts; this writer emits the standard minimal
 * part set (presentation, slide master/layout, theme, core/app properties, one
 * `p:pic`-only slide per image) so the file opens without a "repair" prompt in
 * PowerPoint and LibreOffice. Parts are constructed with `arktsx.xml`'s
 * [XmlElement] and pretty-serialized at two spaces per depth. It is a pure
 * container writer — no rendering, no app loop — so it is unit-testable in
 * isolation. Slides stream into the destination as they are added, so peak
 * memory is one slide image, not the whole deck.
 */

// EMU per CSS pixel at 96 dpi (914400 EMU per inch ÷ 96 px per inch).
const EMU_PER_PX: int = 9525

const NS_REL: string = "http://schemas.openxmlformats.org/package/2006/relationships"
const NS_P: string = "http://schemas.openxmlformats.org/presentationml/2006/main"
const NS_A: string = "http://schemas.openxmlformats.org/drawingml/2006/main"
const NS_R: string = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
const NS_P14: string = "http://schemas.microsoft.com/office/powerpoint/2010/main"
/** The 2010 `p:ext` URI of the discard-image-edit-data setting. */
const P14_DISCARD_IMAGE_EDIT_DATA_URI: string = "{E76CE94A-603C-4142-B9EB-6D1370010A27}"
/** The 2010 `p:ext` URI of the default image DPI setting. */
const P14_DEFAULT_IMAGE_DPI_URI: string = "{D31A062A-798A-4329-ABDD-BBA856620510}"
/** The 2012 `p:ext` URI of the chart-tracking setting. */
const P15_CHART_TRACKING_URI: string = "{FD5EFAAD-0ECE-453E-9831-46B23BE46B34}"
/** The 2012 `p:ext` URI of the slide's saved guides. */
const P15_SLD_GUIDE_LIST_URI: string = "{EFAFB233-063F-42B5-8137-9DF3F51BA10A}"
const NS_P15: string = "http://schemas.microsoft.com/office/powerpoint/2012/main"
/** The theme's own name, reported in `docProps/app.xml`. */
const THEME_NAME: string = "Office"
/** The theme's minor face, reported as the deck's font in `docProps/app.xml`. */
const MINOR_FONT: string = "Calibri"
const NS_MC: string = "http://schemas.openxmlformats.org/markup-compatibility/2006"
/** The 2010 `p:ext` URI PowerPoint uses to mark media as embedded rather than linked. */
const P14_MEDIA_EXT_URI: string = "{DAA4B4D4-6D71-4841-9C94-3DE7FCFB9230}"
/**
 * The relationship type of the part a `p14:media` embeds.
 *
 * It lives in Microsoft's 2007 namespace, not the `officeDocument/2006`
 * relationship namespace the neighbouring types come from — there is no
 * `relationships/media` type in ECMA-376. A relationship carrying an invented
 * URI is one PowerPoint cannot resolve, so it falls back to the picture's
 * `a:videoFile` link, finds no media behind it, and offers to repair the file.
 */
const REL_MEDIA: string = "http://schemas.microsoft.com/office/2007/relationships/media"
/**
 * The parts a package's directory lists first.
 *
 * Entry data streams out as slides are added, so `[Content_Types].xml` is
 * written last — but a reader walks the archive's directory, and that is the
 * order the package presents. Every writer puts these two first, so this one
 * does too.
 */
const CENTRAL_DIRECTORY_LEAD: Array<string> = ["[Content_Types].xml", "_rels/.rels"]
/** Relationship id of the baked slide picture. Each video then takes two ids after it. */
const IMAGE_REL_ID: string = "rId2"
/**
 * Relationship ids for the i-th video of a slide: the `videoFile` link and the
 * `p14:media` embed, which both target the same part.
 */
function videoRelId(index: int): string {
    return `rId${3 + index * 2}`
}

function mediaRelId(index: int): string {
    return `rId${4 + index * 2}`
}

/** `p:cNvPr` id of the i-th video shape; the baked slide is 2, and `p:spTgt` addresses these. */
function videoShapeId(index: int): string {
    return `${3 + index}`
}

const XML_DECLARATION: string = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'

const CT_RELS: string = "application/vnd.openxmlformats-package.relationships+xml"
const CT_PRESENTATION: string = "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"
const CT_SLIDE_MASTER: string = "application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"
const CT_SLIDE_LAYOUT: string = "application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"
const CT_THEME: string = "application/vnd.openxmlformats-officedocument.theme+xml"
const CT_PRES_PROPS: string = "application/vnd.openxmlformats-officedocument.presentationml.presProps+xml"
const CT_VIEW_PROPS: string = "application/vnd.openxmlformats-officedocument.presentationml.viewProps+xml"
const CT_TABLE_STYLES: string = "application/vnd.openxmlformats-officedocument.presentationml.tableStyles+xml"
const CT_CORE: string = "application/vnd.openxmlformats-package.core-properties+xml"
const CT_APP: string = "application/vnd.openxmlformats-officedocument.extended-properties+xml"
const CT_SLIDE: string = "application/vnd.openxmlformats-officedocument.presentationml.slide+xml"

/** Serializes a document part: declaration line, then the pretty-printed tree. */
function document(element: XmlElement): string {
    return `${XML_DECLARATION}\n${xmlToString(element, 2)}`
}

// ── Construction helpers ─────────────────────────────────────────────────────

function relationship(id: string, type: string, target: string): XmlElement {
    return new XmlElement("Relationship")
        .setAttribute("Id", id)
        .setAttribute("Type", type)
        .setAttribute("Target", target)
}

function defaultContentType(extension: string, contentType: string): XmlElement {
    return new XmlElement("Default")
        .setAttribute("Extension", extension)
        .setAttribute("ContentType", contentType)
}

function overrideContentType(partName: string, contentType: string): XmlElement {
    return new XmlElement("Override")
        .setAttribute("PartName", partName)
        .setAttribute("ContentType", contentType)
}

function srgbColor(value: string): XmlElement {
    return new XmlElement("a:srgbClr").setAttribute("val", value)
}

/** A `a:schemeClr` with color-transform children (`a:tint`, `a:shade`, `a:satMod`). */
function schemeColor(value: string, transforms: Array<XmlElement>): XmlElement {
    const color = new XmlElement("a:schemeClr").setAttribute("val", value)
    for (let i: int = 0; i < transforms.length; i++) {
        color.appendElement(transforms[i])
    }
    return color
}

function colorTransform(name: string, value: string): XmlElement {
    return new XmlElement(name).setAttribute("val", value)
}

function gradientStop(position: string, color: XmlElement): XmlElement {
    return new XmlElement("a:gs").setAttribute("pos", position).appendElement(color)
}

function gradientFill(angle: string, scaled: string, stops: Array<XmlElement>): XmlElement {
    const stopList = new XmlElement("a:gsLst")
    for (let i: int = 0; i < stops.length; i++) {
        stopList.appendElement(stops[i])
    }
    return new XmlElement("a:gradFill")
        .setAttribute("rotWithShape", "1")
        .appendElement(stopList)
        .appendElement(new XmlElement("a:lin").setAttribute("ang", angle).setAttribute("scaled", scaled))
}

/** The standard `a:ln` of a theme's `a:lnStyleLst`. */
function themeLine(width: string, fill: XmlElement): XmlElement {
    return new XmlElement("a:ln")
        .setAttribute("w", width)
        .setAttribute("cap", "flat")
        .setAttribute("cmpd", "sng")
        .setAttribute("algn", "ctr")
        .appendElement(new XmlElement("a:solidFill").appendElement(fill))
        .appendElement(new XmlElement("a:prstDash").setAttribute("val", "solid"))
}

/** The `p:spTree` group header shared by master, layout, and slide parts. */
function shapeTree(): XmlElement {
    return new XmlElement("p:spTree")
        .appendElement(new XmlElement("p:nvGrpSpPr")
            .appendElement(new XmlElement("p:cNvPr").setAttribute("id", "1").setAttribute("name", ""))
            .appendElement(new XmlElement("p:cNvGrpSpPr"))
            .appendElement(new XmlElement("p:nvPr")))
        .appendElement(new XmlElement("p:grpSpPr")
            .appendElement(new XmlElement("a:xfrm")
                .appendElement(new XmlElement("a:off").setAttribute("x", "0").setAttribute("y", "0"))
                .appendElement(new XmlElement("a:ext").setAttribute("cx", "0").setAttribute("cy", "0"))
                .appendElement(new XmlElement("a:chOff").setAttribute("x", "0").setAttribute("y", "0"))
                .appendElement(new XmlElement("a:chExt").setAttribute("cx", "0").setAttribute("cy", "0"))))
}

function viewScale(): XmlElement {
    return new XmlElement("p:scale")
        .appendElement(new XmlElement("a:sx").setAttribute("n", "100").setAttribute("d", "100"))
        .appendElement(new XmlElement("a:sy").setAttribute("n", "100").setAttribute("d", "100"))
}

function viewFrame(varScale: boolean): XmlElement {
    const frame = new XmlElement("p:cViewPr")
    if (varScale) {
        frame.setAttribute("varScale", "1")
    }
    return frame
        .appendElement(viewScale())
        .appendElement(new XmlElement("p:origin").setAttribute("x", "0").setAttribute("y", "0"))
}

/** The `p:transition` for a kind, or undefined for a hard cut (None). */
function transitionElement(kind: SlideTransitionKind): XmlElement | undefined {
    // Push `dir` names the edge the incoming slide enters from — the FORWARD
    // direction (next slide from the right / from below) is "r"/"d"; "l"/"u"
    // play backward, as if returning to a previous slide. Zoom's "in" is the
    // spec's in/out direction attribute (`dir`, not the nonexistent `tp`).
    switch (kind) {
        case SlideTransitionKind.Fade:
            return new XmlElement("p:transition").appendElement(new XmlElement("p:fade"))
        case SlideTransitionKind.Slide:
            return new XmlElement("p:transition").appendElement(new XmlElement("p:push").setAttribute("dir", "r"))
        case SlideTransitionKind.SlideUp:
            return new XmlElement("p:transition").appendElement(new XmlElement("p:push").setAttribute("dir", "d"))
        case SlideTransitionKind.Zoom:
            return new XmlElement("p:transition").appendElement(new XmlElement("p:zoom").setAttribute("dir", "in"))
        default:
            return undefined
    }
}

// ── Static parts ─────────────────────────────────────────────────────────────

function rootRelationships(): XmlElement {
    return new XmlElement("Relationships")
        .setAttribute("xmlns", NS_REL)
        .appendElement(relationship("rId1", `${NS_R}/officeDocument`, "ppt/presentation.xml"))
        .appendElement(relationship("rId2", `${NS_REL}/metadata/core-properties`, "docProps/core.xml"))
        .appendElement(relationship("rId3", `${NS_R}/extended-properties`, "docProps/app.xml"))
}

function presentationProps(): XmlElement {
    // The two 2010 extensions a deck carries from PowerPoint: whether to discard
    // image edit data on save, and the DPI images are exported at. Both are its
    // defaults for a deck that has never been saved by PowerPoint.
    return new XmlElement("p:presentationPr")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("xmlns:r", NS_R)
        .setAttribute("xmlns:p", NS_P)
        .appendElement(new XmlElement("p:extLst")
            .appendElement(new XmlElement("p:ext")
                .setAttribute("uri", P14_DISCARD_IMAGE_EDIT_DATA_URI)
                .appendElement(new XmlElement("p14:discardImageEditData")
                    .setAttribute("xmlns:p14", NS_P14)
                    .setAttribute("val", "0")))
            .appendElement(new XmlElement("p:ext")
                .setAttribute("uri", P14_DEFAULT_IMAGE_DPI_URI)
                .appendElement(new XmlElement("p14:defaultImageDpi")
                    .setAttribute("xmlns:p14", NS_P14)
                    .setAttribute("val", "220")))
            .appendElement(new XmlElement("p:ext")
                .setAttribute("uri", P15_CHART_TRACKING_URI)
                .appendElement(new XmlElement("p15:chartTrackingRefBased")
                    .setAttribute("xmlns:p15", NS_P15)
                    .setAttribute("val", "0"))))
}

function viewProps(): XmlElement {
    return new XmlElement("p:viewPr")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("xmlns:r", NS_R)
        .setAttribute("xmlns:p", NS_P)
        .appendElement(new XmlElement("p:normalViewPr")
            .appendElement(new XmlElement("p:restoredLeft").setAttribute("sz", "15620"))
            .appendElement(new XmlElement("p:restoredTop").setAttribute("sz", "94660")))
        .appendElement(new XmlElement("p:slideViewPr")
            .appendElement(new XmlElement("p:cSldViewPr")
                .appendElement(viewFrame(true))
                .appendElement(new XmlElement("p:guideLst"))))
        .appendElement(new XmlElement("p:notesTextViewPr")
            .appendElement(viewFrame(false)))
        .appendElement(new XmlElement("p:gridSpacing").setAttribute("cx", "72008").setAttribute("cy", "72008"))
}

function tableStyles(): XmlElement {
    return new XmlElement("a:tblStyleLst")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("def", "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}")
}

// The default Office theme (color scheme, font scheme, format scheme). A
// complete theme is required: PowerPoint's validator rejects a sparse one.
function themeElement(): XmlElement {
    return new XmlElement("a:theme")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("name", "Office")
        .appendElement(new XmlElement("a:themeElements")
            .appendElement(new XmlElement("a:clrScheme")
                .setAttribute("name", "Office")
                .appendElement(new XmlElement("a:dk1").appendElement(
                    new XmlElement("a:sysClr").setAttribute("val", "windowText").setAttribute("lastClr", "000000")))
                .appendElement(new XmlElement("a:lt1").appendElement(
                    new XmlElement("a:sysClr").setAttribute("val", "window").setAttribute("lastClr", "FFFFFF")))
                .appendElement(new XmlElement("a:dk2").appendElement(srgbColor("1F497D")))
                .appendElement(new XmlElement("a:lt2").appendElement(srgbColor("EEECE1")))
                .appendElement(new XmlElement("a:accent1").appendElement(srgbColor("4F81BD")))
                .appendElement(new XmlElement("a:accent2").appendElement(srgbColor("C0504D")))
                .appendElement(new XmlElement("a:accent3").appendElement(srgbColor("9BBB59")))
                .appendElement(new XmlElement("a:accent4").appendElement(srgbColor("8064A2")))
                .appendElement(new XmlElement("a:accent5").appendElement(srgbColor("4BACC6")))
                .appendElement(new XmlElement("a:accent6").appendElement(srgbColor("F79646")))
                .appendElement(new XmlElement("a:hlink").appendElement(srgbColor("0000FF")))
                .appendElement(new XmlElement("a:folHlink").appendElement(srgbColor("800080"))))
            .appendElement(new XmlElement("a:fontScheme")
                .setAttribute("name", "Office")
                .appendElement(new XmlElement("a:majorFont")
                    .appendElement(new XmlElement("a:latin").setAttribute("typeface", "Calibri Light"))
                    .appendElement(new XmlElement("a:ea").setAttribute("typeface", ""))
                    .appendElement(new XmlElement("a:cs").setAttribute("typeface", "")))
                .appendElement(new XmlElement("a:minorFont")
                    .appendElement(new XmlElement("a:latin").setAttribute("typeface", "Calibri"))
                    .appendElement(new XmlElement("a:ea").setAttribute("typeface", ""))
                    .appendElement(new XmlElement("a:cs").setAttribute("typeface", ""))))
            .appendElement(formatScheme()))
        .appendElement(new XmlElement("a:objectDefaults"))
        .appendElement(new XmlElement("a:extraClrSchemeLst"))
}

function formatScheme(): XmlElement {
    const plainScheme = schemeColor("phClr", [])
    const shade95 = schemeColor("phClr", [colorTransform("a:shade", "95000"), colorTransform("a:satMod", "105000")])
    return new XmlElement("a:fmtScheme")
        .setAttribute("name", "Office")
        .appendElement(new XmlElement("a:fillStyleLst")
            .appendElement(new XmlElement("a:solidFill").appendElement(plainScheme))
            .appendElement(gradientFill("16200000", "1", [
                gradientStop("0", schemeColor("phClr", [colorTransform("a:tint", "50000"), colorTransform("a:satMod", "300000")])),
                gradientStop("100000", schemeColor("phClr", [colorTransform("a:shade", "100000"), colorTransform("a:satMod", "200000")])),
            ]))
            .appendElement(gradientFill("16200000", "0", [
                gradientStop("0", schemeColor("phClr", [colorTransform("a:tint", "100000"), colorTransform("a:shade", "100000"), colorTransform("a:satMod", "130000")])),
                gradientStop("100000", schemeColor("phClr", [colorTransform("a:tint", "50000"), colorTransform("a:shade", "100000"), colorTransform("a:satMod", "350000")])),
            ])))
        .appendElement(new XmlElement("a:lnStyleLst")
            .appendElement(themeLine("9525", shade95))
            .appendElement(themeLine("25400", plainScheme))
            .appendElement(themeLine("38100", plainScheme)))
        .appendElement(new XmlElement("a:effectStyleLst")
            .appendElement(new XmlElement("a:effectStyle").appendElement(new XmlElement("a:effectLst")))
            .appendElement(new XmlElement("a:effectStyle").appendElement(new XmlElement("a:effectLst")))
            .appendElement(new XmlElement("a:effectStyle").appendElement(new XmlElement("a:effectLst"))))
        .appendElement(new XmlElement("a:bgFillStyleLst")
            .appendElement(new XmlElement("a:solidFill").appendElement(plainScheme))
            .appendElement(gradientFill("16200000", "1", [
                gradientStop("0", schemeColor("phClr", [colorTransform("a:tint", "40000"), colorTransform("a:satMod", "350000")])),
                gradientStop("100000", schemeColor("phClr", [colorTransform("a:shade", "100000"), colorTransform("a:satMod", "135000")])),
            ]))
            .appendElement(gradientFill("16200000", "0", [
                gradientStop("0", schemeColor("phClr", [colorTransform("a:tint", "100000"), colorTransform("a:shade", "100000"), colorTransform("a:satMod", "130000")])),
                gradientStop("100000", schemeColor("phClr", [colorTransform("a:tint", "50000"), colorTransform("a:shade", "100000"), colorTransform("a:satMod", "350000")])),
            ])))
}

// ── Text styles ──────────────────────────────────────────────────────────────

// PowerPoint requires the deck to *declare* its text styles even when nothing
// on any slide uses them: a slide master without `p:txStyles`, or a presentation
// without `p:defaultTextStyle`, is schema-valid (both are `minOccurs="0"`) but
// PowerPoint's validator rejects it and offers to repair the file. These mirror
// the styles PowerPoint writes for a 16:9 deck built on the Office theme.

/** `a:defRPr` of a style level: the theme's ink, and its face for every script slot. */
function styleRun(size: string, major: boolean): XmlElement {
    const slot: string = major ? "+mj" : "+mn"
    return new XmlElement("a:defRPr")
        .setAttribute("sz", size)
        .setAttribute("kern", "1200")
        .appendElement(new XmlElement("a:solidFill")
            .appendElement(new XmlElement("a:schemeClr").setAttribute("val", "tx1")))
        .appendElement(new XmlElement("a:latin").setAttribute("typeface", `${slot}-lt`))
        .appendElement(new XmlElement("a:ea").setAttribute("typeface", `${slot}-ea`))
        .appendElement(new XmlElement("a:cs").setAttribute("typeface", `${slot}-cs`))
}

/**
 * `a:lvlNpPr`: one outline level's margins and shared layout attributes. A
 * negative [margin] leaves `marL` off entirely, which is how the title style is
 * written — it starts at the text column rather than being indented into it.
 */
function styleLevel(level: int, margin: int, hanging: boolean): XmlElement {
    const element = new XmlElement(`a:lvl${level}pPr`)
    if (margin >= 0) {
        element.setAttribute("marL", `${margin}`)
    }
    if (hanging) {
        // A hanging indent is what puts the bullet outside the text column.
        element.setAttribute("indent", "-228600")
    }
    return element
        .setAttribute("algn", "l")
        .setAttribute("defTabSz", "914400")
        .setAttribute("rtl", "0")
        .setAttribute("eaLnBrk", "1")
        .setAttribute("latinLnBrk", "0")
        .setAttribute("hangingPunct", "1")
}

/** A level's `a:lnSpc`/`a:spcBef` as a percentage of the line height. */
function percentSpacing(tag: string, value: string): XmlElement {
    return new XmlElement(tag).appendElement(new XmlElement("a:spcPct").setAttribute("val", value))
}

/** A level's `a:lnSpc`/`a:spcBef` in points, the unit `a:spcBef` usually takes. */
function pointSpacing(tag: string, value: string): XmlElement {
    return new XmlElement(tag).appendElement(new XmlElement("a:spcPts").setAttribute("val", value))
}

/** The bulleted body outline: nine levels, stepping out by a half inch each. */
function bodyStyleElement(): XmlElement {
    const sizes: Array<string> = ["2800", "2400", "2000", "1800", "1800", "1800", "1800", "1800", "1800"]
    const style = new XmlElement("p:bodyStyle")
    for (let i: int = 0; i < 9; i++) {
        style.appendElement(styleLevel(i + 1, 228600 + i * 457200, true)
            .appendElement(percentSpacing("a:lnSpc", "90000"))
            .appendElement(pointSpacing("a:spcBef", i == 0 ? "1000" : "500"))
            .appendElement(new XmlElement("a:buFont")
                .setAttribute("typeface", "Arial")
                .setAttribute("panose", "020B0604020202020204")
                .setAttribute("pitchFamily", "34")
                .setAttribute("charset", "0"))
            .appendElement(new XmlElement("a:buChar").setAttribute("char", "•"))
            .appendElement(styleRun(sizes[i], false)))
    }
    return style
}

/**
 * An unbulleted nine-level outline with a default paragraph — `p:otherStyle`,
 * and the presentation's `p:defaultTextStyle`. Both open with the same
 * `a:defPPr` because neither is reached through a placeholder that would
 * otherwise supply a language.
 */
function plainStyleLevels(style: XmlElement): XmlElement {
    style.appendElement(new XmlElement("a:defPPr")
        .appendElement(new XmlElement("a:defRPr").setAttribute("lang", "en-US")))
    for (let i: int = 0; i < 9; i++) {
        style.appendElement(styleLevel(i + 1, i * 457200, false).appendElement(styleRun("1800", false)))
    }
    return style
}

/** The master's `p:txStyles`: title, body, and other. */
function textStylesElement(): XmlElement {
    return new XmlElement("p:txStyles")
        .appendElement(new XmlElement("p:titleStyle")
            .appendElement(styleLevel(1, -1, false)
                .appendElement(percentSpacing("a:lnSpc", "90000"))
                .appendElement(percentSpacing("a:spcBef", "0"))
                .appendElement(new XmlElement("a:buNone"))
                .appendElement(styleRun("4400", true))))
        .appendElement(bodyStyleElement())
        .appendElement(plainStyleLevels(new XmlElement("p:otherStyle")))
}

/** The presentation's `p:defaultTextStyle`, the fallback for any text shape. */
function defaultTextStyleElement(): XmlElement {
    return plainStyleLevels(new XmlElement("p:defaultTextStyle"))
}

function slideMasterElement(): XmlElement {
    return new XmlElement("p:sldMaster")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("xmlns:r", NS_R)
        .setAttribute("xmlns:p", NS_P)
        .appendElement(new XmlElement("p:cSld")
            .appendElement(new XmlElement("p:bg")
                .appendElement(new XmlElement("p:bgRef").setAttribute("idx", "1001")
                    .appendElement(new XmlElement("a:schemeClr").setAttribute("val", "bg1"))))
            .appendElement(shapeTree()))
        .appendElement(new XmlElement("p:clrMap")
            .setAttribute("bg1", "lt1").setAttribute("tx1", "dk1")
            .setAttribute("bg2", "lt2").setAttribute("tx2", "dk2")
            .setAttribute("accent1", "accent1").setAttribute("accent2", "accent2")
            .setAttribute("accent3", "accent3").setAttribute("accent4", "accent4")
            .setAttribute("accent5", "accent5").setAttribute("accent6", "accent6")
            .setAttribute("hlink", "hlink").setAttribute("folHlink", "folHlink"))
        .appendElement(new XmlElement("p:sldLayoutIdLst")
            .appendElement(new XmlElement("p:sldLayoutId").setAttribute("id", "2147483649").setAttribute("r:id", "rId1")))
        .appendElement(textStylesElement())
}

function slideMasterRelationships(): XmlElement {
    return new XmlElement("Relationships")
        .setAttribute("xmlns", NS_REL)
        .appendElement(relationship("rId1", `${NS_R}/slideLayout`, "../slideLayouts/slideLayout1.xml"))
        .appendElement(relationship("rId2", `${NS_R}/theme`, "../theme/theme1.xml"))
}

function slideLayoutElement(): XmlElement {
    return new XmlElement("p:sldLayout")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("xmlns:r", NS_R)
        .setAttribute("xmlns:p", NS_P)
        .setAttribute("type", "blank")
        .setAttribute("preserve", "1")
        .appendElement(new XmlElement("p:cSld")
            .setAttribute("name", "Blank")
            .appendElement(shapeTree()))
        .appendElement(new XmlElement("p:clrMapOvr").appendElement(new XmlElement("a:masterClrMapping")))
}

function slideLayoutRelationships(): XmlElement {
    return new XmlElement("Relationships")
        .setAttribute("xmlns", NS_REL)
        .appendElement(relationship("rId1", `${NS_R}/slideMaster`, "../slideMasters/slideMaster1.xml"))
}

const ROOT_RELS: string = document(rootRelationships())
const PRES_PROPS: string = document(presentationProps())
const VIEW_PROPS: string = document(viewProps())
const TABLE_STYLES: string = document(tableStyles())
const THEME: string = document(themeElement())
const SLIDE_MASTER: string = document(slideMasterElement())
const SLIDE_MASTER_RELS: string = document(slideMasterRelationships())
const SLIDE_LAYOUT: string = document(slideLayoutElement())
const SLIDE_LAYOUT_RELS: string = document(slideLayoutRelationships())

// ── Dynamic parts ────────────────────────────────────────────────────────────

/**
 * The content type of an embedded media part, by extension. PowerPoint keys a
 * media part off the package `Default` for its extension, so this is what makes
 * the video playable rather than an untyped blob in `ppt/media`.
 */
function mediaContentType(extension: string): string {
    if (extension == "mp4" || extension == "m4v") return "video/mp4"
    if (extension == "mov") return "video/quicktime"
    if (extension == "webm") return "video/webm"
    // PowerPoint embeds AVI and WMV too, and will not play a media part whose
    // package `Default` is not a video type. `.avi` reached the fallback below
    // until 2026-09-21, so a deck whose clip resolved to an `.avi` shipped a
    // part declared `application/octet-stream` while its slide referenced it as
    // a `video` relationship — and PowerPoint offered to repair the file.
    if (extension == "avi") return "video/avi"
    if (extension == "wmv") return "video/x-ms-wmv"
    if (extension == "mpg" || extension == "mpeg") return "video/mpeg"
    if (extension == "m4a") return "audio/mp4"
    if (extension == "mp3") return "audio/mpeg"
    return "application/octet-stream"
}

function contentTypes(slideCount: int, mediaExtensions: Array<string>): XmlElement {
    const types = new XmlElement("Types")
        .setAttribute("xmlns", "http://schemas.openxmlformats.org/package/2006/content-types")
        .appendElement(defaultContentType("rels", CT_RELS))
        .appendElement(defaultContentType("xml", "application/xml"))
        .appendElement(defaultContentType("png", "image/png"))
    // One `Default` per distinct embedded-media extension. Without it the video
    // is an untyped blob and PowerPoint refuses to play it.
    for (let m: int = 0; m < mediaExtensions.length; m++) {
        types.appendElement(defaultContentType(mediaExtensions[m], mediaContentType(mediaExtensions[m])))
    }
    types
        .appendElement(overrideContentType("/ppt/presentation.xml", CT_PRESENTATION))
        .appendElement(overrideContentType("/ppt/slideMasters/slideMaster1.xml", CT_SLIDE_MASTER))
        .appendElement(overrideContentType("/ppt/slideLayouts/slideLayout1.xml", CT_SLIDE_LAYOUT))
        .appendElement(overrideContentType("/ppt/theme/theme1.xml", CT_THEME))
        .appendElement(overrideContentType("/ppt/presProps.xml", CT_PRES_PROPS))
        .appendElement(overrideContentType("/ppt/viewProps.xml", CT_VIEW_PROPS))
        .appendElement(overrideContentType("/ppt/tableStyles.xml", CT_TABLE_STYLES))
        .appendElement(overrideContentType("/docProps/core.xml", CT_CORE))
        .appendElement(overrideContentType("/docProps/app.xml", CT_APP))
    for (let i: int = 1; i <= slideCount; i++) {
        types.appendElement(overrideContentType(`/ppt/slides/slide${i}.xml`, CT_SLIDE))
    }
    return types
}

/**
 * A slide's embedded video: the media part's file name and the rectangle its
 * picture occupies, in the deck's own pixel space.
 *
 * The rectangle is the box the slide laid the video panel out into, not the
 * panel's requested size — the poster frame is the slide's baked raster, so the
 * picture has to land exactly on the rectangle already painted into it.
 */
export class SlideMedia {
    readonly fileName: string
    readonly x: int
    readonly y: int
    readonly width: int
    readonly height: int

    constructor(fileName: string, x: int, y: int, width: int, height: int) {
        this.fileName = fileName
        this.x = x
        this.y = y
        this.width = width
        this.height = height
    }

    /** The media part's extension — what the package's content types are keyed on. */
    get extension(): string {
        const dot = this.fileName.lastIndexOf(".")
        return dot < 0 ? "" : this.fileName.substring(dot + 1).toLowerCase()
    }
}

function coreProps(title: string): XmlElement {
    return new XmlElement("cp:coreProperties")
        .setAttribute("xmlns:cp", "http://schemas.openxmlformats.org/package/2006/metadata/core-properties")
        .setAttribute("xmlns:dc", "http://purl.org/dc/elements/1.1/")
        .setAttribute("xmlns:dcterms", "http://purl.org/dc/terms/")
        .setAttribute("xmlns:dcmitype", "http://purl.org/dc/dcmitype/")
        .setAttribute("xmlns:xsi", "http://www.w3.org/2001/XMLSchema-instance")
        .appendElement(new XmlElement("dc:title").appendText(title))
        .appendElement(new XmlElement("dc:creator").appendText("arkui3"))
        .appendElement(new XmlElement("cp:lastModifiedBy").appendText("arkui3"))
        .appendElement(new XmlElement("cp:revision").appendText("1"))
}

/** One `vt:variant` pair of the document's heading index. */
function headingPair(heading: string, count: int): Array<XmlElement> {
    return [
        new XmlElement("vt:variant").appendElement(new XmlElement("vt:lpstr").appendText(heading)),
        new XmlElement("vt:variant").appendElement(new XmlElement("vt:i4").appendText(`${count}`)),
    ]
}

/**
 * `docProps/app.xml` — the document statistics a reader shows in a file's
 * properties. TitlesOfParts is what makes the deck searchable by slide title
 * before it is opened, so the slide titles are carried through from [PptxWriter.addSlide].
 */
function appProps(slideCount: int, titles: Array<string>, mediaClipCount: int): XmlElement {
    // Two entries precede the slide titles in TitlesOfParts: the font and the
    // theme the deck is drawn with, matching the HeadingPairs below.
    const parts = new XmlElement("vt:vector").setAttribute("size", `${slideCount + 2}`).setAttribute("baseType", "lpstr")
        .appendElement(new XmlElement("vt:lpstr").appendText(MINOR_FONT))
        .appendElement(new XmlElement("vt:lpstr").appendText(THEME_NAME))
    for (let i: int = 0; i < titles.length; i++) {
        parts.appendElement(new XmlElement("vt:lpstr").appendText(titles[i]))
    }
    const pairs = new XmlElement("vt:vector").setAttribute("size", "6").setAttribute("baseType", "variant")
    const fontPair = headingPair("Fonts Used", 1)
    const themePair = headingPair("Theme", 1)
    const titlePair = headingPair("Slide Titles", slideCount)
    for (let i: int = 0; i < fontPair.length; i++) pairs.appendElement(fontPair[i])
    for (let i: int = 0; i < themePair.length; i++) pairs.appendElement(themePair[i])
    for (let i: int = 0; i < titlePair.length; i++) pairs.appendElement(titlePair[i])
    return new XmlElement("Properties")
        .setAttribute("xmlns", "http://schemas.openxmlformats.org/officeDocument/2006/extended-properties")
        .setAttribute("xmlns:vt", "http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes")
        .appendElement(new XmlElement("TotalTime").appendText("0"))
        .appendElement(new XmlElement("Words").appendText("0"))
        .appendElement(new XmlElement("Application").appendText("arkui3 preso"))
        .appendElement(new XmlElement("PresentationFormat").appendText("Widescreen"))
        .appendElement(new XmlElement("Paragraphs").appendText("0"))
        .appendElement(new XmlElement("Slides").appendText(`${slideCount}`))
        .appendElement(new XmlElement("Notes").appendText("0"))
        .appendElement(new XmlElement("HiddenSlides").appendText("0"))
        .appendElement(new XmlElement("MMClips").appendText(`${mediaClipCount}`))
        .appendElement(new XmlElement("ScaleCrop").appendText("false"))
        .appendElement(new XmlElement("HeadingPairs").appendElement(pairs))
        .appendElement(new XmlElement("TitlesOfParts").appendElement(parts))
        .appendElement(new XmlElement("LinksUpToDate").appendText("false"))
        .appendElement(new XmlElement("SharedDoc").appendText("false"))
        .appendElement(new XmlElement("HyperlinksChanged").appendText("false"))
        .appendElement(new XmlElement("AppVersion").appendText("16.0000"))
}

function presentationElement(cx: int, cy: int, slideCount: int): XmlElement {
    const slideIds = new XmlElement("p:sldIdLst")
    for (let i: int = 0; i < slideCount; i++) {
        slideIds.appendElement(new XmlElement("p:sldId").setAttribute("id", `${256 + i}`).setAttribute("r:id", `rId${2 + i}`))
    }
    return new XmlElement("p:presentation")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("xmlns:r", NS_R)
        .setAttribute("xmlns:p", NS_P)
        .appendElement(new XmlElement("p:sldMasterIdLst")
            .appendElement(new XmlElement("p:sldMasterId").setAttribute("id", "2147483648").setAttribute("r:id", "rId1")))
        .appendElement(slideIds)
        .appendElement(new XmlElement("p:sldSz").setAttribute("cx", `${cx}`).setAttribute("cy", `${cy}`))
        .appendElement(new XmlElement("p:notesSz").setAttribute("cx", "6858000").setAttribute("cy", "9144000"))
        .appendElement(defaultTextStyleElement())
        .appendElement(new XmlElement("p:extLst")
            .appendElement(new XmlElement("p:ext")
                .setAttribute("uri", P15_SLD_GUIDE_LIST_URI)
                .appendElement(new XmlElement("p15:sldGuideLst").setAttribute("xmlns:p15", NS_P15))))
}

function presentationRelationships(slideCount: int): XmlElement {
    const relationships = new XmlElement("Relationships")
        .setAttribute("xmlns", NS_REL)
        .appendElement(relationship("rId1", `${NS_R}/slideMaster`, "slideMasters/slideMaster1.xml"))
    for (let i: int = 0; i < slideCount; i++) {
        relationships.appendElement(relationship(`rId${2 + i}`, `${NS_R}/slide`, `slides/slide${i + 1}.xml`))
    }
    const next = slideCount + 2
    relationships
        .appendElement(relationship(`rId${next}`, `${NS_R}/theme`, "theme/theme1.xml"))
        .appendElement(relationship(`rId${next + 1}`, `${NS_R}/presProps`, "presProps.xml"))
        .appendElement(relationship(`rId${next + 2}`, `${NS_R}/viewProps`, "viewProps.xml"))
        .appendElement(relationship(`rId${next + 3}`, `${NS_R}/tableStyles`, "tableStyles.xml"))
    return relationships
}

/**
 * The embedded-video picture: a second `p:pic` over the baked slide raster.
 *
 * Its `a:blip` is the slide's own PNG, so the poster the audience sees before
 * clicking is exactly the slide as rendered. `a:videoFile` is the legacy *link*
 * form and `p14:media` the 2010 extension that makes the part **embedded**
 * rather than referenced; PowerPoint writes the pair together, and a reader
 * that understands only one of them still finds the file. The `hlinkClick` with
 * `ppaction://media` is what makes clicking the poster start playback.
 */
function videoPicElement(media: SlideMedia, index: int, cx: int, cy: int): XmlElement {
    return new XmlElement("p:pic")
        .appendElement(new XmlElement("p:nvPicPr")
            .appendElement(new XmlElement("p:cNvPr")
                .setAttribute("id", videoShapeId(index))
                .setAttribute("name", media.fileName)
                .appendElement(new XmlElement("a:hlinkClick")
                    .setAttribute("r:id", "")
                    .setAttribute("action", "ppaction://media")))
            .appendElement(new XmlElement("p:cNvPicPr")
                .appendElement(new XmlElement("a:picLocks").setAttribute("noChangeAspect", "1")))
            .appendElement(new XmlElement("p:nvPr")
                .appendElement(new XmlElement("a:videoFile").setAttribute("r:link", videoRelId(index)))
                .appendElement(new XmlElement("p:extLst")
                    .appendElement(new XmlElement("p:ext")
                        .setAttribute("uri", P14_MEDIA_EXT_URI)
                        .appendElement(new XmlElement("p14:media")
                            .setAttribute("xmlns:p14", NS_P14)
                            .setAttribute("r:embed", mediaRelId(index)))))))
        .appendElement(new XmlElement("p:blipFill")
            .appendElement(new XmlElement("a:blip").setAttribute("r:embed", IMAGE_REL_ID))
            // The poster is the slide's own raster, but the picture is only the
            // video's rectangle — so the blip must be *cropped* to that region.
            // Without this the rectangle shows the whole slide squeezed into it,
            // which reads as a broken image rather than a video waiting to play.
            .appendElement(srcRectElement(media, cx, cy))
            .appendElement(new XmlElement("a:stretch").appendElement(new XmlElement("a:fillRect"))))
        .appendElement(new XmlElement("p:spPr")
            .appendElement(new XmlElement("a:xfrm")
                .appendElement(new XmlElement("a:off")
                    .setAttribute("x", `${media.x * EMU_PER_PX}`)
                    .setAttribute("y", `${media.y * EMU_PER_PX}`))
                .appendElement(new XmlElement("a:ext")
                    .setAttribute("cx", `${media.width * EMU_PER_PX}`)
                    .setAttribute("cy", `${media.height * EMU_PER_PX}`)))
            .appendElement(new XmlElement("a:prstGeom").setAttribute("prst", "rect")
                .appendElement(new XmlElement("a:avLst"))))
}

/**
 * The crop that turns the whole-slide poster into the video's own region.
 *
 * `a:srcRect` insets are fractions of the source image in thousandths of a
 * percent, measured from each edge — so the rectangle picks up exactly the
 * pixels the deck painted there. A degenerate rectangle (a panel off the slide,
 * or one of zero size) is left uncropped rather than emitting a negative inset
 * the schema forbids.
 */
function srcRectElement(media: SlideMedia, cx: int, cy: int): XmlElement {
    const rect = new XmlElement("a:srcRect")
    if (cx <= 0 || cy <= 0) return rect
    const left = media.x * EMU_PER_PX
    const top = media.y * EMU_PER_PX
    const width = media.width * EMU_PER_PX
    const height = media.height * EMU_PER_PX
    if (width <= 0 || height <= 0 || left < 0 || top < 0 || left + width > cx || top + height > cy) return rect
    const scale = 100000.0
    const l = Math.round(left.toFloat() / cx.toFloat() * scale).toInt()
    const t = Math.round(top.toFloat() / cy.toFloat() * scale).toInt()
    const r = Math.round((cx - left - width).toFloat() / cx.toFloat() * scale).toInt()
    const b = Math.round((cy - top - height).toFloat() / cy.toFloat() * scale).toInt()
    return rect.setAttribute("l", `${l}`).setAttribute("t", `${t}`)
        .setAttribute("r", `${r}`).setAttribute("b", `${b}`)
}

function slideElement(title: string, cx: int, cy: int, transition: SlideTransitionKind,
    media: Array<SlideMedia> = [], durations: Array<int> = []): XmlElement {
    const tree = shapeTree()
        .appendElement(new XmlElement("p:pic")
            .appendElement(new XmlElement("p:nvPicPr")
                .appendElement(new XmlElement("p:cNvPr").setAttribute("id", "2").setAttribute("name", title))
                .appendElement(new XmlElement("p:cNvPicPr")
                    .appendElement(new XmlElement("a:picLocks").setAttribute("noChangeAspect", "1")))
                .appendElement(new XmlElement("p:nvPr")))
            .appendElement(new XmlElement("p:blipFill")
                .appendElement(new XmlElement("a:blip").setAttribute("r:embed", IMAGE_REL_ID))
                .appendElement(new XmlElement("a:stretch")
                    .appendElement(new XmlElement("a:fillRect"))))
            .appendElement(new XmlElement("p:spPr")
                .appendElement(new XmlElement("a:xfrm")
                    .appendElement(new XmlElement("a:off").setAttribute("x", "0").setAttribute("y", "0"))
                    .appendElement(new XmlElement("a:ext").setAttribute("cx", `${cx}`).setAttribute("cy", `${cy}`)))
                .appendElement(new XmlElement("a:prstGeom")
                    .setAttribute("prst", "rect")
                    .appendElement(new XmlElement("a:avLst")))))
    // The video sits over the baked slide, on the rectangle the deck laid its
    // panel out into, so its poster is the frame already painted underneath.
    for (let i: int = 0; i < media.length; i++) {
        tree.appendElement(videoPicElement(media[i], i, cx, cy))
    }
    const slide = new XmlElement("p:sld")
        .setAttribute("xmlns:a", NS_A)
        .setAttribute("xmlns:r", NS_R)
        .setAttribute("xmlns:p", NS_P)
        .appendElement(new XmlElement("p:cSld").appendElement(tree))
        .appendElement(new XmlElement("p:clrMapOvr").appendElement(new XmlElement("a:masterClrMapping")))
    const transitionNode = transitionElement(transition)
    if (transitionNode !== undefined) {
        slide.appendElement(transitionNode)
    }
    // `p:timing` follows `p:transition` in CT_Slide's sequence, and only a slide
    // with media has one.
    if (media.length > 0) {
        slide.appendElement(videoTimingElement(media.length, durations))
        // The 2010 extension namespace rides on the slide that uses it, so a
        // deck without video keeps the exact part it had before.
        slide.setAttribute("xmlns:p14", NS_P14)
            .setAttribute("xmlns:mc", NS_MC)
            .setAttribute("mc:Ignorable", "p14")
    }
    return slide
}

function slideRelationships(slideNumber: int, media: Array<SlideMedia>): XmlElement {
    const rels = new XmlElement("Relationships")
        .setAttribute("xmlns", NS_REL)
        .appendElement(relationship("rId1", `${NS_R}/slideLayout`, "../slideLayouts/slideLayout1.xml"))
        .appendElement(relationship(IMAGE_REL_ID, `${NS_R}/image`, `../media/image${slideNumber}.png`))
    // Two relationships per video, both to the same part: `videoFile` is the
    // legacy link form and `p14:media` the embedded one, whose type is
    // Microsoft's rather than ECMA-376's (see [REL_MEDIA]). PowerPoint
    // resolves the media through the second; a reader that only understands
    // the first still finds the file.
    for (let i: int = 0; i < media.length; i++) {
        const target = `../media/${media[i].fileName}`
        rels.appendElement(relationship(videoRelId(i), `${NS_R}/video`, target))
        rels.appendElement(relationship(mediaRelId(i), REL_MEDIA, target))
    }
    return rels
}

// ── Media duration ───────────────────────────────────────────────────────────

/** Big-endian unsigned 32-bit read; `readInt8` is signed, so mask each byte. */
function readU32(data: DirectBuffer, offset: int): long {
    let value: long = Int.toLong(0)
    for (let i: int = 0; i < 4; i++) {
        value = value * Int.toLong(256) + Int.toLong(data.readInt8(offset + i) & 0xFF)
    }
    return value
}

/** The four-character type of the ISO base media box whose header starts at [offset]. */
function boxType(data: DirectBuffer, offset: int): string {
    return data.decodeToString(offset, 4, new OutI32())
}

/** The header offset of the first box named [name] within [start, end), or -1. */
function findBox(data: DirectBuffer, start: int, end: int, name: string): int {
    let offset = start
    while (offset + 8 <= end) {
        const size = readU32(data, offset)
        if (size < Int.toLong(8)) return -1
        if (boxType(data, offset + 4) == name) return offset
        offset = offset + size.toInt()
    }
    return -1
}

/**
 * A video's running time in milliseconds, or -1 when it cannot be read.
 *
 * The `p:cBhvr` of a media call carries the clip's length so PowerPoint knows
 * how long the effect lasts; it writes that value from the file's own `mvhd`.
 * Anything unexpected — a truncated box, a zero timescale — yields -1 and the
 * caller leaves the attribute off, which the schema's `indefinite` default
 * covers, rather than writing a duration that is wrong.
 */
function mediaDurationMs(data: DirectBuffer): int {
    const total = data.length()
    const moov = findBox(data, 0, total, "moov")
    if (moov < 0) return -1
    const moovEnd = moov + readU32(data, moov).toInt()
    const mvhd = findBox(data, moov + 8, moovEnd < total ? moovEnd : total, "mvhd")
    if (mvhd < 0) return -1
    const version = data.readInt8(mvhd + 8) & 0xFF
    const timescaleOffset = version == 1 ? mvhd + 8 + 20 : mvhd + 8 + 12
    const durationOffset = version == 1 ? mvhd + 8 + 24 : mvhd + 8 + 16
    if (durationOffset + 4 > total) return -1
    const timescale = readU32(data, timescaleOffset)
    const duration = readU32(data, durationOffset)
    if (timescale <= Int.toLong(0) || duration <= Int.toLong(0)) return -1
    const millis = duration * Int.toLong(1000) / timescale
    if (millis <= Int.toLong(0) || millis > Int.toLong(0x7FFFFFFF)) return -1
    return millis.toInt()
}

/**
 * The `p:cBhvr` time node of a media call: the clip's own length when it could
 * be read from the file, and the schema's `indefinite` default when it could
 * not — which is also what a still-unknown length deserves.
 */
function videoBehaviourTimeNode(id: int, durationMs: int): XmlElement {
    const node = new XmlElement("p:cTn").setAttribute("id", `${id}`)
    if (durationMs > 0) {
        node.setAttribute("dur", `${durationMs}`)
    }
    return node.setAttribute("fill", "hold")
}

/**
 * The click-to-play timeline for a slide's videos.
 *
 * PowerPoint 2010 and later write a media node as a `mediacall` preset whose
 * command is `playFrom(0.0)`. The older ECMA-376 `<p:video>` media node is
 * schema-valid — Microsoft's own validator passes it — but PowerPoint's importer
 * does not understand it: it drops the whole `p:timing` block when it repairs
 * the file, which is what makes it offer the repair in the first place. This is
 * the shape PowerPoint writes for an embedded video.
 *
 * `delay="indefinite"` on the outermost node is the whole of "play on click":
 * the media waits for the presenter rather than starting with the slide.
 * `p:tgtEl` addresses the video shape by the same id its `p:cNvPr` carries.
 */
function videoTimingElement(videoCount: int, durations: Array<int>): XmlElement {
    const videos = new XmlElement("p:childTnLst")
    for (let index: int = 0; index < videoCount; index++) {
        // Four timeline ids per video, numbered the way PowerPoint numbers them.
        const base = 3 + index * 4
        const call = new XmlElement("p:par")
            .appendElement(new XmlElement("p:cTn")
                .setAttribute("id", `${base + 2}`)
                .setAttribute("presetID", "1")
                .setAttribute("presetClass", "mediacall")
                .setAttribute("presetSubtype", "0")
                .setAttribute("fill", "hold")
                .setAttribute("nodeType", "clickEffect")
                .appendElement(new XmlElement("p:stCondLst")
                    .appendElement(new XmlElement("p:cond").setAttribute("delay", "0")))
                .appendElement(new XmlElement("p:childTnLst")
                    .appendElement(new XmlElement("p:cmd")
                        .setAttribute("type", "call")
                        .setAttribute("cmd", "playFrom(0.0)")
                        .appendElement(new XmlElement("p:cBhvr")
                            .appendElement(videoBehaviourTimeNode(base + 3,
                                index < durations.length ? durations[index] : -1))
                            .appendElement(new XmlElement("p:tgtEl")
                                .appendElement(new XmlElement("p:spTgt").setAttribute("spid", videoShapeId(index))))))))
        const effect = new XmlElement("p:par")
            .appendElement(new XmlElement("p:cTn")
                .setAttribute("id", `${base + 1}`)
                .setAttribute("fill", "hold")
                .appendElement(new XmlElement("p:stCondLst")
                    .appendElement(new XmlElement("p:cond").setAttribute("delay", "0")))
                .appendElement(new XmlElement("p:childTnLst").appendElement(call)))
        videos.appendElement(new XmlElement("p:par")
            .appendElement(new XmlElement("p:cTn")
                .setAttribute("id", `${base}`)
                .setAttribute("fill", "hold")
                .appendElement(new XmlElement("p:stCondLst")
                    .appendElement(new XmlElement("p:cond").setAttribute("delay", "indefinite")))
                .appendElement(new XmlElement("p:childTnLst").appendElement(effect))))
    }
    const mainSeq = new XmlElement("p:cTn").setAttribute("id", "2").setAttribute("dur", "indefinite").setAttribute("nodeType", "mainSeq")
        .appendElement(videos)
    const seq = new XmlElement("p:seq").setAttribute("concurrent", "1").setAttribute("nextAc", "seek")
        .appendElement(mainSeq)
        .appendElement(new XmlElement("p:prevCondLst")
            .appendElement(new XmlElement("p:cond").setAttribute("evt", "onPrev").setAttribute("delay", "0")
                .appendElement(new XmlElement("p:tgtEl").appendElement(new XmlElement("p:sldTgt")))))
        .appendElement(new XmlElement("p:nextCondLst")
            .appendElement(new XmlElement("p:cond").setAttribute("evt", "onNext").setAttribute("delay", "0")
                .appendElement(new XmlElement("p:tgtEl").appendElement(new XmlElement("p:sldTgt")))))
    return new XmlElement("p:timing")
        .appendElement(new XmlElement("p:tnLst")
            .appendElement(new XmlElement("p:par")
                .appendElement(new XmlElement("p:cTn").setAttribute("id", "1").setAttribute("dur", "indefinite")
                    .setAttribute("restart", "never").setAttribute("nodeType", "tmRoot")
                    .appendElement(new XmlElement("p:childTnLst").appendElement(seq)))))
}

/**
 * Streams a .pptx into a [ByteStream] (e.g. a `FileStream` over the destination
 * path) as slides are added, so a deck is never fully materialized in memory.
 * The caller owns the stream for the writer's whole lifetime and closes it
 * after [PptxWriter.finish]. Each slide's PNG may be closed by the caller as
 * soon as [PptxWriter.addSlide] resolves.
 */
export class PptxWriter {
    private writer: ZipStreamWriter
    private title: string
    private cx: int
    private cy: int
    private transition: SlideTransitionKind
    private slideCount: int = 0
    /** Distinct embedded-media extensions, for the package's content types. */
    private mediaExtensions: Array<string> = []
    /** Slide titles, in order, for `docProps/app.xml`'s TitlesOfParts. */
    private slideTitles: Array<string> = []
    /** Media clips embedded across the deck, for `docProps/app.xml`. */
    private mediaClipCount: int = 0

    constructor(stream: ByteStream, title: string, widthPx: int, heightPx: int, transition: SlideTransitionKind = SlideTransitionKind.None) {
        this.writer = new ZipStreamWriter(stream)
        this.writer.setCentralDirectoryLead(CENTRAL_DIRECTORY_LEAD)
        this.title = title
        this.cx = widthPx * EMU_PER_PX
        this.cy = heightPx * EMU_PER_PX
        this.transition = transition
    }

    /**
     * Writes one slide's part, relationships, and image entry; numbers slides from 1.
     *
     * `media` and `mediaData` together embed a video: the descriptor places the
     * picture, the buffer is the file itself. The caller owns `mediaData` until
     * this resolves — it is written straight through, and under [METHOD_STORE]
     * the writer copies nothing.
     */
    async addSlide(slideTitle: string, png: DirectBuffer, media: Array<SlideMedia> = [],
        mediaData: Array<DirectBuffer> = []): Promise<void> {
        this.slideCount += 1
        const slideNumber = this.slideCount
        this.slideTitles.push(slideTitle)
        this.mediaClipCount += media.length
        // The timeline's per-clip durations are read off the media itself, so
        // the slide part is built after the bytes are in hand.
        const durations: Array<int> = []
        for (let i: int = 0; i < media.length && i < mediaData.length; i++) {
            durations.push(mediaDurationMs(mediaData[i]))
        }
        await this.addText(`ppt/slides/slide${slideNumber}.xml`, document(slideElement(slideTitle, this.cx, this.cy, this.transition, media, durations)))
        await this.addText(`ppt/slides/_rels/slide${slideNumber}.xml.rels`, document(slideRelationships(slideNumber, media)))
        // PNGs are already deflated — store them to skip a wasted compression pass.
        await this.writer.write(new ZipStreamEntry(`ppt/media/image${slideNumber}.png`, png, METHOD_STORE))
        for (let i: int = 0; i < media.length && i < mediaData.length; i++) {
            // An mp4 is compressed already, and `finish()` writes the content
            // types last, so a media part added here is still declared.
            const extension = media[i].extension
            if (extension.length > 0 && !this.mediaExtensions.includes(extension)) {
                this.mediaExtensions.push(extension)
            }
            await this.writer.write(new ZipStreamEntry(`ppt/media/${media[i].fileName}`, mediaData[i], METHOD_STORE))
        }
    }

    /**
     * Emits the metadata parts — generated for however many slides were
     * actually added, so an export that stops early stays consistent — and the
     * ZIP central directory.
     */
    async finish(): Promise<void> {
        await this.addText("[Content_Types].xml", document(contentTypes(this.slideCount, this.mediaExtensions)))
        await this.addText("_rels/.rels", ROOT_RELS)
        await this.addText("docProps/core.xml", document(coreProps(this.title)))
        await this.addText("docProps/app.xml", document(appProps(this.slideCount, this.slideTitles, this.mediaClipCount)))
        await this.addText("ppt/presentation.xml", document(presentationElement(this.cx, this.cy, this.slideCount)))
        await this.addText("ppt/_rels/presentation.xml.rels", document(presentationRelationships(this.slideCount)))
        await this.addText("ppt/presProps.xml", PRES_PROPS)
        await this.addText("ppt/viewProps.xml", VIEW_PROPS)
        await this.addText("ppt/tableStyles.xml", TABLE_STYLES)
        await this.addText("ppt/theme/theme1.xml", THEME)
        await this.addText("ppt/slideMasters/slideMaster1.xml", SLIDE_MASTER)
        await this.addText("ppt/slideMasters/_rels/slideMaster1.xml.rels", SLIDE_MASTER_RELS)
        await this.addText("ppt/slideLayouts/slideLayout1.xml", SLIDE_LAYOUT)
        await this.addText("ppt/slideLayouts/_rels/slideLayout1.xml.rels", SLIDE_LAYOUT_RELS)
        await this.writer.finish()
    }

    private async addText(name: string, text: string): Promise<void> {
        const data = encodeUtf8(text)
        await this.writer.write(new ZipStreamEntry(name, data, METHOD_DEFLATE))
        data.close()
    }
}

function encodeUtf8(text: string): DirectBuffer {
    const buf = new DirectBuffer(text.length * 4)
    const written = encodeStringToDirectBuffer(text, buf)
    buf.shrink(written)
    return buf
}

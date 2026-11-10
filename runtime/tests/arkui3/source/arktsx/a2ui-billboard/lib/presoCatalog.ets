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

// The rest of the preso vocabulary: A2UI components wrapping preso's slide
// scaffolds, dense-report blocks, rich text, tables, diagrams, media and
// animated numbers. Registered alongside the core billboard catalog
// (billboardCatalog.ets) so a slide may compose them freely.
//
// Naming: the A2UI protocol already registers a few of these words (notably
// "Grid"), and a billboard registration replaces the protocol entry in both
// registries - so those go in under a billboard-specific name instead (see
// PRESO_COMPONENT_RENAMES).
//
// Reveal-aware scaffolds (BulletSlide, AgendaSlide, StepsSlide, StatSlide,
// DenseTable, TableSlide) read preso's player cursor for their fragment index;
// their wrappers provide a fully-revealed cursor, so a signage slide shows every
// fragment at once.

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    CustomComponentDescriptor,
    CustomChildrenMode,
    ComponentCommonOptions,
    CustomComponentRegistry,
} from "arktsx.a2ui"
import {
    BillboardAgendaSlide,
    BillboardAgendaSlideOptions,
    BillboardBulletSlide,
    BillboardBulletSlideOptions,
    BillboardCard,
    BillboardCardOptions,
    BillboardCode,
    BillboardCodeOptions,
    BillboardCodeSlide,
    BillboardCodeSlideOptions,
    BillboardCoverSlide,
    BillboardCoverSlideOptions,
    BillboardQuoteSlide,
    BillboardQuoteSlideOptions,
    BillboardSectionDivider,
    BillboardSectionDividerOptions,
    BillboardSlideFrame,
    BillboardSlideFrameOptions,
    BillboardSlideHeader,
    BillboardSlideHeaderOptions,
    BillboardSplitSlide,
    BillboardSplitSlideOptions,
    BillboardStatSlide,
    BillboardStatSlideOptions,
    BillboardStepsSlide,
    BillboardStepsSlideOptions,
} from "./components/presoSlides"
import {
    BillboardCodeColumns,
    BillboardCodeColumnsOptions,
    BillboardCodeWithNotes,
    BillboardCodeWithNotesOptions,
    BillboardDenseArticle,
    BillboardDenseArticleOptions,
    BillboardDenseBody,
    BillboardDenseBodyOptions,
    BillboardDenseColumns,
    BillboardDenseColumnsOptions,
    BillboardDenseFigure,
    BillboardDenseFigureOptions,
    BillboardDenseFlow,
    BillboardDenseFlowOptions,
    BillboardDenseNote,
    BillboardDenseNoteOptions,
    BillboardDenseSection,
    BillboardDenseSectionOptions,
    BillboardDenseTable,
    BillboardDenseTableOptions,
    BillboardDenseText,
    BillboardDenseTextOptions,
    BillboardDenseTitleBar,
    BillboardDenseTitleBarOptions,
    BillboardGrid,
    BillboardGridOptions,
    BillboardMatrixSlide,
    BillboardMatrixSlideOptions,
    BillboardReportSlide,
    BillboardReportSlideOptions,
    BillboardStatChip,
    BillboardStatChipOptions,
    BillboardTextGrid,
    BillboardTextGridOptions,
} from "./components/presoDense"
import {
    BillboardCountUp,
    BillboardCountUpOptions,
    BillboardDiagramFigure,
    BillboardDiagramFigureOptions,
    BillboardDiagramSlide,
    BillboardDiagramSlideOptions,
    BillboardLegendRow,
    BillboardLegendRowOptions,
    BillboardNodeTile,
    BillboardNodeTileOptions,
    BillboardRichRuns,
    BillboardRichRunsOptions,
    BillboardRichText,
    BillboardRichTextOptions,
    BillboardSlideFigure,
    BillboardSlideFigureOptions,
    BillboardTable,
    BillboardTableOptions,
    BillboardTableSlide,
    BillboardTableSlideOptions,
    BillboardTransformSlide,
    BillboardTransformSlideOptions,
} from "./components/presoBlocks"

/** Preso primitive -> the billboard name it registers under, where the two differ. */
export const PRESO_COMPONENT_RENAMES: Map<string, string> = new Map<string, string>([["Grid", "DenseGrid"]])

/** Component names this module registers. */
export const PRESO_COMPONENT_NAMES: string[] = [
    "AgendaSlide",
    "BulletSlide",
    "Card",
    "Code",
    "CodeColumns",
    "CodeSlide",
    "CodeWithNotes",
    "CountUp",
    "CoverSlide",
    "DenseArticle",
    "DenseBody",
    "DenseColumns",
    "DenseFigure",
    "DenseFlow",
    "DenseNote",
    "DenseSection",
    "DenseTable",
    "DenseText",
    "DenseTitleBar",
    "DiagramFigure",
    "DiagramSlide",
    "DenseGrid",
    "LegendRow",
    "MatrixSlide",
    "NodeTile",
    "QuoteSlide",
    "ReportSlide",
    "RichRuns",
    "RichText",
    "SectionDivider",
    "SlideFigure",
    "SlideFrame",
    "SlideHeader",
    "SplitSlide",
    "StatChip",
    "StatSlide",
    "StepsSlide",
    "Table",
    "TableSlide",
    "TextGrid",
    "TransformSlide",
]

/** Register every preso-vocabulary component into one registry. */
export function registerPresoComponents(registry: CustomComponentRegistry): void {
    registry.register(new CustomComponentDescriptor("AgendaSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardAgendaSlide(props as BillboardAgendaSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardAgendaSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("BulletSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardBulletSlide(props as BillboardBulletSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardBulletSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("Card", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardCard(props as BillboardCardOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCardOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("Code", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardCode(props as BillboardCodeOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCodeOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("CodeColumns", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardCodeColumns(props as BillboardCodeColumnsOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCodeColumnsOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("CodeSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardCodeSlide(props as BillboardCodeSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCodeSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("CodeWithNotes", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardCodeWithNotes(props as BillboardCodeWithNotesOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCodeWithNotesOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("CountUp", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardCountUp(props as BillboardCountUpOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCountUpOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("CoverSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardCoverSlide(props as BillboardCoverSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardCoverSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseArticle", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDenseArticle(props as BillboardDenseArticleOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseArticleOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseBody", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardDenseBody(props as BillboardDenseBodyOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseBodyOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseColumns", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardDenseColumns(props as BillboardDenseColumnsOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseColumnsOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseFigure", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardDenseFigure(props as BillboardDenseFigureOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseFigureOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseFlow", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDenseFlow(props as BillboardDenseFlowOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseFlowOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseNote", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDenseNote(props as BillboardDenseNoteOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseNoteOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseSection", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardDenseSection(props as BillboardDenseSectionOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseSectionOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseTable", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDenseTable(props as BillboardDenseTableOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseTableOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseText", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDenseText(props as BillboardDenseTextOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseTextOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseTitleBar", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDenseTitleBar(props as BillboardDenseTitleBarOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDenseTitleBarOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DiagramFigure", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDiagramFigure(props as BillboardDiagramFigureOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDiagramFigureOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DiagramSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardDiagramSlide(props as BillboardDiagramSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardDiagramSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("DenseGrid", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardGrid(props as BillboardGridOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardGridOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("LegendRow", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardLegendRow(props as BillboardLegendRowOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardLegendRowOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("MatrixSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardMatrixSlide(props as BillboardMatrixSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardMatrixSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("NodeTile", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardNodeTile(props as BillboardNodeTileOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardNodeTileOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("QuoteSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardQuoteSlide(props as BillboardQuoteSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardQuoteSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("ReportSlide", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardReportSlide(props as BillboardReportSlideOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardReportSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("RichRuns", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardRichRuns(props as BillboardRichRunsOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardRichRunsOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("RichText", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardRichText(props as BillboardRichTextOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardRichTextOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("SectionDivider", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardSectionDivider(props as BillboardSectionDividerOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSectionDividerOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("SlideFigure", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardSlideFigure(props as BillboardSlideFigureOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSlideFigureOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("SlideFrame", CustomChildrenMode.AllowTemplate,
        @memo (props: ComponentCommonOptions, @memo content?: () => void): void => {
            BillboardSlideFrame(props as BillboardSlideFrameOptions, content)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSlideFrameOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("SlideHeader", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardSlideHeader(props as BillboardSlideHeaderOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSlideHeaderOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("SplitSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardSplitSlide(props as BillboardSplitSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardSplitSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("StatChip", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardStatChip(props as BillboardStatChipOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardStatChipOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("StatSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardStatSlide(props as BillboardStatSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardStatSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("StepsSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardStepsSlide(props as BillboardStepsSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardStepsSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("Table", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardTable(props as BillboardTableOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardTableOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("TableSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardTableSlide(props as BillboardTableSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardTableSlideOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("TextGrid", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardTextGrid(props as BillboardTextGridOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardTextGridOptions.fromJSON(json)))
    registry.register(new CustomComponentDescriptor("TransformSlide", CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            BillboardTransformSlide(props as BillboardTransformSlideOptions)
        },
        (json: jsonx.JsonElement): ComponentCommonOptions | undefined => BillboardTransformSlideOptions.fromJSON(json)))
}

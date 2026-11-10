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

/**
 * L0 aesthetics measurement — shared types.
 *
 * The estimator is a two-stage pipeline: a walker turns a laid-out component
 * tree (or an a2ui intent tree) into plain [MeasuredBox] records, and pure
 * metric functions in metrics.ets turn those records into per-axis scores and
 * violation records. Every violation carries an LLM-actionable directive
 * (see docs/second-brain/20_UI_Framework/A2UI_Aesthetics_Scorecard.md).
 */

/** Severity of a single violation. GATE-level rules must block/regenerate. */
export enum AestheticSeverity {
    INFO = 0,
    WARN = 1,
    GATE = 2
}

/** Measurement axes — one score each, 0..1, or unassessed (-1).
 *  ALIGNMENT..CHURN come from tree/token geometry (L0); COLOR is measured from
 *  pixels (L1); HIERARCHY/AFFORDANCE/FIT are rubric axes judged by the vision
 *  model (L3), quantified as pass fractions of verifiable checks.
 */
export enum AestheticAxis {
    ALIGNMENT = 0,
    SPACING = 1,
    CONTRAST = 2,
    BALANCE = 3,
    DENSITY = 4,
    TYPOGRAPHY = 5,
    CONSISTENCY = 6,
    CHURN = 7,
    COLOR = 8,
    HIERARCHY = 9,
    AFFORDANCE = 10,
    FIT = 11,
    SYMMETRY = 12
}

/** Axis name for JSON output. If-chain on purpose: switch on aliased enums mis-compiles. */
export function axisName(axis: AestheticAxis): string {
    if (axis === AestheticAxis.ALIGNMENT) return "alignment"
    if (axis === AestheticAxis.SPACING) return "spacing"
    if (axis === AestheticAxis.CONTRAST) return "contrast"
    if (axis === AestheticAxis.BALANCE) return "balance"
    if (axis === AestheticAxis.DENSITY) return "density"
    if (axis === AestheticAxis.TYPOGRAPHY) return "typography"
    if (axis === AestheticAxis.CONSISTENCY) return "consistency"
    if (axis === AestheticAxis.CHURN) return "churn"
    if (axis === AestheticAxis.COLOR) return "color"
    if (axis === AestheticAxis.HIERARCHY) return "hierarchy"
    if (axis === AestheticAxis.AFFORDANCE) return "affordance"
    if (axis === AestheticAxis.FIT) return "fit"
    if (axis === AestheticAxis.SYMMETRY) return "symmetry"
    return "unknown"
}

const ALL_AXES: AestheticAxis[] = [
    AestheticAxis.ALIGNMENT,
    AestheticAxis.SPACING,
    AestheticAxis.CONTRAST,
    AestheticAxis.BALANCE,
    AestheticAxis.DENSITY,
    AestheticAxis.TYPOGRAPHY,
    AestheticAxis.CONSISTENCY,
    AestheticAxis.CHURN,
    AestheticAxis.COLOR,
    AestheticAxis.HIERARCHY,
    AestheticAxis.AFFORDANCE,
    AestheticAxis.FIT,
    AestheticAxis.SYMMETRY
]

/** Parse an axis name as emitted by axisName(); throws on unknown input. */
export function parseAestheticAxis(name: string): AestheticAxis {
    for (let i = 0; i < ALL_AXES.length; i++) {
        if (axisName(ALL_AXES[i]) === name) return ALL_AXES[i]
    }
    throw new Error(`unknown aesthetic axis: '${name}'`)
}

/** Every axis, in enum order — the single source for serializers. */
export function allAxes(): AestheticAxis[] {
    return ALL_AXES
}

export function severityName(severity: AestheticSeverity): string {
    if (severity === AestheticSeverity.INFO) return "info"
    if (severity === AestheticSeverity.WARN) return "warn"
    return "gate"
}

/**
 * A laid-out element reduced to what the metrics need: geometry, a stable id,
 * text-ness, and a precomputed contrast ratio (text color vs nearest opaque
 * ancestor background; 0 when either side is unresolvable).
 * `path` is the slash-joined ancestor chain used for sibling/ancestor tests.
 */
export class MeasuredBox {
    readonly id: string
    readonly kind: string
    readonly path: string
    readonly parentPath: string
    readonly x: double
    readonly y: double
    readonly width: double
    readonly height: double
    readonly visible: boolean
    readonly hasText: boolean
    readonly text: string
    /** Semantic label (ComponentInfo name, or the text content for text nodes); "" when none. */
    readonly label: string
    readonly foreground: string
    readonly background: string
    readonly contrast: double

    constructor(
        id: string,
        kind: string,
        path: string,
        parentPath: string,
        x: double,
        y: double,
        width: double,
        height: double,
        visible: boolean,
        hasText: boolean,
        text: string,
        label: string,
        foreground: string,
        background: string,
        contrast: double
    ) {
        this.id = id
        this.kind = kind
        this.path = path
        this.parentPath = parentPath
        this.x = x
        this.y = y
        this.width = width
        this.height = height
        this.visible = visible
        this.hasText = hasText
        this.text = text
        this.label = label
        this.foreground = foreground
        this.background = background
        this.contrast = contrast
    }

    right(): double {
        return this.x + this.width
    }

    bottom(): double {
        return this.y + this.height
    }

    centerX(): double {
        return this.x + this.width / 2
    }

    centerY(): double {
        return this.y + this.height / 2
    }

    area(): double {
        return this.width * this.height
    }
}

/**
 * A mechanically applicable fix, stated as a *logical* a2ui JSON edit: set
 * `field` to `value` on the jsonx component whose id is `targetId`. The
 * estimator only states intent — consumers must verify the edit is valid for
 * the case's own catalog before offering it (`itemMargin` requires an
 * extended-catalog Row/Column, `fontColor` an extended-catalog Text; the
 * basic catalog defines neither field).
 */
export class AestheticFix {
    readonly targetId: string
    readonly field: string
    readonly value: string

    constructor(targetId: string, field: string, value: string) {
        this.targetId = targetId
        this.field = field
        this.value = value
    }
}

/** One finding: what rule fired, on which element, and what to do about it. */
export class AestheticViolation {
    readonly componentId: string
    readonly axis: AestheticAxis
    readonly severity: AestheticSeverity
    readonly rule: string
    readonly observed: string
    readonly expected: string
    readonly directive: string
    /** Present only when the rule can state a mechanical fix as a logical
     *  a2ui edit; undefined means the directive is for a human/LLM only. */
    readonly fix: AestheticFix | undefined
    /** Which assessment layer produced this finding: l0 (tree geometry),
     *  l1 (pixel heuristics), l2b (YOLO touch-target model), analyzer
     *  (external SPbU service), l3 (vision judge). Defaults to "l0" — the
     *  metric pass — so existing constructors stay source-compatible. */
    readonly source: string

    constructor(
        componentId: string,
        axis: AestheticAxis,
        severity: AestheticSeverity,
        rule: string,
        observed: string,
        expected: string,
        directive: string,
        fix?: AestheticFix,
        source: string = "l0"
    ) {
        this.componentId = componentId
        this.axis = axis
        this.severity = severity
        this.rule = rule
        this.observed = observed
        this.expected = expected
        this.directive = directive
        this.fix = fix
        this.source = source
    }
}

/** Healthy bands from the scorecard; single source of truth for all layers. */
export class AestheticThresholds {
    static readonly ALIGNMENT_MIN: double = 0.85
    static readonly ALIGN_TOLERANCE_PX: double = 1.0
    static readonly SPACING_MIN: double = 0.9
    static readonly SPACING_OFFGRID_DIRECTIVE_PX: double = 1.0
    static readonly CONTRAST_BODY_MIN: double = 4.5
    static readonly CONTRAST_LARGE_MIN: double = 3.0
    static readonly CONTRAST_GATE_MIN: double = 3.0
    static readonly BALANCE_MIN: double = 0.8
    static readonly SYMMETRY_MIN: double = 0.7
    static readonly SYMMETRY_TOLERANCE_PX: double = 4.0
    static readonly DENSITY_LOW: double = 0.15
    static readonly DENSITY_HIGH: double = 0.45
    // "Truly empty" is ~0% ink; a sparse-but-real screen (a title on a dark
    // slide, ~0.5–2% ink) must not trip the gate. The old 2% threshold flagged
    // every dark preso slide as empty.
    static readonly DENSITY_EMPTY_GATE: double = 0.002
    static readonly OVERLAP_MIN_AREA_PX: double = 4.0
    // A text child extending more than this far past its parent's box is a
    // clipped/overflowing layout bug (the container measured 0/too small).
    static readonly OVERFLOW_TOLERANCE_PX: double = 2.0
    static readonly OVERRIDE_RATE_MAX: double = 0.3
    static readonly CHURN_MAX: int = 3
    // L1 pixel-layer bands (see pixel-metrics.ets); profiles may widen them.
    static readonly DEAD_SPACE_MAX_STEPS: double = 2.0
    static readonly EDGE_CLUSTER_TOLERANCE_PX: double = 2.0
    static readonly MARGIN_REGULARITY_MIN: double = 0.8
    static readonly DEFAULT_SATURATION_MAX: double = 0.65

    /** a2ui theme-v1 spacing tokens (resources/theme-v1-default.json); pass others explicitly. */
    static readonly DEFAULT_SPACING_STEPS: double[] = [4, 8, 12, 16, 24, 32]
}

/**
 * Aggregate result for one screen. Scores map axisName() -> 0..1, or -1 when
 * the axis had nothing to measure on this screen. Intentionally a class with a
 * plain-object toJSON path (see report.ets) matching ComponentHierarchyDumper.
 */
export class AestheticsReport {
    readonly screenId: string
    readonly scores: Map<string, double>
    readonly stats: Map<string, int>
    readonly violations: AestheticViolation[]
    /**
     * Measured boxes the report was computed from, when the caller kept them
     * (assessScreen/collectCaseScope). Optional: dump-based and synthetic
     * reports omit it. Consumed by the deep-assessment path — the renderer's
     * report message carries them so external evaluators (aesthetic proxy)
     * can run model layers against the same component geometry.
     */
    readonly boxes: MeasuredBox[] | undefined

    constructor(screenId: string, scores: Map<string, double>, stats: Map<string, int>, violations: AestheticViolation[], boxes?: MeasuredBox[]) {
        this.screenId = screenId
        this.scores = scores
        this.stats = stats
        this.violations = violations
        this.boxes = boxes
    }

    scoreFor(axis: AestheticAxis): double {
        const value = this.scores.get(axisName(axis))
        if (value === undefined) {
            return -1
        }
        return value
    }
}

/**
 * One YOLOv8 UI-element detection as surfaced in the judgement — the
 * object inventory the SPbU service reports (class, bbox, compliance) plus
 * the matched a2ui component when the deep-assessment geometry is present.
 */
export class UiDetection {
    /** Class name (UI_CLASSES entry). */
    readonly cls: string
    readonly confidence: double
    readonly x1: double
    readonly y1: double
    readonly x2: double
    readonly y2: double
    /** True for SPbU touch-target classes (buttons, inputs, controls). */
    readonly interactive: boolean
    /** Detection area as % of the screen (coverage). */
    readonly coverage: double
    /** Interactive only: meets the SPbU device threshold for its class. */
    readonly touchCompliant: boolean
    /** Interactive only: px of padding per side to reach the threshold. */
    readonly padNeeded: int
    /** Matched a2ui component id from the supplied geometry; "" unmatched. */
    readonly matchedComponentId: string

    constructor(
        cls: string,
        confidence: double,
        x1: double, y1: double, x2: double, y2: double,
        interactive: boolean,
        coverage: double,
        touchCompliant: boolean,
        padNeeded: int,
        matchedComponentId: string
    ) {
        this.cls = cls
        this.confidence = confidence
        this.x1 = x1
        this.y1 = y1
        this.x2 = x2
        this.y2 = y2
        this.interactive = interactive
        this.coverage = coverage
        this.touchCompliant = touchCompliant
        this.padNeeded = padNeeded
        this.matchedComponentId = matchedComponentId
    }
}

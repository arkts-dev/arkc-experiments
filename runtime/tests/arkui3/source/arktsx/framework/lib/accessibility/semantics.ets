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

/** Leaf data types for accessibility semantics — imported by SemanticDrawer and grasp. */

// ---- Role constants (open set, string-based like ARIA + OHOS API) ---------

/** Well-known a11y roles. Open set — pass any custom string for custom widgets. */
export class Role {
    /** Decorative — excluded from a11y tree */
    static readonly NONE: string = ""
    /** Tappable action */
    static readonly BUTTON: string = "button"
    /** Meaningful image (not decorative) */
    static readonly IMAGE: string = "image"
    /** Static text block */
    static readonly TEXT: string = "text"
    /** Editable text input */
    static readonly TEXT_FIELD: string = "textinput"
    /** Checkbox — toggleable checked/unchecked */
    static readonly CHECKBOX: string = "checkbox"
    /** Switch — toggleable on/off */
    static readonly SWITCH: string = "togglebutton"
    /** Radio button — selectable in group */
    static readonly RADIO_BUTTON: string = "radiobutton"
    /** Tab in a tab bar */
    static readonly TAB: string = "tab"
    /** Container for tabs */
    static readonly TAB_GROUP: string = "tabgroup"
    /** Content area for selected tab */
    static readonly TAB_PANEL: string = "tabpanel"
    /** Hyperlink */
    static readonly LINK: string = "hyperlink"
    /** Scrollable list */
    static readonly LIST: string = "list"
    /** Item in a list */
    static readonly LIST_ITEM: string = "listitem"
    /** Adjustable range slider */
    static readonly SLIDER: string = "slider"
    /** Progress indicator */
    static readonly PROGRESS_BAR: string = "progressbar"
    /** Section heading */
    static readonly HEADER: string = "heading"
    /** Modal dialog/overlay */
    static readonly DIALOG: string = "dialog"
    /** Alert / notification */
    static readonly ALERT: string = "alert"
    /** Search field */
    static readonly SEARCH: string = "search"
    /** Popup menu */
    static readonly MENU: string = "menu"
    /** Item in a menu */
    static readonly MENU_ITEM: string = "menuitem"
    /** Logical grouping */
    static readonly GROUP: string = "group"
    /** Dropdown / combo box */
    static readonly DROPDOWN: string = "dropdown"
    /** Expandable / collapsible section */
    static readonly DISCLOSURE: string = "disclosure"
    /** Chip / tag */
    static readonly CHIP: string = "chip"
    /** Carousel / horizontal pager */
    static readonly PAGER: string = "pager"
    /** Toolbar / action bar */
    static readonly TOOLBAR: string = "toolbar"
    /** Visual divider */
    static readonly SEPARATOR: string = "separator"
    /** Star / rating control */
    static readonly RATING: string = "rating"
    /** Scrollbar (surfaced in grasp hierarchy dumps for inspection) */
    static readonly SCROLL_BAR: string = "scrollbar"
}

// ---- Action types ---------------------------------------------------------

export enum ActionType {
    Click = 0,
    LongClick = 1,
    ScrollUp = 2,
    ScrollDown = 3,
    ScrollLeft = 4,
    ScrollRight = 5,
    SetText = 6,
    SetSelection = 7,
    Expand = 8,
    Collapse = 9,
    Dismiss = 10,
    Cut = 11,
    Copy = 12,
    Paste = 13,
    ScrollToPosition = 14,
    Increment = 15,
    Decrement = 16,
    PageUp = 17,
    PageDown = 18,
    SetProgress = 19,
    Custom = 20,
}

// ---- Text direction -------------------------------------------------------

export enum TextDirection {
    LTR = 0,
    RTL = 1,
    Auto = 2,
}

// ---- Selection mode (for collection info) ---------------------------------

export enum SelectionMode {
    None = 0,
    Single = 1,
    Multiple = 2,
}

// ---- Collection info (for lists/grids) ------------------------------------

export interface CollectionInfo {
    rowCount: int
    columnCount: int
    selectionMode: SelectionMode
    isHierarchical: boolean
}

export interface CollectionItemInfo {
    rowIndex: int
    columnIndex: int
    rowSpan: int
    columnSpan: int
    isHeading: boolean
    isSelected: boolean
}

// ---- Semantic action ------------------------------------------------------

export interface SemanticAction {
    readonly label: string
    readonly actionType: ActionType
    /**
     * Optional handler for this action.
     * When undefined (e.g. auto-derived Click), dispatch falls through
     * to AccessibilityBridge.onDispatchClick which synthesizes a pointer
     * event at the node's center coordinates.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly handler?: () => void
}

// ---- Semantic configuration (what developers declare via semantics()) -----

export interface SemanticConfig {
    name: string
    hint: string
    // @SuppressWarnings("optional-interface-property")
    role?: string  // undefined → auto-derive; "" → hidden(); non-empty → explicit
    /** Stable automation id, surfaced in hierarchy dumps. Not a11y data. */
    // @SuppressWarnings("optional-interface-property")
    testId?: string
    value: string
    actions: SemanticAction[]
    isEnabled: boolean
    isRequired: boolean
    isInvalid: boolean
    errorMessage: string
    textDirection: TextDirection
    headingLevel: int
    properties: Map<string, string>
}

// ---- Semantic node data (resolved output from SemanticDrawer) ------------

export interface SemanticBounds {
    x: float
    y: float
    width: float
    height: float
}

/**
 * Resolved semantic data for a single node.
 * Produced by SemanticDrawer.collectSemantics() — not stored in the tree.
 */
export interface SemanticNodeData {
    readonly nodeId: long
    readonly role: string          // ROLE_* constant or custom string
    readonly testId: string        // stable automation id ("" when unset)
    readonly label: string
    readonly value: string
    readonly hint: string
    readonly errorMessage: string
    readonly isEnabled: boolean
    readonly isRequired: boolean
    readonly isInvalid: boolean
    readonly isChecked: boolean
    readonly textDirection: int
    // @SuppressWarnings("optional-interface-property")
    readonly collectionInfo?: CollectionInfo
    // @SuppressWarnings("optional-interface-property")
    readonly collectionItemInfo?: CollectionItemInfo
    readonly bounds: SemanticBounds
    readonly actions: SemanticAction[]
    readonly headingLevel: int
    /**
     * One-line layout problem summaries from layout validation (bounds fit,
     * text fit). Debug/grasp diagnostics — NOT serialized to the native a11y
     * tree. Text-fit problems are available only in debug builds.
     */
    // @SuppressWarnings("optional-interface-property")
    readonly layoutErrors?: string[]
    childrenIds: long[]
    virtualChildCount: long
    /** Extension metadata. NOT serialized to JSON — do not store secrets or PII here. */
    readonly properties: Map<string, string>
}

// ---- Semantics builder ----------------------------------------------------

/** Fluent builder for semantic properties. Called inside @memo; build() output wired via UseSemantics(). */
export class SemanticsBuilder {
    private _label: string = ""
    private _role?: string = undefined  // undefined → auto-derive in drawer
    private _testId: string = ""
    private _value: string = ""
    private _hint: string = ""
    private _errorMessage: string = ""
    private _isEnabled: boolean = true
    private _isRequired: boolean = false
    private _isInvalid: boolean = false
    private _textDirection: TextDirection = TextDirection.Auto
    private _headingLevel: int = 0
    private _actions: SemanticAction[] = []
    private _properties: Map<string, string> = new Map<string, string>()

    contentDescription(text: string): SemanticsBuilder {
        this._label = text
        return this
    }

    role(r: string): SemanticsBuilder {
        this._role = r
        return this
    }

    testId(id: string): SemanticsBuilder {
        this._testId = id
        return this
    }

    stateDescription(text: string): SemanticsBuilder {
        this._value = text
        return this
    }

    value(text: string): SemanticsBuilder {
        this._value = text
        return this
    }

    hint(text: string): SemanticsBuilder {
        this._hint = text
        return this
    }

    hidden(): SemanticsBuilder {
        this._role = Role.NONE
        return this
    }

    // ---- State properties ----

    toggleState(checked: boolean): SemanticsBuilder {
        if (this._role === undefined) this._role = Role.SWITCH
        this._value = checked ? "1" : "0"
        return this
    }

    selected(selected: boolean): SemanticsBuilder {
        this._value = selected ? "selected" : ""
        return this
    }

    editable(): SemanticsBuilder {
        if (this._role === undefined) this._role = Role.TEXT_FIELD
        return this
    }

    focused(_focused: boolean): SemanticsBuilder {
        this._properties.set("focused", _focused ? "true" : "false")
        return this
    }

    heading(level: int): SemanticsBuilder {
        this._role = Role.HEADER
        this._headingLevel = level
        return this
    }

    // ---- Error & validation ----

    error(message: string): SemanticsBuilder {
        this._errorMessage = message
        this._isInvalid = message.length > 0
        return this
    }

    disabled(): SemanticsBuilder {
        this._isEnabled = false
        return this
    }

    required(): SemanticsBuilder {
        this._isRequired = true
        return this
    }

    // ---- Actions ----

    onClick(label: string, handler: () => void): SemanticsBuilder {
        this._actions.push({ label, actionType: ActionType.Click, handler })
        return this
    }

    onLongClick(label: string, handler: () => void): SemanticsBuilder {
        this._actions.push({ label, actionType: ActionType.LongClick, handler })
        return this
    }

    onScrollUp(label: string, handler: () => void): SemanticsBuilder {
        this._actions.push({ label, actionType: ActionType.ScrollUp, handler })
        return this
    }

    onScrollDown(label: string, handler: () => void): SemanticsBuilder {
        this._actions.push({ label, actionType: ActionType.ScrollDown, handler })
        return this
    }

    customAction(label: string, handler: () => void): SemanticsBuilder {
        this._actions.push({ label, actionType: ActionType.Custom, handler })
        return this
    }

    // ---- Collection info ----

    collectionInfo(rowCount: int, columnCount: int, selectionMode: SelectionMode, isHierarchical: boolean): SemanticsBuilder {
        this._properties.set("rowCount", rowCount.toString())
        this._properties.set("columnCount", columnCount.toString())
        this._properties.set("selectionMode", selectionMode.toString())
        this._properties.set("isHierarchical", isHierarchical ? "true" : "false")
        return this
    }

    collectionItemInfo(rowIndex: int, columnIndex: int, rowSpan: int, columnSpan: int,
                      isHeading: boolean, isSelected: boolean): SemanticsBuilder {
        this._properties.set("rowIndex", rowIndex.toString())
        this._properties.set("columnIndex", columnIndex.toString())
        this._properties.set("rowSpan", rowSpan.toString())
        this._properties.set("columnSpan", columnSpan.toString())
        this._properties.set("isHeading", isHeading ? "true" : "false")
        this._properties.set("isSelected", isSelected ? "true" : "false")
        return this
    }

    textDirection(dir: TextDirection): SemanticsBuilder {
        this._textDirection = dir
        return this
    }

    // ---- Build ------------------------------------------------------------

    build(): SemanticConfig {
        return {
            name: this._label,
            hint: this._hint,
            role: this._role,
            testId: this._testId.length > 0 ? this._testId : undefined,
            value: this._value,
            actions: this._actions,
            isEnabled: this._isEnabled,
            isRequired: this._isRequired,
            isInvalid: this._isInvalid,
            errorMessage: this._errorMessage,
            textDirection: this._textDirection,
            headingLevel: this._headingLevel,
            properties: this._properties,
        }
    }
}

// ---- Top-level entry point ------------------------------------------------

export function semantics(): SemanticsBuilder {
    return new SemanticsBuilder()
}

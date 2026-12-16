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

import { memo } from 'arkui.incremental.runtime.annotations'
import { UseStyle } from "arktsx.ui"

/**
 * ComponentInfo.properties payload that carries the jsonx component id onto
 * the framework node, so the aesthetics walker (and any tree dump that keeps
 * properties) can cite elements by the id the generator knows.
 */
export function a2uiIdProps(id: string): Map<string, string> {
    const props = new Map<string, string>()
    props.set("a2uiId", id)
    return props
}

/** Accessibility attributes for assistive technologies */
export interface AccessibilityAttributes {
    /** Optional: Short label for assistive technologies */
    // @SuppressWarnings("optional-interface-property")
    label?: DynamicString
    /** Optional: Additional description for assistive technologies */
    // @SuppressWarnings("optional-interface-property")
    description?: DynamicString
}

/** Base class for all component common properties */
export class ComponentCommonOptions {
    /** Required: Unique component identifier */
    id: string
    /** Optional: Accessibility attributes */
    accessibility?: AccessibilityAttributes
    /** Original JSON element — set by the parser for custom field access */
    rawJson?: jsonx.JsonElement

    constructor() {
        this.id = ""
    }

    constructor(id: string) {
        this.id = id
    }

    /** Parse common properties from JSON element */
    static fromJSON(jsonElement: jsonx.JsonElement): ComponentCommonOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Extract required id field - must be string
        const idElem = jsonElement.tryGetElement("id")
        if (idElem === undefined || idElem.jsonType !== jsonx.JsonType.JsonString) {
            return undefined
        }
        const id = idElem.asString()

        const result = new ComponentCommonOptions(id)

        // Parse optional accessibility field
        const accessibilityElem = jsonElement.tryGetElement("accessibility")
        if (accessibilityElem !== undefined && accessibilityElem.jsonType === jsonx.JsonType.JsonObject) {
            const accessibility: AccessibilityAttributes = {}

            // Parse optional label field (DynamicString)
            const labelElem = accessibilityElem.tryGetElement("label")
            if (labelElem !== undefined) {
                const label = DynamicParser.parseDynamicString(labelElem)
                if (label !== undefined) {
                    accessibility.label = label
                }
            }

            // Parse optional description field (DynamicString)
            const descriptionElem = accessibilityElem.tryGetElement("description")
            if (descriptionElem !== undefined) {
                const description = DynamicParser.parseDynamicString(descriptionElem)
                if (description !== undefined) {
                    accessibility.description = description
                }
            }

            result.accessibility = accessibility
        }

        return result
    }

    /** Convert ComponentCommonOptions to JSON element */
    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement("id", jsonx.JsonElement.createString(this.id))

        // Serialize accessibility if present
        if (this.accessibility !== undefined) {
            const acc = this.accessibility!
            const accObj = new jsonx.JsonElement()
            if (acc.label !== undefined) {
                accObj.setElement("label", DynamicParser.serializeDynamicValue(acc.label!))
            }
            if (acc.description !== undefined) {
                accObj.setElement("description", DynamicParser.serializeDynamicValue(acc.description!))
            }
            // Only add accessibility object if it has properties
            if (accObj.jsonType === jsonx.JsonType.JsonObject) {
                obj.setElement("accessibility", accObj)
            }
        }

        return obj
    }
}

/** Extended class for catalog components with weight property */
export class CatalogComponentCommonOptions extends ComponentCommonOptions {
    /** Optional: Relative weight within Row or Column (similar to CSS flex-grow) */
    weight?: number
    /** Optional: Grid columns the component joins inside an AdaptiveGrid (integer >= 1) */
    columnSpan?: number
    /** Optional: Grid rows the component joins inside an AdaptiveGrid (integer >= 1) */
    rowSpan?: number

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    /** Parse catalog common properties from JSON element (including parent properties) */
    static fromJSON(jsonElement: jsonx.JsonElement): CatalogComponentCommonOptions | undefined {
        // Parse base common properties
        const baseOptions = ComponentCommonOptions.fromJSON(jsonElement)
        if (baseOptions === undefined) {
            return undefined
        }

        const result = new CatalogComponentCommonOptions(baseOptions.id)
        result.accessibility = baseOptions.accessibility
        result.rawJson = jsonElement

        // Parse optional weight field
        const weightElem = jsonElement.tryGetElement("weight")
        if (weightElem !== undefined && weightElem.jsonType === jsonx.JsonType.JsonNumber) {
            result.weight = weightElem.asDouble()
        }

        // Spans: keep only integers >= 1 — the framework GridItem setters throw
        // on anything else, and the AdaptiveGrid wrap defaults absent spans to 1.
        const columnSpanElem = jsonElement.tryGetElement("columnSpan")
        if (columnSpanElem !== undefined && columnSpanElem.jsonType === jsonx.JsonType.JsonNumber) {
            const value = columnSpanElem.asDouble()
            if (Number.isInteger(value) && value >= 1) {
                result.columnSpan = value
            }
        }

        const rowSpanElem = jsonElement.tryGetElement("rowSpan")
        if (rowSpanElem !== undefined && rowSpanElem.jsonType === jsonx.JsonType.JsonNumber) {
            const value = rowSpanElem.asDouble()
            if (Number.isInteger(value) && value >= 1) {
                result.rowSpan = value
            }
        }

        return result
    }

    /** Convert CatalogComponentCommonOptions to JSON element */
    toJson(): jsonx.JsonElement {
        const obj = super.toJson()
        if (this.weight !== undefined) {
            obj.setElement("weight", jsonx.JsonElement.createDouble(this.weight!))
        }
        if (this.columnSpan !== undefined) {
            obj.setElement("columnSpan", jsonx.JsonElement.createDouble(this.columnSpan!))
        }
        if (this.rowSpan !== undefined) {
            obj.setElement("rowSpan", jsonx.JsonElement.createDouble(this.rowSpan!))
        }
        return obj
    }

    /**
     * Called by attachComponent when a child is streamed to this parent.
     * Overridden by TabsOptions / SwiperOptions to push into their
     * slides / tabs arrays instead of the generic children list.
     */
    pushStreamedChild(_childId: string): void {
        // Default: no-op — most components use the generic children array.
    }

    /**
     * Create a shallow copy of these options so @memo detects mutations.
     * Override in subclasses that support pushStreamedChild (SwiperOptions, TabsOptions).
     * Base implementation returns `this` — no cloning needed for immutable options.
     */
    clone(): CatalogComponentCommonOptions {
        return this
    }
}

/** Data binding path to a value in the data model */
export class DataBinding {
    /** JSON Pointer path to a value in the data model */
    path: string

    constructor(path: string) {
        this.path = path
    }

    /** Parse DataBinding from JSON element */
    static fromJSON(jsonElement: jsonx.JsonElement): DataBinding | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        const pathElem = jsonElement.tryGetElement("path")
        if (pathElem === undefined || pathElem.jsonType !== jsonx.JsonType.JsonString) {
            return undefined
        }

        return new DataBinding(pathElem.asString())
    }

    /** Convert DataBinding to JSON element */
    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        return obj
    }

    toString(): string {
        return `DataBinding(${this.path})`
    }
}

/**
 * Expression — represents a {{ }} expression string.
 * Parsed from strings matching the ^{{[\s\S]*}}$ pattern.
 * The expression is the content between {{ and }} (inclusive).
 */
export class Expression {
    /** The full expression string including {{ }} delimiters */
    fullExpression: string
    /** The expression content inside the delimiters (stripped) */
    content: string

    constructor(fullExpression: string, content: string) {
        this.fullExpression = fullExpression
        this.content = content
    }

    /** Check if a string value looks like a {{ }} expression */
    static isExpression(value: string): boolean {
        const trimmed = value.trim()
        return trimmed.startsWith("{{") && trimmed.endsWith("}}") && trimmed.length >= 4
    }

    /** Parse a {{ }} expression from a string value. Returns Expression or undefined. */
    static parse(value: string): Expression | undefined {
        if (!Expression.isExpression(value)) return undefined
        const trimmed = value.trim()
        // Extract {{ content }}
        const content = trimmed.substring(2, trimmed.length - 2).trim()
        if (content.length === 0) return undefined
        return new Expression(trimmed, content)
    }

    toJson(): jsonx.JsonElement {
        return jsonx.JsonElement.createString(this.fullExpression)
    }

    toString(): string {
        return `Expression(${this.fullExpression})`
    }
}

/** Type alias for a dynamic string value (literal, data binding, function call, or expression) */
export type DynamicString = string | DataBinding | FunctionCall | Expression

/** Type alias for a dynamic number value (literal, data binding, function call, or expression) */
export type DynamicNumber = number | DataBinding | FunctionCall | Expression

/** Type alias for a dynamic boolean value (literal, data binding, function call, or expression) */
export type DynamicBoolean = boolean | DataBinding | FunctionCall | Expression

/** Type alias for a dynamic string array value (literal, data binding, or function call returning string array) */
export type DynamicStringList = string[] | DataBinding | FunctionCall

export type DynamicPrimitiveValue = string | number | boolean | string[]

/**
 * Children as an id list: a ChildrenTemplate holds no ids (empty); a plain
 * array passes through BY REFERENCE so in-place mutation keeps working.
 */
export function componentChildrenList(children: string[] | ChildrenTemplate): string[] {
    if (children instanceof ChildrenTemplate) return []
    return children
}

/** Type alias for any dynamic value (literal, data binding, function call, expression, or array of objects) */
export type DynamicValue = DynamicPrimitiveValue | DataBinding | FunctionCall | Expression | DynamicObjectValue | DynamicObjectValue[]

/**
 * Object-typed dynamic value — a map of property-name → DynamicValue.
 * Used for function args that receive plain JSON objects with expression values
 * (e.g. SetAttributesArgs.value: { "label": "{{ $expr }}" }).
 */
export class DynamicObjectValue {
    properties: Map<string, DynamicValue> = new Map<string, DynamicValue>()
    constructor(properties: Map<string, DynamicValue>) { this.properties = properties }

    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        // forEach: pair-indexed `entry[0]`/`entry[1]` triggers inserted casts.
        this.properties.forEach((value: DynamicValue, key: string): void => {
            obj.setElement(key, DynamicParser.serializeDynamicValue(value))
        })
        return obj
    }
}

export enum DynamicType {
    StringType,
    NumberType,
    BooleanType,
    StringListType,
    AnyType,
    ObjectType,
}

export interface DynamicValueResolver {
    @memo resolveDynamicString(value: DynamicString): string | undefined
    @memo resolveDynamicNumber(value: DynamicNumber): number | undefined
    @memo resolveDynamicBoolean(value: DynamicBoolean): boolean | undefined
    @memo resolveDynamicStringList(value: DynamicStringList): string[] | undefined

    resolveDynamicValueNonMemo(value: DynamicValue, type: DynamicType): DynamicPrimitiveValue | undefined

    updateDynamicString(value: DynamicString, newValue: string): void
    updateDynamicNumber(value: DynamicNumber, newValue: number): void
    updateDynamicBoolean(value: DynamicBoolean, newValue: boolean): void
    updateDynamicStringList(value: DynamicStringList, newValue: string[]): void
    updateDynamicValue(value: DynamicValue, newValue: DynamicPrimitiveValue): void

    withBasePath(path: string): DynamicValueResolver

    // TODO extract to separate interface
    invokeServerAction(action: ServerAction): void
    invokeLocalAction(action: LocalAction): void

    /** Evaluate a {{ }} expression and return its result. Returns undefined on failure. */
    resolveExpression(expression: Expression): DynamicPrimitiveValue | undefined

    /** Get the surface ID for this resolver, or empty string if not surface-scoped. */
    getSurfaceId(): string
}

export class MockResolver implements DynamicValueResolver {
    @memo
    resolveDynamicString(value: DynamicString): string | undefined {
        if (DynamicTypeChecker.isString(value)) {
            return value as string
        }
        return undefined
    }

    @memo
    resolveDynamicNumber(value: DynamicNumber): number | undefined {
        if (DynamicTypeChecker.isNumber(value)) {
            return value as number
        }
        return undefined
    }

    @memo
    resolveDynamicBoolean(value: DynamicBoolean): boolean | undefined {
        if (DynamicTypeChecker.isBoolean(value)) {
            return value as boolean
        }
        return undefined
    }

    @memo
    resolveDynamicStringList(value: DynamicStringList): string[] | undefined {
        if (DynamicTypeChecker.isStringArray(value)) {
            // @SuppressWarnings("unchecked-cast")
            return value as string[]
        }
        return undefined
    }

    resolveDynamicValueNonMemo(value: DynamicValue, type: DynamicType): DynamicPrimitiveValue | undefined {
        return DynamicTypeChecker.asPrimitiveWithType(value, type)
    }

    updateDynamicString(value: DynamicString, newValue: string): void {}
    updateDynamicNumber(value: DynamicNumber, newValue: number): void {}
    updateDynamicBoolean(value: DynamicBoolean, newValue: boolean): void {}
    updateDynamicStringList(value: DynamicStringList, newValue: string[]): void {}
    updateDynamicValue(value: DynamicValue, newValue: DynamicPrimitiveValue): void {
        // Dispatch to type-specific methods so subclasses can override individual types
        if (DynamicTypeChecker.isString(newValue)) {
            this.updateDynamicString(value as DynamicString, newValue as string)
        } else if (DynamicTypeChecker.isNumber(newValue)) {
            this.updateDynamicNumber(value as DynamicNumber, newValue as number)
        } else if (DynamicTypeChecker.isBoolean(newValue)) {
            this.updateDynamicBoolean(value as DynamicBoolean, newValue as boolean)
        } else if (DynamicTypeChecker.isStringArray(newValue)) {
            // @SuppressWarnings("unchecked-cast")
            this.updateDynamicStringList(value as DynamicStringList, newValue as string[])
        }
    }

    withBasePath(path: string): DynamicValueResolver { return this }

    invokeServerAction(action: ServerAction): void {}
    invokeLocalAction(action: LocalAction): void {}

    resolveExpression(expression: Expression): DynamicPrimitiveValue | undefined { return undefined }
    getSurfaceId(): string { return "" }
}

export class ScopedResolver implements DynamicValueResolver {
    private scope: string
    private inner: DynamicValueResolver

    constructor(inner: DynamicValueResolver, scope: string) {
        this.inner = inner
        this.scope = scope.endsWith("/") ? scope : scope + "/"
    }

    @memo
    resolveDynamicString(value: DynamicString): string | undefined {
        if (DynamicTypeChecker.isExpression(value)) return this.resolveExpressionFromInner(value as Expression)
        return this.inner.resolveDynamicString(this.setDataBindingPath(value))
    }

    @memo
    resolveDynamicNumber(value: DynamicNumber): number | undefined {
        if (DynamicTypeChecker.isExpression(value)) return this.resolveNumberFromExpression(value as Expression)
        return this.inner.resolveDynamicNumber(this.setDataBindingPath(value))
    }

    @memo
    resolveDynamicBoolean(value: DynamicBoolean): boolean | undefined {
        if (DynamicTypeChecker.isExpression(value)) return this.resolveBooleanFromExpression(value as Expression)
        return this.inner.resolveDynamicBoolean(this.setDataBindingPath(value))
    }

    @memo
    resolveDynamicStringList(value: DynamicStringList): string[] | undefined {
        return this.inner.resolveDynamicStringList(this.setDataBindingPath(value))
    }

    resolveDynamicValueNonMemo(value: DynamicValue, type: DynamicType): DynamicPrimitiveValue | undefined {
        return this.inner.resolveDynamicValueNonMemo(this.setDataBindingPath(value), type)
    }

    updateDynamicString(value: DynamicString, newValue: string): void {
        return this.inner.updateDynamicString(this.setDataBindingPath(value), newValue)
    }

    updateDynamicNumber(value: DynamicNumber, newValue: number): void {
        return this.inner.updateDynamicNumber(this.setDataBindingPath(value), newValue)
    }

    updateDynamicBoolean(value: DynamicBoolean, newValue: boolean): void {
        return this.inner.updateDynamicBoolean(this.setDataBindingPath(value), newValue)
    }

    updateDynamicStringList(value: DynamicStringList, newValue: string[]): void {
        return this.inner.updateDynamicStringList(this.setDataBindingPath(value), newValue)
    }

    updateDynamicValue(value: DynamicValue, newValue: DynamicPrimitiveValue): void {
        return this.inner.updateDynamicValue(this.setDataBindingPath(value), newValue)
    }

    withBasePath(path: string): DynamicValueResolver {
        if (path == "") return this
        path = path.endsWith("/") ? path : path + "/"
        path = path.startsWith("/") ? path : this.scope + path
        return this.scope == path ? this : new ScopedResolver(this.inner, path)
    }

    invokeServerAction(action: ServerAction): void {
        // Resolve context DataBindings through this scope before delegating.
        // Without this, relative paths (e.g. {path: 'id'}) in template
        // ServerActions would be looked up as-is on SurfaceState, which
        // stores only absolute paths — and return nothing.
        const resolvedContext = new Map<string, DynamicValue>()
        // forEach: pair-indexed `entry[0]`/`entry[1]` triggers inserted casts.
        action.context.forEach((value: DynamicValue, key: string): void => {
            if (DynamicTypeChecker.isDataBinding(value)) {
                const resolved = this.resolveDynamicValueNonMemo(value, DynamicType.AnyType)
                if (resolved !== undefined) {
                    resolvedContext.set(key, resolved)
                }
            } else {
                resolvedContext.set(key, value)
            }
        })
        this.inner.invokeServerAction(new ServerAction(action.name, resolvedContext, action.sourceComponentId))
    }
    invokeLocalAction(action: LocalAction): void {
        this.inner.invokeLocalAction(action)
    }

    resolveExpression(expression: Expression): DynamicPrimitiveValue | undefined {
        return this.inner.resolveExpression(expression)
    }

    getSurfaceId(): string {
        return this.inner.getSurfaceId()
    }

    private resolveExpressionFromInner(expr: Expression): string | undefined {
        const raw = this.inner.resolveExpression(expr)
        if (raw === undefined) return undefined
        if (raw instanceof string) return raw
        if (raw instanceof number) return raw.toString()
        if (raw instanceof boolean) return (raw) ? "true" : "false"
        return undefined
    }

    private resolveNumberFromExpression(expr: Expression): number | undefined {
        const raw = this.inner.resolveExpression(expr)
        if (raw === undefined) return undefined
        if (raw instanceof number) return raw
        const parsed = Number.parseFloat(raw as string)
        return Number.isNaN(parsed) ? undefined : parsed
    }

    private resolveBooleanFromExpression(expr: Expression): boolean | undefined {
        const raw = this.inner.resolveExpression(expr)
        if (raw === undefined) return undefined
        if (raw instanceof boolean) return raw
        if (raw instanceof number) return (raw) !== 0
        return (raw as string).toLowerCase() === "true"
    }

    private setDataBindingPath<T extends DynamicValue>(value: T): T {
        // TODO check spec for corner cases
        if (!DynamicTypeChecker.isDataBinding(value)) return value // Not a binding, nothing to update
        if (this.scope == "" || this.scope == "/") return value // Scope is root scope, relative paths are not allowed

        let path = (value as DataBinding).path
        if (path.startsWith("/")) return value // Absolute paths resolved to themselves, nothing to update

        // @SuppressWarnings("unchecked-cast")
        return new DataBinding(this.scope + path) as T
    }
}

/** Utility class for parsing Dynamic types from JSON */
export class DynamicParser {
    /** Parse a DynamicString from JSON element */
    static parseDynamicString(jsonElement: jsonx.JsonElement): DynamicString | undefined {
        if (jsonElement.jsonType === jsonx.JsonType.JsonString) {
            const str = jsonElement.asString()
            // Check for {{ }} expression
            if (Expression.isExpression(str)) {
                const expr = Expression.parse(str)
                if (expr !== undefined) return expr
            }
            return str
        } else if (jsonElement.jsonType === jsonx.JsonType.JsonObject) {
            // Check if it's a DataBinding
            const pathElem = jsonElement.tryGetElement("path")
            if (pathElem !== undefined && pathElem.jsonType === jsonx.JsonType.JsonString) {
                return DataBinding.fromJSON(jsonElement)
            }
            // Check if it's a FunctionCall with returnType string or any
            const callElem = jsonElement.tryGetElement("call")
            if (callElem !== undefined && callElem.jsonType === jsonx.JsonType.JsonString) {
                const functionCall = FunctionCall.fromJSON(jsonElement)
                if (functionCall !== undefined && (functionCall.returnType === DynamicType.StringType)) {
                    return functionCall
                }
            }
        }
        return undefined
    }

    /** Parse a DynamicNumber from JSON element */
    static parseDynamicNumber(jsonElement: jsonx.JsonElement): DynamicNumber | undefined {
        if (jsonElement.jsonType === jsonx.JsonType.JsonNumber) {
            return jsonElement.asDouble()
        } else if (jsonElement.jsonType === jsonx.JsonType.JsonString) {
            // Check for {{ }} expression that returns a number
            const str = jsonElement.asString()
            if (Expression.isExpression(str)) {
                const expr = Expression.parse(str)
                if (expr !== undefined) return expr
            }
            return undefined
        } else if (jsonElement.jsonType === jsonx.JsonType.JsonObject) {
            // Check if it's a DataBinding
            const pathElem = jsonElement.tryGetElement("path")
            if (pathElem !== undefined && pathElem.jsonType === jsonx.JsonType.JsonString) {
                return DataBinding.fromJSON(jsonElement)
            }
            // Check if it's a FunctionCall with returnType number or any
            const callElem = jsonElement.tryGetElement("call")
            if (callElem !== undefined && callElem.jsonType === jsonx.JsonType.JsonString) {
                const functionCall = FunctionCall.fromJSON(jsonElement)
                if (functionCall !== undefined && (functionCall.returnType === DynamicType.NumberType)) {
                    return functionCall
                }
            }
        }
        return undefined
    }

    /** Parse a DynamicBoolean from JSON element */
    static parseDynamicBoolean(jsonElement: jsonx.JsonElement): DynamicBoolean | undefined {
        if (jsonElement.jsonType === jsonx.JsonType.JsonTrue || jsonElement.jsonType === jsonx.JsonType.JsonFalse) {
            return jsonElement.asBoolean()
        } else if (jsonElement.jsonType === jsonx.JsonType.JsonString) {
            // Check for {{ }} expression that returns a boolean
            const str = jsonElement.asString()
            if (Expression.isExpression(str)) {
                const expr = Expression.parse(str)
                if (expr !== undefined) return expr
            }
            return undefined
        } else if (jsonElement.jsonType === jsonx.JsonType.JsonObject) {
            // Check if it's a DataBinding
            const pathElem = jsonElement.tryGetElement("path")
            if (pathElem !== undefined && pathElem.jsonType === jsonx.JsonType.JsonString) {
                return DataBinding.fromJSON(jsonElement)
            }
            // Check if it's a FunctionCall with returnType boolean or any
            const callElem = jsonElement.tryGetElement("call")
            if (callElem !== undefined && callElem.jsonType === jsonx.JsonType.JsonString) {
                const functionCall = FunctionCall.fromJSON(jsonElement)
                if (functionCall !== undefined && (functionCall.returnType === DynamicType.BooleanType)) {
                    return functionCall
                }
            }
        }
        return undefined
    }

    /** Parse a DynamicStringList from JSON element */
    static parseDynamicStringList(jsonElement: jsonx.JsonElement): DynamicStringList | undefined {
        if (jsonElement.jsonType === jsonx.JsonType.JsonArray) {
            const array = jsonElement.asArray()
            const result: string[] = []
            for (let i = 0; i < array.length; i++) {
                const elem = array[i]
                if (elem.jsonType !== jsonx.JsonType.JsonString) {
                    return undefined
                }
                result.push(elem.asString())
            }
            return result
        } else if (jsonElement.jsonType === jsonx.JsonType.JsonObject) {
            // Check if it's a DataBinding
            const pathElem = jsonElement.tryGetElement("path")
            if (pathElem !== undefined && pathElem.jsonType === jsonx.JsonType.JsonString) {
                return DataBinding.fromJSON(jsonElement)
            }
            // Check if it's a FunctionCall with returnType string array or any
            const callElem = jsonElement.tryGetElement("call")
            if (callElem !== undefined && callElem.jsonType === jsonx.JsonType.JsonString) {
                const functionCall = FunctionCall.fromJSON(jsonElement)
                if (functionCall !== undefined && (functionCall.returnType === DynamicType.StringListType)) {
                    return functionCall
                }
            }
        }
        return undefined
    }

    /** Parse a DynamicValue from JSON element */
    static parseDynamicValue(jsonElement: jsonx.JsonElement): DynamicValue | undefined {
        // Dispatch on jsonType to avoid sequential trial parsing
        const jt = jsonElement.jsonType
        if (jt === jsonx.JsonType.JsonString) {
            return DynamicParser.parseDynamicString(jsonElement)
        }
        if (jt === jsonx.JsonType.JsonNumber) {
            return DynamicParser.parseDynamicNumber(jsonElement)
        }
        if (jt === jsonx.JsonType.JsonTrue || jt === jsonx.JsonType.JsonFalse) {
            return DynamicParser.parseDynamicBoolean(jsonElement)
        }
        if (jt === jsonx.JsonType.JsonNull) {
            return undefined
        }

        // For array, check if it's string[], number[], boolean[], or object[]
        if (jt === jsonx.JsonType.JsonArray) {
            const array = jsonElement.asArray()
            if (array.length === 0) {
                // Empty array - treat as string[] (default)
                return [] as string[]
            }
            // Check first element type to guess array type
            const first = array[0]
            if (first.jsonType === jsonx.JsonType.JsonString) {
                // Build string array in single pass, bail on non-string
                const result: string[] = []
                for (let i = 0; i < array.length; i++) {
                    if (array[i].jsonType !== jsonx.JsonType.JsonString) {
                        return undefined
                    }
                    result.push(array[i].asString())
                }
                return result
            }
            // Handle arrays of objects - recursively parse each element
            if (first.jsonType === jsonx.JsonType.JsonObject) {
                const objResult: DynamicObjectValue[] = []
                for (let i = 0; i < array.length; i++) {
                    const elem = array[i]
                    if (elem.jsonType !== jsonx.JsonType.JsonObject) {
                        return undefined  // Mixed types not supported
                    }
                    const parsed = DynamicParser.parseDynamicValue(elem)
                    if (parsed !== undefined && DynamicTypeChecker.isObject(parsed)) {
                        objResult.push(parsed as DynamicObjectValue)
                    }
                }
                if (objResult.length > 0) {
                    return objResult
                }
                return undefined
            }
            // Mixed or other types - not supported (ignore any[])
            return undefined
        }

        if (jt === jsonx.JsonType.JsonObject) {
            // Try DataBinding
            const pathElem = jsonElement.tryGetElement("path")
            if (pathElem !== undefined && pathElem.jsonType === jsonx.JsonType.JsonString) {
                return DataBinding.fromJSON(jsonElement)
            }

            // Try FunctionCall
            const callElem = jsonElement.tryGetElement("call")
            if (callElem !== undefined && callElem.jsonType === jsonx.JsonType.JsonString) {
                return FunctionCall.fromJSON(jsonElement)
            }

            // Plain object — treat as DynamicObjectValue with recursively parsed properties
            const props = new Map<string, DynamicValue>()
            for (const entry of jsonElement) {
                const key = entry[0]
                const valElem = entry[1]
                const dv = DynamicParser.parseDynamicValue(valElem)
                if (dv !== undefined) {
                    props.set(key, dv)
                }
            }
            if (props.size > 0) {
                return new DynamicObjectValue(props)
            }
        }

        return undefined
    }

    /** Serialize a DynamicValue to JSON element */
    static serializeDynamicValue(value: DynamicValue): jsonx.JsonElement {
        if (DynamicTypeChecker.isExpression(value)) {
            return (value as Expression).toJson()
        } else if (DynamicTypeChecker.isString(value)) {
            return jsonx.JsonElement.createString(value as string)
        } else if (DynamicTypeChecker.isNumber(value)) {
            return jsonx.JsonElement.createDouble(value as number)
        } else if (DynamicTypeChecker.isBoolean(value)) {
            return jsonx.JsonElement.createBoolean(value as boolean)
        } else if (DynamicTypeChecker.isStringArray(value)) {
            // @SuppressWarnings("unchecked-cast")
            const array = value as string[]
            const elements = array.map((v: string) => jsonx.JsonElement.createString(v))
            return jsonx.JsonElement.createArray(elements)
        } else if (DynamicTypeChecker.isDataBinding(value)) {
            return (value as DataBinding).toJson()
        } else if (DynamicTypeChecker.isFunctionCall(value)) {
            return (value as FunctionCall).toJson()
        } else if (DynamicTypeChecker.isObject(value)) {
            return (value as DynamicObjectValue).toJson()
        } else {
            // Handle array of DynamicObjectValue - cast first to avoid type errors
            // @SuppressWarnings("unchecked-cast")
            const objArrayCandidate = value as DynamicObjectValue[]
            if (Array.isArray(value) && objArrayCandidate.length > 0 && DynamicTypeChecker.isObject(objArrayCandidate[0])) {
                const elements: jsonx.JsonElement[] = []
                for (let i = 0; i < objArrayCandidate.length; i++) {
                    elements.push(objArrayCandidate[i].toJson())
                }
                return jsonx.JsonElement.createArray(elements)
            }
            // Fallback for unknown type (should not happen)
            return jsonx.JsonElement.createString("[Unknown DynamicValue]")
        }
    }
}

/** Utility class for runtime type checking of Dynamic types */
export class DynamicTypeChecker {
    /** Check if value is a string literal in DynamicString */
    static isString(value: DynamicValue): boolean {
        return value instanceof string
    }

    /** Check if value is a number literal in DynamicNumber */
    static isNumber(value: DynamicValue): boolean {
        return value instanceof number
    }

    /** Check if value is a boolean literal in DynamicBoolean */
    static isBoolean(value: DynamicValue): boolean {
        return value instanceof boolean
    }

    /** Check if value is a string array literal in DynamicStringList */
    static isStringArray(value: DynamicValue): boolean {
        if (!Array.isArray(value)) return false
        // @SuppressWarnings("unchecked-cast")
        const arr = value as string[]
        if (arr.length === 0) return true // Empty array is a valid string array
        // Only check first element — arrays from parsing are already verified as uniform
        // @SuppressWarnings("constant-condition")
        return typeof arr[0] === "string"
    }

    /**
     * Fully-checked string-array view of a dynamic value: undefined when the
     * value is not a uniform string array. Replaces blind `as string[]`
     * casts at resolution sites (returns a copy; do not use for in-place
     * mutation).
     */
    static asStringArray(value: DynamicValue | undefined): string[] | undefined {
        if (value === undefined || !DynamicTypeChecker.isStringArray(value)) return undefined
        // Same single checked cast isStringArray itself performs; this keeps
        // it in one place instead of at every resolution call site.
        // @SuppressWarnings("unchecked-cast")
        const arr = value as string[]
        const out: string[] = []
        for (let i: int = 0; i < arr.length; i++) {
            if (typeof arr[i] !== "string") return undefined
            out.push(arr[i])
        }
        return out
    }

    /** Check if value is a DataBinding in any Dynamic type */
    static isDataBinding(value: DynamicValue): boolean {
        return value instanceof DataBinding
    }

    /** Check if value is a FunctionCall in any Dynamic type */
    static isFunctionCall(value: DynamicValue): boolean {
        return value instanceof FunctionCall
    }

    /** Check if value is an Expression ({{ }} string) */
    static isExpression(value: DynamicValue): boolean {
        return value instanceof Expression
    }

    /** Check if value is a DynamicObjectValue (plain object with dynamic properties) */
    static isObject(value: DynamicValue): boolean {
        return value instanceof DynamicObjectValue
    }

    static isPrimitiveType(value: DynamicValue): boolean {
        return DynamicTypeChecker.isString(value) || DynamicTypeChecker.isNumber(value)
            || DynamicTypeChecker.isBoolean(value) || DynamicTypeChecker.isStringArray(value)
    }

    static asPrimitiveWithType(value: DynamicValue, type: DynamicType): DynamicPrimitiveValue | undefined {
        // @SuppressWarnings("non-exhaustive-switch")
        switch (type) {
            case DynamicType.StringType:
                if (DynamicTypeChecker.isString(value)) {
                    return value as string
                }
                break
            case DynamicType.NumberType:
                if (DynamicTypeChecker.isNumber(value)) {
                    return value as number
                }
                break
            case DynamicType.BooleanType:
                if (DynamicTypeChecker.isBoolean(value)) {
                    return value as boolean
                }
                break
            case DynamicType.StringListType:
                if (DynamicTypeChecker.isStringArray(value)) {
                    // @SuppressWarnings("unchecked-cast")
                    return value as string[]
                }
                break
            case DynamicType.AnyType: {
                if (DynamicTypeChecker.isPrimitiveType(value)) {
                    // @SuppressWarnings("unchecked-cast")
                    return value as DynamicPrimitiveValue
                }
            }
        }

        return undefined
    }

    /**
     * Convert a primitive value to the requested type with default values.
     * Handles type coercion and returns appropriate defaults for undefined values.
     */
    static convertPrimitiveValue(value: DynamicPrimitiveValue | undefined, type: DynamicType): DynamicPrimitiveValue | undefined {
        if (value === undefined) {
            // @SuppressWarnings("non-exhaustive-switch")
            switch (type) {
                case DynamicType.StringType:
                    return ""
                case DynamicType.NumberType:
                    return 0.0
                case DynamicType.BooleanType:
                    return false
                case DynamicType.StringListType:
                    return []
                case DynamicType.AnyType:
                    return undefined
            }
        }

        // For AnyType, return as-is
        if (type === DynamicType.AnyType) {
            return value
        }

        // @SuppressWarnings("non-exhaustive-switch")
        switch (type) {
            case DynamicType.StringType:
                if (value instanceof string) {
                    return value
                }
                if (value instanceof number) {
                    return value.toString()
                }
                if (value instanceof boolean) {
                    return value ? "true" : "false"
                }
                if (value instanceof Array) {
                    return value.join(", ")
                }
                return ""
            case DynamicType.NumberType:
                if (value instanceof number) {
                    return value
                }
                if (value instanceof string) {
                    let parsed = Number.parseFloat(value)
                    if (!Number.isNaN(parsed)) return parsed
                }
                if (value instanceof boolean) {
                    return value ? 1 : 0
                }
                return 0.0
            case DynamicType.BooleanType:
                if (value instanceof boolean) {
                    return value
                }
                if (value instanceof number) {
                    return value !== 0
                }
                if (value instanceof string) {
                    let lower = value.toLowerCase()
                    if (lower === "true") return true
                    if (lower === "false") return false
                }
                return false
            case DynamicType.StringListType:
                if (value instanceof Array) {
                    return value
                }
                return []
            case DynamicType.AnyType:
                return value
        }

        // Fallback default
        // @SuppressWarnings("non-exhaustive-switch")
        switch (type) {
            case DynamicType.StringType:
                return ""
            case DynamicType.NumberType:
                return 0.0
            case DynamicType.BooleanType:
                return false
            case DynamicType.StringListType:
                return []
            case DynamicType.AnyType:
                return undefined
        }
    }
}

/** Controls how children are rendered for a custom component */
export enum CustomChildrenMode {
    None,           // No children (like Text, Image)
    OnlyFirst,      // Only first child (like Button, Card)
    AllowTemplate,  // Template-based children (like Row, Column, List)
    All             // All children without templates (like Tabs)
}

/**
 * Base component definition interface
 */
export class ComponentDefinition {
    type: string
    props: ComponentCommonOptions
    children: string[] | ChildrenTemplate

    constructor(type: string, props: ComponentCommonOptions, children: string[] | ChildrenTemplate = []) {
        this.type = type
        this.props = props
        this.children = children
    }

    /** Convert ComponentDefinition to JSON element */
    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement("component", jsonx.JsonElement.createString(this.type.toString()))
        obj.setElement("id", jsonx.JsonElement.createString(this.props.id))

        // Add props (excluding id which is already at top level)
        const propsObj = this.props.toJson()
        // Remove id from propsObj since we already have it at top level
        // (or we could merge propsObj into obj)

        // For now, just add children if any
        const children = this.children
        if (children instanceof ChildrenTemplate) {
            obj.setElement("children", children.toJson())
        } else {
            if (children.length > 0) {
                const childrenArray = children.map((child: string) => jsonx.JsonElement.createString(child))
                obj.setElement("children", jsonx.JsonElement.createArray(childrenArray))
            }
        }

        return obj
    }
}

/**
 * Template component reference with binded relative data path
 */
export class ChildrenTemplate {
    path: string
    templateId: string

    constructor(templateId: string, path: string) {
        this.templateId = templateId
        this.path = path
    }

    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement("componentId", jsonx.JsonElement.createString(this.templateId))
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        return obj
    }
}

/** FunctionCall stub - TODO: Implement fully */
export class FunctionCall {
    /** Name of the function to call */
    call: string
    /** Arguments passed to the function, keyed by argument name */
    args: Map<string, DynamicValue>
    /** Expected return type of the function call */
    returnType: DynamicType | undefined

    constructor(call: string, args?: Map<string, DynamicValue>, returnType: DynamicType | undefined = DynamicType.BooleanType) {
        this.call = call
        this.args = args ?? new Map<string, DynamicValue>()
        this.returnType = returnType
    }

    /** Parse FunctionCall from JSON element */
    static fromJSON(jsonElement: jsonx.JsonElement): FunctionCall | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        const callElem = jsonElement.tryGetElement("call")
        if (callElem === undefined || callElem.jsonType !== jsonx.JsonType.JsonString) {
            return undefined
        }
        const call = callElem.asString()
        const functionCall = new FunctionCall(call)

        // Parse optional args field preserving argument names
        const argsElem = jsonElement.tryGetElement("args")
        if (argsElem !== undefined && argsElem.jsonType === jsonx.JsonType.JsonObject) {
            for (const entry of argsElem) {
                const key = entry[0]
                const valueElem = entry[1]
                const dynamicValue = DynamicParser.parseDynamicValue(valueElem)
                if (dynamicValue !== undefined) {
                    functionCall.args.set(key, dynamicValue)
                }
                // Skip args that fail to parse rather than discarding the
                // entire FunctionCall — one bad arg shouldn't prevent the
                // call (and thus the action/handler) from being created.
            }
        }

        // Parse optional returnType field
        const returnTypeElem = jsonElement.tryGetElement("returnType")
        if (returnTypeElem !== undefined && returnTypeElem.jsonType === jsonx.JsonType.JsonString) {
            const returnType = returnTypeElem.asString()
            switch (returnType) {
            case "string":
                functionCall.returnType = DynamicType.StringType
                break;
            case "number":
                functionCall.returnType = DynamicType.NumberType
                break;
            case "boolean":
                functionCall.returnType = DynamicType.BooleanType
                break;
            case "array":
                functionCall.returnType = DynamicType.StringListType
                break;
            case "void":
                functionCall.returnType = undefined
                break;
            default:
                return undefined
            }
        }

        return functionCall
    }

    /** Convert FunctionCall to JSON element */
    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement("call", jsonx.JsonElement.createString(this.call))

        if (this.args.size > 0) {
            const argsObj = new jsonx.JsonElement()
            const entries = this.args.entries()
            for (const entry of entries) {
                const key = entry[0]
                const value = entry[1]
                argsObj.setElement(key, DynamicParser.serializeDynamicValue(value))
            }
            obj.setElement("args", argsObj)
        }

        if (this.returnType !== undefined) {
            const returnType = this.returnType!
            let returnTypeStr: string
            switch (returnType) {
                case DynamicType.StringType: returnTypeStr = "string"; break
                case DynamicType.NumberType: returnTypeStr = "number"; break
                case DynamicType.BooleanType: returnTypeStr = "boolean"; break
                case DynamicType.StringListType: returnTypeStr = "array"; break
                default: returnTypeStr = "void"
            }
            obj.setElement("returnType", jsonx.JsonElement.createString(returnTypeStr))
        }

        return obj
    }
}

/** Base interface for all Action types */
export interface Action {
    invoke(invoker: DynamicValueResolver): void
}

/** Server-side event action */
export class ServerAction implements Action {
    /** Event name */
    name: string
    /** Context data as Map<string, DynamicValue> */
    context: Map<string, DynamicValue>
    /** ID of the component that emitted this action (filled in by parsers). */
    sourceComponentId?: string

    constructor(name: string, context: Map<string, DynamicValue> = new Map<string, DynamicValue>(), sourceComponentId?: string) {
        this.name = name
        this.context = context
        this.sourceComponentId = sourceComponentId
    }

    invoke(invoker: DynamicValueResolver): void {
        invoker.invokeServerAction(this)
    }

    setContextValue(name: string, value: string): void {
        this.context.set(name, value)
    }

    setContextValue(name: string, value: number): void {
        this.context.set(name, value)
    }

    setContextValueBinding(name: string, path: string): void {
        this.context.set(name, new DataBinding(path))
    }

    /** Parse ServerAction from JSON element */
    static fromJSON(jsonElement: jsonx.JsonElement): ServerAction | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Get event object
        const eventElem = jsonElement.tryGetElement("event")
        if (eventElem === undefined || eventElem.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Get required name field
        const nameElem = eventElem.tryGetElement("name")
        if (nameElem === undefined || nameElem.jsonType !== jsonx.JsonType.JsonString) {
            return undefined
        }
        const name = nameElem.asString()

        // Parse optional context field as Map<string, DynamicValue>
        const context = new Map<string, DynamicValue>()
        const contextElem = eventElem.tryGetElement("context")
        if (contextElem !== undefined && contextElem.jsonType === jsonx.JsonType.JsonObject) {
            for (const entry of contextElem) {
                const key = entry[0]
                const valueElem = entry[1]
                const value = DynamicParser.parseDynamicValue(valueElem)
                if (value !== undefined) {
                    context.set(key, value)
                }
            }
        }

        return new ServerAction(name, context)
    }

    /** Convert ServerAction to JSON element */
    toJson(): jsonx.JsonElement {
        // Create context object
        const contextObj = new jsonx.JsonElement({})
        for (const entry of this.context) {
            const key = entry[0]
            const value = entry[1]
            contextObj.setElement(key, DynamicParser.serializeDynamicValue(value))
        }

        // Create event object
        const eventObj = new jsonx.JsonElement()
        eventObj.setElement("name", jsonx.JsonElement.createString(this.name))
        const sid: string | undefined = this.sourceComponentId
        if (sid !== undefined && sid.length > 0) {
            eventObj.setElement("sourceComponentId", jsonx.JsonElement.createString(sid))
        }
        // Always include context, even if empty (avoid trailing comma bug)
        eventObj.setElement("context", contextObj)

        // Create root object with event
        const rootObj = new jsonx.JsonElement()
        rootObj.setElement("event", eventObj)
        return rootObj
    }
}

/** Local function call action - TODO: Implement fully */
export class LocalAction implements Action {
    functionCall: FunctionCall

    constructor(functionCall: FunctionCall) {
        this.functionCall = functionCall
    }

    invoke(invoker: DynamicValueResolver): void {
        invoker.invokeLocalAction(this)
    }

    /** Parse LocalAction from JSON element */
    static fromJSON(jsonElement: jsonx.JsonElement): LocalAction | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Get required functionCall field
        const functionCallElem = jsonElement.tryGetElement("functionCall")
        if (functionCallElem === undefined) {
            return undefined
        }
        const functionCall = FunctionCall.fromJSON(functionCallElem)
        if (functionCall === undefined) {
            return undefined
        }

        return new LocalAction(functionCall)
    }

    /** Convert LocalAction to JSON element */
    toJson(): jsonx.JsonElement {
        const rootObj = new jsonx.JsonElement()
        rootObj.setElement("functionCall", this.functionCall.toJson())
        return rootObj
    }
}

/** Utility class for parsing Action types from JSON */
export class ActionParser {
    /** Parse an Action from JSON element (handles oneOf structure) */
    static parseAction(jsonElement: jsonx.JsonElement): Action | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Check for server-side event variant
        const eventElem = jsonElement.tryGetElement("event")
        if (eventElem !== undefined) {
            return ServerAction.fromJSON(jsonElement)
        }

        // Check for local function call variant
        const functionCallElem = jsonElement.tryGetElement("functionCall")
        if (functionCallElem !== undefined) {
            return LocalAction.fromJSON(jsonElement)
        }

        return undefined
    }
}

/** Utility class for runtime type checking of Action types */
export class ActionTypeChecker {
    /** Check if action is a ServerAction */
    static isServerAction(action: Action): boolean {
        return action instanceof ServerAction
    }

    /** Check if action is a LocalAction */
    static isLocalAction(action: Action): boolean {
        return action instanceof LocalAction
    }
}

export type CustomComponentBuilder = @memo (props: ComponentCommonOptions, @memo content?: () => void) => void

/** Per-child render wrapper — lets a container render each child inside its own node (e.g. AdaptiveGrid cells) */
export type CustomChildWrapper = @memo (childProps: ComponentCommonOptions, @memo childRender: () => void) => void

/** JSON parsing function for component options */
export type ComponentJsonParser = (jsonElement: jsonx.JsonElement) => ComponentCommonOptions | undefined

/** Descriptor for a registered component (works for both built-in and custom) */
export class CustomComponentDescriptor {
    /** Unique name matching the "component" field in JSON */
    name: string
    /** How children should be rendered */
    childrenMode: CustomChildrenMode
    /** The render function */
    renderFunction: CustomComponentBuilder
    /** Optional JSON parser — if undefined, generic CatalogComponentCommonOptions.fromJSON is used */
    parseJSON?: ComponentJsonParser
    /** Optional per-child wrapper applied around every rendered child (array and template children) */
    wrapChild?: CustomChildWrapper

    constructor(
        name: string,
        childrenMode: CustomChildrenMode,
        @memo render: (props: ComponentCommonOptions) => void,
        parseJSON?: ComponentJsonParser,
        wrapChild?: CustomChildWrapper
    ) {
        this(name, childrenMode, @memo (props: ComponentCommonOptions, @memo content?: () => void) => {
            render(props)
        }, parseJSON, wrapChild)
    }

    constructor(
        name: string,
        childrenMode: CustomChildrenMode,
        renderFunction: CustomComponentBuilder,
        parseJSON?: ComponentJsonParser,
        wrapChild?: CustomChildWrapper
    ) {
        this.name = name
        this.childrenMode = childrenMode
        this.renderFunction = renderFunction
        this.parseJSON = parseJSON
        this.wrapChild = wrapChild
    }
}

/** Registry for A2UI components (both built-in and custom), scoped per SurfaceManager */
export class CustomComponentRegistry {
    private registry: Map<string, CustomComponentDescriptor> = new Map<string, CustomComponentDescriptor>()

    /** Register a component */
    register(descriptor: CustomComponentDescriptor): void {
        this.registry.set(descriptor.name, descriptor)
    }

    /** Look up a component by name */
    get(name: string): CustomComponentDescriptor | undefined {
        return this.registry.get(name)
    }

    /** Check if a name is registered */
    has(name: string): boolean {
        return this.registry.has(name)
    }

    /** Parse JSON options using the registered parser (or generic fallback with rawJson) */
    parseOptions(name: string, jsonElement: jsonx.JsonElement): ComponentCommonOptions | undefined {
        const descriptor = this.registry.get(name)
        if (!descriptor) return undefined
        if (descriptor.parseJSON) {
            return descriptor.parseJSON!(jsonElement)
        }
        // Fallback for custom components: parse common fields + store raw JSON
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (!common) return undefined
        common.rawJson = jsonElement
        return common
    }

    /** Debug: return comma-separated list of registered names */
    debugNames(): string {
        const names: string[] = []
        this.registry.forEach((v: CustomComponentDescriptor, k: string) => { names.push(k) })
        return names.length > 0 ? names.join(', ') : '(empty)'
    }

    /** Unregister a component */
    unregister(name: string): void {
        this.registry.delete(name)
    }
}

/**
 * Apply A2UI common options to component style
 * This wrapper function applies the weight property from CatalogComponentCommonOptions to flowWeight in the style
 *
 * @param options - The A2UI component options
 */
@memo
export function UseA2UIStyle(options: CatalogComponentCommonOptions): void {
    // Apply weight to flowWeight if present
    const weight = options.weight
    if (weight !== undefined && weight > 0) {
        UseStyle({ flowWeight: weight })
    }
}

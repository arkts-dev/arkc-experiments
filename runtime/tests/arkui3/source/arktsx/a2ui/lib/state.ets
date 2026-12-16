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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    contextLocalScope,
    contextLocalValue,
    MutableState,
    rememberMutableState,
    globalMutableState,
    disposeContent
} from "arkui.incremental.runtime"
import {
    ComponentDefinition,
    ComponentCommonOptions,
    CatalogComponentCommonOptions,
    CustomComponentRegistry,
    DynamicString, DynamicNumber,
    DynamicBoolean, DynamicStringList,
    DynamicValue, DynamicValueResolver,
    DynamicTypeChecker, DataBinding,
    DynamicType, DynamicPrimitiveValue,
    ServerAction, LocalAction,
    FunctionCall,
    MockResolver,
    ScopedResolver,
    ChildrenTemplate,
    componentChildrenList,
    Expression,
} from './types'
import {
    LocalFunction,
    FormatStringFunction,
    LogicalNotFunction,
    LogicalAndFunction,
    LogicalOrFunction,
    IncrementFunction
} from "./localFunctions"
import { stringsEqual, mapGetStringKey } from "./utils"
import { EventHandlerChain, EventContext } from "./extended/common"

import { ThemeJSON } from "./a2uiThemeDescription"
import {
    SetDataModelFunction, GetRadioValueFunction, GetSelectValueFunction,
    GetToggleValueFunction, GetCheckboxGroupValuesFunction,
    SetAttributesFunction, NavigateFunction, ScrollToFunction,
    SendToAssistantFunction, RequiredFunction, LengthFunction, OpenUrlFunction,
} from "./extensionFunctions"
import { Evaluator, Value, EvalResult, VariableResolver } from "./expression/evaluator"
import { Parser as ExprParser, Expr } from "./expression/parser"

export type ServerActionCallback = (event: ServerAction) => void

export enum CatalogType {
    Standard = "standard",
    Extended = "extended",
}

export enum ColorMode {
    Light = "light",
    Dark = "dark",
}

/** Standard A2UI catalog URL */
export const STANDARD_CATALOG_ID: string = "https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"
/** HarmonyOS Extended Protocol catalog ID */
export const EXTENDED_CATALOG_ID: string = "ohos.a2ui.extended.catalog"

/** Determines catalog type from a catalogId string */
export function resolveCatalogType(catalogId: string): CatalogType {
    return catalogId === EXTENDED_CATALOG_ID ? CatalogType.Extended : CatalogType.Standard
}

// TODO: This version prefix pattern is a workaround to trigger reactive updates.
// Components get version prefixes like "/0/foo", "/1/foo" to force re-renders.
// We need better state management that properly tracks component tree mutations.
const VERSIONED_ID: RegExp = new RegExp("^\\/(\\d+)\\/(.+)$")

function coercePrimitive(raw: DynamicPrimitiveValue, type: DynamicType): DynamicPrimitiveValue | undefined {
    if (type === DynamicType.AnyType) return raw
    if (raw instanceof string) {
        const str: string = raw
        if (type === DynamicType.StringType) return str
        const parsed = Number.parseFloat(str)
        if (type === DynamicType.NumberType) return Number.isNaN(parsed) ? undefined : parsed
        return str.toLowerCase() === "true"
    }
    if (raw instanceof number) {
        const num: number = raw
        if (type === DynamicType.NumberType) return num
        if (type === DynamicType.StringType) return num.toString()
        return num !== 0
    }
    if (raw instanceof boolean) {
        const bool: boolean = raw
        if (type === DynamicType.BooleanType) return bool
        if (type === DynamicType.StringType) return bool ? "true" : "false"
        return bool ? 1 : 0
    }
    return raw
}

export interface TickerScheduler {
    setInterval(callback: () => void, intervalMs: int): int
    clearInterval(id: int): void
}

export class SurfaceState implements DynamicValueResolver {
    /** Surface ID set during createSurface. Used to isolate per-surface state (radio, toggle, select, etc.). */
    surfaceId: string = ""
    /** Set to true by dispose(). Ticker intervals poll this and stop firing. */
    isDisposed: boolean = false
    private components: Map<string, MutableState<ComponentDefinition>> = new Map<string, MutableState<ComponentDefinition>>()
    private parents: Map<string, string> = new Map<string, string>
    /**
     * Monotonic counter bumped on every component creation. Render slots for
     * not-yet-existing children (lazy-attach: parent streamed a child id before
     * the child's Create arrives) read this so they are invalidated when the
     * component finally appears — a bare miss returns undefined without
     * subscribing to anything and would render empty forever.
     */
    /**
     * Components-version signal: dependents that need "the component set changed"
     * read this, and component adds bump it.
     *
     * Lazily created, and carried across [shallowClone] rather than re-created:
     * every update clones the surface state, and a field initializer here would
     * register a fresh runtime state per update that is never reclaimed — the
     * leak the stress harness measures as `stream-same-surface` growth.
     */
    private componentsVersionState: MutableState<int> | undefined = undefined
    private dynamicValues: Map<string, MutableState<DynamicPrimitiveValue | undefined>> = new Map<string, MutableState<DynamicPrimitiveValue | undefined>>()

    /** Cache for parsed expression ASTs — keyed by expression content */
    private expressionCache: Map<string, Expr> = new Map<string, Expr>()
    /** Event-local variables used by extended catalog event system */
    private localVariables: Map<string, DynamicPrimitiveValue> | undefined = undefined

    customComponents?: CustomComponentRegistry

    /**
     * Optional timer scheduler for Ticker components.
     * Set once by the host app before creating surfaces.
     * If unset, Ticker components are no-ops (no ticks fire).
     */
    static scheduler?: TickerScheduler

    /**
     * Per-surface theme overlay — a full A2UI ThemeJSON object applied to the
     * whole surface by wrapping the root component in withJsonTheme().
     * Undefined = no overlay (inherit the app's global theme).
     */
    theme?: ThemeJSON

    /**
     * Catalog type for this surface — determines which component set to use.
     * Set during createSurface from the catalogId. Default is "standard".
     */
    catalogType: CatalogType = CatalogType.Standard
    /** Current color mode for light/dark theme switching */
    colorMode: ColorMode = ColorMode.Light

    /** Per-surface radio group selection state — keyed by group name, cleaned up on dispose(). */
    private radioGroupSelections: Map<string, MutableState<string>> = new Map<string, MutableState<string>>()
    /** Per-surface CheckboxGroup onChange handlers — keyed by group name, cleaned up on dispose(). */
    private checkboxGroupHandlers: Map<string, EventHandlerChain> = new Map<string, EventHandlerChain>()
    /** Per-surface tab index persistence — keyed by component id, cleaned up on dispose(). */
    private tabIndices: Map<string, int> = new Map<string, int>()
    private readonly TAB_INDICES_MAX: int = 256
    /** Per-surface modal trigger states — keyed by event name, cleaned up on dispose(). */
    private modalTriggers: Map<string, MutableState<boolean>> = new Map<string, MutableState<boolean>>()

    private builtinFunctions: Map<string, LocalFunction> = new Map<string, LocalFunction>({
        "formatString": new FormatStringFunction(),
        "not": new LogicalNotFunction(),
        "and": new LogicalAndFunction(),
        "or": new LogicalOrFunction(),
        "increment": new IncrementFunction(), // added for test purposes only
        "required": new RequiredFunction(),
        "length": new LengthFunction(),
        "openUrl": new OpenUrlFunction(),
    })

    private builtinFunctionsExtended: Map<string, LocalFunction> = new Map<string, LocalFunction>({
        "setDataModel": new SetDataModelFunction(),
        "setAttributes": new SetAttributesFunction(),
        "getRadioValue": new GetRadioValueFunction(),
        "getSelectValue": new GetSelectValueFunction(),
        "getToggleValue": new GetToggleValueFunction(),
        "getCheckboxGroupValues": new GetCheckboxGroupValuesFunction(),
        "navigate": new NavigateFunction(),
        "scrollTo": new ScrollToFunction(),
        "sendToAssistant": new SendToAssistantFunction(),
    })

    private serverActionCallback?: ServerActionCallback

    get root(): ComponentDefinition | undefined {
        return this.getById("root")
    }

    @memo
    resolveDynamicString(value: DynamicString): string | undefined {
        if (DynamicTypeChecker.isString(value)) {
            return value as string
        } else if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            let matches = binding.path.match(TRAILING_INDEX_PATTERN)
            // @SuppressWarnings("implicit-truthiness")
            if (matches) {
                let basePath = matches[1]!
                let index = parseInt(matches[2]!).toInt()
                let rawListValue = getOrCreateDynamicValue(this.dynamicValues, basePath, undefined)
                if (rawListValue instanceof Array && index < rawListValue.length) {
                    return rawListValue[index]
                } else {
                    return ""
                }
            }
            let rawValue = getOrCreateDynamicValue(this.dynamicValues, binding.path, undefined)
            return DynamicTypeChecker.convertPrimitiveValue(rawValue, DynamicType.StringType) as string
        } else if (DynamicTypeChecker.isExpression(value)) {
            const raw = this.resolveExpression(value as Expression)
            if (raw === undefined) return undefined
            return coercePrimitive(raw, DynamicType.StringType) as string | undefined
        } else {
            let call = value as FunctionCall
            return this.callLocalFunction(call, DynamicType.StringType) as string | undefined
        }
    }

    @memo
    resolveDynamicNumber(value: DynamicNumber): number | undefined {
        if (DynamicTypeChecker.isNumber(value)) {
            return value as number
        } else if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            let rawValue = getOrCreateDynamicValue(this.dynamicValues, binding.path, undefined)
            return DynamicTypeChecker.convertPrimitiveValue(rawValue, DynamicType.NumberType) as number
        } else if (DynamicTypeChecker.isExpression(value)) {
            const raw = this.resolveExpression(value as Expression)
            if (raw === undefined) return undefined
            return coercePrimitive(raw, DynamicType.NumberType) as number | undefined
        } else {
            let call = value as FunctionCall
            return this.callLocalFunction(call, DynamicType.NumberType) as number | undefined
        }
    }

    @memo
    resolveDynamicBoolean(value: DynamicBoolean): boolean | undefined {
        if (DynamicTypeChecker.isBoolean(value)) {
            return value as boolean
        } else if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            let rawValue = getOrCreateDynamicValue(this.dynamicValues, binding.path, undefined)
            return DynamicTypeChecker.convertPrimitiveValue(rawValue, DynamicType.BooleanType) as boolean
        } else if (DynamicTypeChecker.isExpression(value)) {
            const raw = this.resolveExpression(value as Expression)
            if (raw === undefined) return undefined
            return coercePrimitive(raw, DynamicType.BooleanType) as boolean | undefined
        } else {
            let call = value as FunctionCall
            return this.callLocalFunction(call, DynamicType.BooleanType) as boolean | undefined
        }
    }

    @memo
    resolveDynamicStringList(value: DynamicStringList): string[] | undefined {
        const literalList = DynamicTypeChecker.asStringArray(value)
        if (literalList !== undefined) {
            return literalList
        }
        if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            let rawValue = getOrCreateDynamicValue(this.dynamicValues, binding.path, undefined)
            const converted = DynamicTypeChecker.convertPrimitiveValue(rawValue, DynamicType.StringListType)
            return converted === undefined ? undefined : DynamicTypeChecker.asStringArray(converted)
        } else {
            let call = value as FunctionCall
            const called = this.callLocalFunction(call, DynamicType.StringListType)
            return called === undefined ? undefined : DynamicTypeChecker.asStringArray(called)
        }
    }
    @memo
    resolveDynamicValue(value: DynamicValue): DynamicPrimitiveValue | undefined {
        if (DynamicTypeChecker.isPrimitiveType(value)) {
            // @SuppressWarnings("unchecked-cast")
            return value as DynamicPrimitiveValue
        } else if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            return getOrCreateDynamicValue(this.dynamicValues, binding.path, undefined)
        } else if (DynamicTypeChecker.isExpression(value)) {
            return this.resolveExpression(value as Expression)
        } else {
            let call = value as FunctionCall
            return this.callLocalFunction(call, DynamicType.AnyType)
        }
    }

    withBasePath(path: string): DynamicValueResolver {
        path = path.endsWith("/") ? path : path + "/"
        return path == "/" ? this : new ScopedResolver(this, path)
    }

    /** Set the color mode and return new state for reactivity */
    setColorMode(mode: ColorMode): void {
        this.colorMode = mode
    }

    /**
     * Get (or create) a shared MutableState for a radio group. All radios in the same
     * group share one reactive state so clicking one deselects others.
     */
    getRadioGroupSelection(groupKey: string, initialValue: string): MutableState<string> {
        const existing = this.radioGroupSelections.get(groupKey)
        if (existing !== undefined) return existing
        const state = globalMutableState<string>(initialValue)
        this.radioGroupSelections.set(groupKey, state)
        return state
    }

    /** Persist a tab index so tab selection survives re-renders. Bounded to prevent leaks. */
    setTabIndex(componentId: string, index: int): void {
        if (this.tabIndices.size >= this.TAB_INDICES_MAX) this.tabIndices.clear()
        this.tabIndices.set(componentId, index)
    }

    /** Restore a previously persisted tab index, or undefined. */
    getTabIndex(componentId: string): int | undefined {
        return this.tabIndices.get(componentId)
    }

    /** Register a modal trigger event — fires the MutableState when the event dispatches. */
    registerModalTrigger(eventName: string, state: MutableState<boolean>): void {
        if (eventName.length === 0) return
        this.modalTriggers.set(eventName, state)
    }

    /** Unregister a modal trigger event on surface teardown. */
    unregisterModalTrigger(eventName: string): void {
        if (eventName.length === 0) return
        this.modalTriggers.delete(eventName)
    }

    /** Register a CheckboxGroup onChange handler for a group name. */
    registerCheckboxGroupHandler(groupName: string, handler: EventHandlerChain): void {
        if (groupName.length === 0) return
        this.checkboxGroupHandlers.set(groupName, handler)
    }

    /** Trigger the registered CheckboxGroup onChange handler for a group name. */
    triggerCheckboxGroupHandler(groupName: string): void {
        if (groupName.length === 0) return
        const handler = this.checkboxGroupHandlers.get(groupName)
        if (handler !== undefined) {
            const resolver = this
            // Build event data with current selected values and status
            const ctx: EventContext = {
                componentId: groupName,
                eventData: new Map<string, DynamicPrimitiveValue>()
            }
            // Get current selected values from the data model
            const val = this.resolveDynamicValueNonMemo(new DataBinding("/@component/checkbox/" + groupName), DynamicType.StringListType)
            const values: string[] = DynamicTypeChecker.asStringArray(val as DynamicValue) ?? []
            ctx.eventData!.set("value", values)
            // Determine status
            let status = "None"
            if (values.length > 0) status = "Part"
            // Note: "All" status is not determined here since we don't know total count
            ctx.eventData!.set("status", status)
            handler.wire(resolver, this, ctx)()
        }
    }

    /** Dispatch a modal event — sets the trigger MutableState to true. */
    dispatchModalEvent(eventName: string): void {
        const state = this.modalTriggers.get(eventName)
        if (state !== undefined) state.value = true
    }

    /** Evaluate a {{ }} expression and return the result */
    resolveExpression(expr: Expression): DynamicPrimitiveValue | undefined {
        let ast = this.expressionCache.get(expr.content)
        if (ast === undefined) {
            const parser = new ExprParser()
            ast = parser.parse(expr.content)
            if (ast === undefined) {
                console.warn(`[A2UI] Expression parse error: ${parser.getError()}`)
                return undefined
            }
            if (this.expressionCache.size >= EXPRESSION_CACHE_MAX) this.expressionCache.clear(); this.expressionCache.set(expr.content, ast)
        }
        const resolver = new SurfaceStateVariableResolver(this, this.localVariables)
        const evaluator = new Evaluator(resolver)
        const result = evaluator.evaluate(ast)
        if (!result.success || result.value === undefined) {
            const errMsg = result.error
            if (errMsg !== undefined && errMsg.length > 0) {
                console.warn(`[A2UI] Expression eval error: ${errMsg}`)
            }
            return undefined
        }
        const v = result.value!
        if (v.isNumber()) return v.value as number
        if (v.isBool()) return v.value as boolean
        return v.value as string
    }

    getSurfaceId(): string {
        return this.surfaceId
    }

    resolveDynamicValueNonMemo(value: DynamicValue, type: DynamicType): DynamicPrimitiveValue | undefined {
        if (DynamicTypeChecker.isDataBinding(value)) {
            let path = (value as DataBinding).path
            let rawValue = getOrCreateDynamicValue(this.dynamicValues, path, undefined)
            return DynamicTypeChecker.convertPrimitiveValue(rawValue, type)
        } else if (DynamicTypeChecker.isFunctionCall(value)) {
            let result = this.callLocalFunction(value as FunctionCall, type)
            if (result == undefined) return undefined
            return this.resolveDynamicValueNonMemo(result, type) // effectively fallthrough
        } else if (DynamicTypeChecker.isExpression(value)) {
            const raw: DynamicPrimitiveValue | undefined = this.resolveExpression(value as Expression)
            if (raw === undefined) return undefined
            return coercePrimitive(raw, type)
        } else {
            return DynamicTypeChecker.asPrimitiveWithType(value, type)
        }
    }

    callLocalFunction(value: FunctionCall, expectedType: DynamicType | undefined): DynamicPrimitiveValue | undefined {
        if (value.returnType != expectedType && expectedType !== DynamicType.AnyType) return undefined
        let funcImpl = this.builtinFunctions.get(value.call)
        if (funcImpl == undefined && this.catalogType === CatalogType.Extended) {
            funcImpl = this.builtinFunctionsExtended.get(value.call)
        }
        if (funcImpl == undefined) return undefined
        let result = funcImpl.call(this, value.args)
        if (expectedType == undefined) {
            return undefined
        } else {
            return result
        }
    }

    updateDynamicString(value: DynamicString, newValue: string): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            this.setDynamicStringValue(binding.path, newValue)
        }
        // If value is FunctionCall or literal, do nothing (cannot update)
    }

    updateDynamicNumber(value: DynamicNumber, newValue: number): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            this.setDynamicNumberValue(binding.path, newValue)
        }
        // If value is FunctionCall or literal, do nothing (cannot update)
    }

    updateDynamicBoolean(value: DynamicBoolean, newValue: boolean): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            this.setDynamicBooleanValue(binding.path, newValue)
        }
        // If value is FunctionCall or literal, do nothing (cannot update)
    }

    updateDynamicStringList(value: DynamicStringList, newValue: string[]): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            this.setDynamicStringListValue(binding.path, newValue)
        }
        // If value is FunctionCall or literal, do nothing (cannot update)
    }

    updateDynamicValue(value: DynamicValue, newValue: DynamicPrimitiveValue): void {
        if (DynamicTypeChecker.isDataBinding(value)) {
            let binding = value as DataBinding
            setDynamicValue(this.dynamicValues, binding.path, newValue)
        }
        // If value is FunctionCall or literal, do nothing (cannot update)
    }

    createComponent(type: string, props: ComponentCommonOptions): void {
        // Reuse the existing MutableState for this id and update its value in place.
        // Stable MutableState identity is what lets render slots (keyed by component id
        // in RepeatByArray) stay subscribed across rebuilds, so value changes propagate
        // granularly WITHOUT the version-prefix remount hack in reconstructParents.
        // Replacing the map entry with a fresh globalMutableState (the old behavior)
        // orphaned the previous state and broke subscription continuity.
        const existing = mapGetStringKey(this.components, props.id)
        const existed = existing !== undefined
        const def = new ComponentDefinition(type, props)
        if (existing !== undefined) {
            existing.value = def
        } else {
            this.components.set(props.id, globalMutableState(def))
        }
        // Lazy-attach: a parent may reference this id in its children array
        // before the component exists (streamed children). Bump the version so
        // render slots holding a miss for this id re-render with it now.
        if (!existed) {
            this.componentsVersion.value = this.componentsVersion.value + 1
        }
    }

    setComponentTemplate(parentId: string, templateId: string, path: string): void {
        let parent = this.getById(parentId);
        if (!parent) return;

        parent.children = new ChildrenTemplate(templateId, path)
    }

    attachComponent(id: string, parentId: string, afterId: string | undefined): void {
        let parent = this.getById(parentId);
        if (!parent) return;

        // Standard-catalog Swiper/Tabs manage children via their slides/tabs
        // arrays. pushStreamedChild adds the child ID directly into the options.
        // The extended-catalog Tabs (ExtendedTabsOptions) keeps children in the
        // generic array instead, so only push when the props actually support it.
        if (parent.type === "Swiper" || parent.type === "Tabs") {
            if (parent.props instanceof CatalogComponentCommonOptions) {
                const catalogProps = parent.props as CatalogComponentCommonOptions
                catalogProps.pushStreamedChild(id)
                this.parents.set(id, parentId)
                this.reconstructParents(parentId, id)
                return
            }
        }

        if (afterId !== undefined && afterId.length > 0) {
            // TODO implement me
        } else {
            if (parent.children instanceof ChildrenTemplate) {
                parent.children = [id]
            } else {
                componentChildrenList(parent.children).push(id)
            }
        }
        // if parents[id] { remove child form components[parents[id]].children }
        this.parents.set(id, parentId)

        // Reconstruct all parents to ensure state updates propagate
        this.reconstructParents(parentId, id)
    }

    private reconstructParents(componentId: string, _attachedId: string): void {
        // Invalidate each ancestor up to root so the render tree re-reads the mutated
        // children array. We reassign componentState.value to a NEW ComponentDefinition
        // wrapping a FRESH children-array copy — that reference change is what makes
        // renderComponent's memo re-run and RepeatByArray re-evaluate its slots.
        //
        // NOTE: we deliberately do NOT rewrite child ids with version prefixes
        // ("/0/foo" -> "/1/foo") anymore. That hack existed only because createComponent
        // used to REPLACE the MutableState per rebuild, breaking render-slot
        // subscriptions; the slot for "foo" was bound to the stale state, so the id had
        // to change to force a fresh slot. Now that createComponent reuses a STABLE
        // MutableState per id, slots stay subscribed and value changes propagate
        // granularly — no remount, no per-child string churn.
        let currentId = componentId
        while (true) {
            const component = this.getById(currentId)
            if (!component) break

            let props: ComponentCommonOptions = component.props
            // Standard-catalog Swiper/Tabs mutate their props in-place via
            // pushStreamedChild. Clone so @memo detects the new reference and
            // re-executes. The extended-catalog Tabs (ExtendedTabsOptions) extends
            // ComponentCommonOptions and is immutable here — skip the clone.
            if (component.type === "Swiper" || component.type === "Tabs") {
                if (props instanceof CatalogComponentCommonOptions) {
                    props = props.clone()
                }
            }
            const newComponent = new ComponentDefinition(component.type, props)
            if (component.children instanceof ChildrenTemplate) {
                newComponent.children = component.children
            } else {
                // Fresh array reference (copy of the already-mutated children) so the
                // memo sees a changed `children` arg. Child ids are kept verbatim.
                const src = componentChildrenList(component.children)
                const copy: string[] = []
                for (const c of src) copy.push(c)
                newComponent.children = copy
            }

            let componentState = this.components.get(currentId)
            // @SuppressWarnings("implicit-truthiness")
            if (!componentState) {
                componentState = mapGetStringKey(this.components, currentId)
            }
            // @SuppressWarnings("implicit-truthiness")
            if (componentState) {
                componentState.value = newComponent
            }

            // Move to the next parent
            let parentId = this.parents.get(currentId)
            if (parentId === undefined) {
                parentId = mapGetStringKey(this.parents, currentId)
            }
            if (parentId === undefined) break
            currentId = parentId
        }
    }

    detachComponent(id: string, parentId: string, afterId: string | undefined): void {
        let child = this.getById(id);
        if (!child) return;
        let parent = this.getById(parentId);
        if (!parent) return;

        if (afterId !== undefined && afterId.length > 0) {
            // TODO implement me
        } else {
            if (parent.children instanceof ChildrenTemplate) {
                return
            }
            parent.children = componentChildrenList(parent.children).filter(c => c !== id)
        }

        this.parents.delete(id)
    }

    setProperty(id: string, property: string, value: string): void {
        let component = this.getById(id);
        if (!component) return;

        // component.setProperty(property, value)
    }

    setDynamicStringValue(path: string, value: string): void {
        setDynamicValue(this.dynamicValues, path, value)
    }

    setDynamicNumberValue(path: string, value: number): void {
        setDynamicValue(this.dynamicValues, path, value)
    }

    setDynamicBooleanValue(path: string, value: boolean): void {
        setDynamicValue(this.dynamicValues, path, value)
    }

    setDynamicStringListValue(path: string, value: string[]): void {
        setDynamicValue(this.dynamicValues, path, value)
    }

    deleteDynamicValue(path: string): void {
        if (path === "/") {
            // Clear all data model entries
            this.dynamicValues.forEach((state) => state.dispose())
            this.dynamicValues.clear()
        } else {
            let state = this.dynamicValues.get(path)
            // @SuppressWarnings("implicit-truthiness")
            if (state) {
                state.dispose()
                this.dynamicValues.delete(path)
            }
        }
    }

    setServerActionCallback(cb: ServerActionCallback): void {
        this.serverActionCallback = cb
    }

    invokeServerAction(action: ServerAction): void {
        // Open any Modal whose `trigger` matches this event name.
        this.dispatchModalEvent(action.name)
        if (this.serverActionCallback) {
            let resolved = this.resolveServerActionContext(action);
            this.serverActionCallback!(resolved)
        }
    }

    invokeLocalAction(action: LocalAction): void {
        // Execute the function call
        this.callLocalFunction(action.functionCall, action.functionCall.returnType)
    }

    resolveServerActionContext(action: ServerAction): ServerAction {
        // Create new server action by resolving all data bindings
        // to current values, and copying other fields
        const resolvedContext = new Map<string, DynamicValue>()

        // forEach: pair-indexed `entry[0]`/`entry[1]` triggers inserted casts.
        action.context.forEach((value: DynamicValue, key: string): void => {
            if (DynamicTypeChecker.isDataBinding(value)) {
                // Try to resolve the DataBinding to its current value
                const binding = value as DataBinding
                const rawValue = this.dynamicValues.get(binding.path)?.value
                if (rawValue !== undefined) {
                    resolvedContext.set(key, rawValue)
                }
            } else {
                // Literal value, keep as is
                resolvedContext.set(key, value)
            }
        })

        return new ServerAction(action.name, resolvedContext, action.sourceComponentId)
    }

    getById(id: string): ComponentDefinition | undefined {
        // Strip version prefix if present (e.g., "/1/" or "/2/")
        // TODO: This version prefix hack is a workaround for reactive state updates.
        // We need better state management in future that properly tracks component mutations
        // without modifying component IDs with version numbers.
        let actualId = id
        const versionMatch = id.match(VERSIONED_ID)
        // @SuppressWarnings("implicit-truthiness")
        if (versionMatch) {
            actualId = versionMatch[2]!
        }
        const state = this.components.get(actualId)
        // @SuppressWarnings("implicit-truthiness")
        if (state) {
            return state.value
        }
        // Fallback: char-by-char scan (workaround for Panda runtime string interning bug)
        const fallback = mapGetStringKey(this.components, actualId)
        // @SuppressWarnings("implicit-truthiness")
        if (fallback) return fallback.value
        // Lazy-attach miss: reading the version subscribes this slot to
        // component creations, so it re-renders once the id appears.
        this.componentsVersion.value
        return undefined
    }

    getComponentIds(): string[] {
        return Array.from(this.components.keys());
    }

    setLocalVariables(localVarsMap: Map<string, DynamicPrimitiveValue>): void {
        this.localVariables = localVarsMap
    }

    clearLocalVariables(): void {
        this.localVariables = undefined
    }

    getDataModelSummary(): string {
        const parts: string[] = [];
        // forEach: pair-indexed `entry[0]`/`entry[1]` triggers inserted casts.
        this.dynamicValues.forEach((state, path): void => {
            const value = state.value;
            if (value === undefined) return;
            if (value instanceof string) {
                parts.push(`${path}: "${value}"`);
            } else if (value instanceof number) {
                parts.push(`${path}: ${value}`);
            } else if (value instanceof boolean) {
                parts.push(`${path}: ${value}`);
            // @SuppressWarnings("constant-condition")
            } else if (value instanceof Array) {
                // The checker labels this instanceof always-false (its model
                // misses string[] in the union); at runtime it is the array arm.
                parts.push(`${path}: [${value.map(v => `"${v}"`).join(', ')}]`);
            }
        });
        return parts.length > 0 ? parts.join(', ') : 'empty';
    }

    getComponentSummary(): string {
        const parts: string[] = [];
        // forEach: pair-indexed `entry[0]`/`entry[1]` triggers inserted casts.
        this.components.forEach((state: MutableState<ComponentDefinition>, id: string): void => {
            const comp = state.value;
            const typeName = comp.type;
            const childIds = componentChildrenList(comp.children)
            const children = childIds.length > 0
                ? ` children: [${childIds.join(', ')}]` : '';
            parts.push(`${id} (${typeName})${children}`);
        });
        return parts.length > 0 ? parts.join('; ') : 'no components';
    }

    shallowClone(): SurfaceState {
        let state = new SurfaceState()
        state.components = this.components
        state.parents = this.parents
        state.dynamicValues = this.dynamicValues
        state.radioGroupSelections = this.radioGroupSelections
        state.tabIndices = this.tabIndices
        state.modalTriggers = this.modalTriggers
        state.builtinFunctions = this.builtinFunctions
        state.builtinFunctionsExtended = this.builtinFunctionsExtended
        state.serverActionCallback = this.serverActionCallback
        state.customComponents = this.customComponents
        state.theme = this.theme
        state.catalogType = this.catalogType
        state.colorMode = this.colorMode
        state.expressionCache = this.expressionCache
        state.componentsVersionState = this.componentsVersionState
        state.isDisposed = this.isDisposed

        return state
    }

    private get componentsVersion(): MutableState<int> {
        let version = this.componentsVersionState
        if (version === undefined) {
            version = globalMutableState<int>(0)
            this.componentsVersionState = version
        }
        return version
    }
    private disposeStates() {
        disposeContent(this.components.values())
        disposeContent(this.dynamicValues.values())
        // A field read does not stay narrowed across statements; bind it.
        const version = this.componentsVersionState
        if (version !== undefined) {
            version.dispose()
            this.componentsVersionState = undefined
        }
    }

    dispose(): void {
        this.isDisposed = true
        this.disposeStates()
        this.radioGroupSelections.clear()
        this.tabIndices.clear()
        this.modalTriggers.clear()
    }
}

/** Get or create a state entry from the unified dynamicValues map */
function getOrCreateDynamicValue(states: Map<string, MutableState<DynamicPrimitiveValue | undefined>>, key: string, defaultValue: DynamicPrimitiveValue | undefined): DynamicPrimitiveValue | undefined {
    let mutableState = states.get(key)
    // @SuppressWarnings("implicit-truthiness")
    if (!mutableState) {
        mutableState = globalMutableState<DynamicPrimitiveValue | undefined>(defaultValue)
        states.set(key, mutableState)
    }
    return mutableState.value
}

/** Set a value in the unified dynamicValues map */
function setDynamicValue(states: Map<string, MutableState<DynamicPrimitiveValue | undefined>>, key: string, value: DynamicPrimitiveValue): void {
    let state = states.get(key)
    // @SuppressWarnings("implicit-truthiness")
    if (state) {
        state.value = value
    } else {
        states.set(key, globalMutableState<DynamicPrimitiveValue | undefined>(value))
    }
}

// Matches paths with trailing array index, like '/foo/bar/1'
const TRAILING_INDEX_PATTERN = new RegExp(`^(.+)\\/(0|[1-9]\\d*)$`)
const LEADING_DOTS_RE = new RegExp("^\\.+")
const EXPRESSION_CACHE_MAX: int = 256

export interface Command {
    execute(state: SurfaceState): void;
    toJson(): jsonx.JsonElement;
}

export class CreateComponentCommand implements Command {
    type: string
    props: ComponentCommonOptions

    constructor(type: string, props: ComponentCommonOptions) {
        this.type = type
        this.props = props
    }

    execute(state: SurfaceState): void {
        state.createComponent(this.type, this.props)
    }

    toString(): string {
        return `CreateComponentCommand(type=${this.type}, id=${this.props.id})`
    }

    toJson(): jsonx.JsonElement {
        // Create object element
        const obj = new jsonx.JsonElement()
        // Set component type
        obj.setElement("component", jsonx.JsonElement.createString(this.type.toString()))
        // Set id
        obj.setElement("id", jsonx.JsonElement.createString(this.props.id))
        // Add accessibility if present
        if (this.props.accessibility !== undefined) {
            const acc = this.props.accessibility!
            const accObj = new jsonx.JsonElement()
            if (acc.label !== undefined) {
                // For DynamicString, we can't serialize properly, use placeholder
                accObj.setElement("label", jsonx.JsonElement.createString("[DynamicString]"))
            }
            if (acc.description !== undefined) {
                accObj.setElement("description", jsonx.JsonElement.createString("[DynamicString]"))
            }
            // Only add accessibility object if it has properties
            if (accObj.jsonType === jsonx.JsonType.JsonObject) {
                obj.setElement("accessibility", accObj)
            }
        }
        return obj
    }
}

export class SetChildrenTemplateCommand implements Command {
    parentId: string
    templateId: string
    path: string

    constructor(parentId: string, templateId: string, path: string) {
        this.parentId = parentId
        this.templateId = templateId
        this.path = path
    }

    execute(state: SurfaceState): void {
        state.setComponentTemplate(this.parentId, this.templateId, this.path)
    }

    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement("parentId", jsonx.JsonElement.createString(this.parentId))
        obj.setElement("templateId", jsonx.JsonElement.createString(this.templateId))
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        return obj
    }
}
export class AttachComponentCommand implements Command {
    id: string
    parentId: string
    afterId: string | undefined

    constructor(id: string, parentId: string, afterId?: string) {
        this.id = id
        this.parentId = parentId
        this.afterId = afterId
    }

    execute(state: SurfaceState): void {
        state.attachComponent(this.id, this.parentId, this.afterId)
    }

    toString(): string {
        // @SuppressWarnings("implicit-truthiness")
        return `AttachComponentCommand(id="${this.id}", parentId="${this.parentId}"${this.afterId ? `, afterId="${this.afterId}"` : ''})`
    }

    toJson(): jsonx.JsonElement {
        // Create object element
        const obj = new jsonx.JsonElement()
        obj.setElement("id", jsonx.JsonElement.createString(this.id))
        obj.setElement("parentId", jsonx.JsonElement.createString(this.parentId))
        if (this.afterId !== undefined) {
            const afterId = this.afterId as string
            obj.setElement("afterId", jsonx.JsonElement.createString(afterId))
        }
        return obj
    }
}

export class UpdateDynamicStringValueCommand implements Command {
    path: string
    value: string

    constructor(path: string, value: string) {
        this.path = path
        this.value = value
    }

    execute(state: SurfaceState): void {
        state.setDynamicStringValue(this.path, this.value)
    }

    toString(): string {
        return `UpdateDynamicStringValueCommand(path="${this.path}", value="${this.value}")`
    }

    toJson(): jsonx.JsonElement {
        // Create object element with path and value
        const obj = new jsonx.JsonElement()
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        obj.setElement("value", jsonx.JsonElement.createString(this.value))
        return obj
    }
}

export class UpdateDynamicNumberValueCommand implements Command {
    path: string
    value: number

    constructor(path: string, value: number) {
        this.path = path
        this.value = value
    }

    execute(state: SurfaceState): void {
        state.setDynamicNumberValue(this.path, this.value)
    }

    toString(): string {
        return `UpdateDynamicNumberValueCommand(path="${this.path}", value=${this.value})`
    }

    toJson(): jsonx.JsonElement {
        // Create object element with path and value
        const obj = new jsonx.JsonElement()
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        obj.setElement("value", jsonx.JsonElement.createDouble(this.value))
        return obj
    }
}

export class UpdateDynamicBooleanValueCommand implements Command {
    path: string
    value: boolean

    constructor(path: string, value: boolean) {
        this.path = path
        this.value = value
    }

    execute(state: SurfaceState): void {
        state.setDynamicBooleanValue(this.path, this.value)
    }

    toString(): string {
        return `UpdateDynamicBooleanValueCommand(path="${this.path}", value=${this.value})`
    }

    toJson(): jsonx.JsonElement {
        // Create object element with path and value
        const obj = new jsonx.JsonElement()
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        obj.setElement("value", jsonx.JsonElement.createBoolean(this.value))
        return obj
    }
}

export class UpdateDynamicStringListValueCommand implements Command {
    path: string
    value: string[]

    constructor(path: string, value: string[]) {
        this.path = path
        this.value = value
    }

    execute(state: SurfaceState): void {
        state.setDynamicStringListValue(this.path, this.value)
    }

    toString(): string {
        return `UpdateDynamicStringListValueCommand(path="${this.path}", value=[${this.value.length} strings])`
    }

    toJson(): jsonx.JsonElement {
        // Create array element from string values
        const arrayElements = this.value.map((v: string) => jsonx.JsonElement.createString(v))
        const arrayElem = jsonx.JsonElement.createArray(arrayElements)
        // Create object with path and array
        const obj = new jsonx.JsonElement()
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        obj.setElement("value", arrayElem)
        return obj
    }
}

export class DeleteDynamicValueCommand implements Command {
    path: string

    constructor(path: string) {
        this.path = path
    }

    execute(state: SurfaceState): void {
        state.deleteDynamicValue(this.path)
    }

    toString(): string {
        return `DeleteDynamicValueCommand(path="${this.path}")`
    }

    toJson(): jsonx.JsonElement {
        // Create object with path
        const obj = new jsonx.JsonElement()
        obj.setElement("path", jsonx.JsonElement.createString(this.path))
        return obj
    }
}

export function updateState(state: SurfaceState, commands: Command[]): SurfaceState {
    for (const cmd of commands) {
        cmd.execute(state)
    }
    return state.shallowClone()
}

/**
 * VariableResolver that bridges expression evaluation to SurfaceState's DataModel.
 */
class SurfaceStateVariableResolver implements VariableResolver {
    private state: SurfaceState
    private localVars: Map<string, DynamicPrimitiveValue> | undefined

    constructor(state: SurfaceState, localVars?: Map<string, DynamicPrimitiveValue>) {
        this.state = state
        this.localVars = localVars
    }

    resolveVariable(name: string): Value | undefined {
        // Handle $__dataModel.path.to.value
        if (name.startsWith("$__dataModel")) {
            const path = name.substring("$__dataModel".length)
            return this.resolveDataModelPath(path)
        }

        // Handle $__system variables (stubs for Phase 8)
        if (name === "$__widthBreakpoint") {
            return Value.str("md") // default stub
        }
        if (name === "$__colorMode") {
            return Value.str(this.state.colorMode.valueOf())
        }

        // Handle $index, $item (Phase 3 — stubs for now)
        if (name === "$index") return Value.num(0)
        if (name === "$item") return Value.str("")

        let local = this.localVars?.get(name)
        if (local != undefined) {
            return this.dynamicPrimitiveToValue(local)
        }

        return undefined
    }

    resolveJsonPointer(path: string): Value | undefined {
        // Convert /path/to/value to __dataModel.path.to.value
        const dataModelPath = path.startsWith("/") ? path : "/" + path
        return this.resolveDataModelPath(dataModelPath)
    }

    callFunction(name: string, args: Value[]): EvalResult {
        if (name === "size") {
            if (args.length === 0) {
                return EvalResult.ok(Value.num(0))
            }
            // Try to resolve the arg as an array path
            const argValue = args[0]
            if (argValue.isString()) {
                let str = argValue.value as string
                // Convert dotted path ($__dataModel.user) to slash path (/user)
                if (str.startsWith("$__dataModel")) {
                    str = str.substring("$__dataModel".length)
                }
                // Normalize: ".user" → "/user", ".profile.tags" → "/profile/tags"
                if (str.startsWith(".")) str = str.substring(1)
                str = str.split(".").join("/")
                if (!str.startsWith("/")) str = "/" + str
                return this.resolveArrayLength(str)
            } else if (argValue.isStringList()) {
                return EvalResult.ok(Value.num((argValue.value as string[]).length))
            }
            // If it's already a value, check if it's an array length
            return EvalResult.ok(Value.num(0))
        }
        return EvalResult.fail(`Unknown function: ${name}`)
    }

    private resolveDataModelPath(path: string): Value | undefined {
        // Strip $__dataModel prefix or ensure leading /
        let lookupPath = path
        if (!lookupPath.startsWith("/")) {
            lookupPath = "/" + lookupPath.replace(LEADING_DOTS_RE, "")
        }

        const value = this.state.resolveDynamicValueNonMemo(new DataBinding(lookupPath), DynamicType.AnyType)
        if (value != undefined) {
            return this.dynamicPrimitiveToValue(value)
        }
        return undefined
    }

    private resolveArrayLength(path: string): EvalResult {
        // Check if the path has a $$length entry (set by parser for arrays)
        const lengthPath = path.endsWith("/") ? path + "$$length" : path + "/$$length"
        // $$length is stored as a number — try number resolution first
        const lenNum = this.state.resolveDynamicValueNonMemo(
            new DataBinding(lengthPath), DynamicType.NumberType)
        if (lenNum !== undefined) {
            return EvalResult.ok(Value.num(lenNum as number))
        }
        return EvalResult.ok(Value.num(0))
    }

    private dynamicPrimitiveToValue(value: DynamicPrimitiveValue): Value | undefined {
        if (DynamicTypeChecker.isString(value)) {
            return Value.str(value as string)
        } else if (DynamicTypeChecker.isStringArray(value)) {
            const list = DynamicTypeChecker.asStringArray(value)
            return list === undefined ? undefined : Value.strList(list)
        } else if (DynamicTypeChecker.isBoolean(value)) {
            return Value.bool(value as boolean)
        } else if (DynamicTypeChecker.isNumber(value)) {
            return Value.num(value as number)
        }
        return undefined
    }
}


const CURRENT_DYNAMIC_VALUE_RESOLVER_NAME: string = "arktsx.ui.a2ui.currentDynamicValueResolver"
const CURRENT_SURFACE_STATE_NAME: string = "arktsx.ui.a2ui.currentSurfaceState"
const CURRENT_BASE_DYNAMIC_VALUE_PATH: string = "arktsx.ui.a2ui.currentBaseDynamicValuePath"

// Default resolver for when A2UI components are used outside WebSocket context
const DEFAULT_RESOLVER: DynamicValueResolver = new MockResolver()

@memo
export function provideSurfaceState(surfaceState: SurfaceState, @memo content: () => void): void {
    contextLocalScope(CURRENT_SURFACE_STATE_NAME, surfaceState) {
        provideDynamicValueResolver(surfaceState, content)
    }
}

@memo
export function provideMockDynamicValueResolver(@memo content: () => void): void {
    provideSurfaceState(new SurfaceState(), content)
}

@memo
export function MockSurface(@memo content: () => void): void {
    provideMockDynamicValueResolver(content)
}

@memo
export function provideDynamicValueResolver(resolver: DynamicValueResolver, @memo content: () => void): void {
    contextLocalScope(CURRENT_DYNAMIC_VALUE_RESOLVER_NAME, resolver, content)
}

/**
 * Sets the base path for resolving data bindings in template components and provides new dynamic value resolver.
 * If given path is relative, it is resolved over the current base path.
 */
@memo
export function provideBaseDynamicValuePath(path: string, @memo content: () => void): void {
    let resolver = currentDynamicValueResolver()
    let newResolver = resolver.withBasePath(path)
    if (resolver == newResolver) {
        content()
    } else {
        provideDynamicValueResolver(newResolver, content)
    }
}

@memo
export function currentSurfaceState(): SurfaceState {
    return contextLocalValue<SurfaceState>(CURRENT_SURFACE_STATE_NAME)
}

@memo
export function currentDynamicValueResolver(): DynamicValueResolver {
    // contextLocalValue never returns undefined here (the linter agrees), so
    // the ?? DEFAULT_RESOLVER fallback could never fire — dropped.
    return contextLocalValue<DynamicValueResolver>(CURRENT_DYNAMIC_VALUE_RESOLVER_NAME)
}

// /**
//  * Returns the base path for resolving data bindings in template components. Returned path is always absolute
//  */
// @memo
// export function currentBaseDynamicValuePath(): string {
//     return contextLocal<string>(CURRENT_BASE_DYNAMIC_VALUE_PATH)?.value ?? "/"
// }

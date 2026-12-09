/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
 * @file Defines the Type for ArkTS
 * @kit ArkTS
 */

package arkruntime;

export native function getInstanceFieldByNameInternal(cls: Type, name: string, publicOnly: boolean): reflect.InstanceField | undefined
export native function getInstanceFieldsInternal(cls: Type, publicOnly: boolean): FixedArray<reflect.InstanceField>

/**
 * Type used to describe runtime types
 * @syscap SystemCapability.Utils.Lang
 * @FaAndStageModel
 */
export final class Type {
    private name: string | undefined
    private superClass: Type | undefined
    private linker: Linker | undefined
    private flags: int
    private typeMetaData: long
    private methodsNum: int

    // The primitive constants use a placeholder until initializeStatics installs the VM roots.
    /**
     * Store Type of boolean primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_BOOLEAN: Type = Type.from<undefined>()

    /**
     * Store Type of byte primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_BYTE: Type = Type.from<undefined>()

    /**
     * Store Type of byte primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_CHAR: Type = Type.from<undefined>()

    /**
     * Store Type of short primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_SHORT: Type = Type.from<undefined>()

    /**
     * Store Type of int primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_INT: Type = Type.from<undefined>()

    /**
     * Store Type of long primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_LONG: Type = Type.from<undefined>()

    /**
     * Store Type of float primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_FLOAT: Type = Type.from<undefined>()

    /**
     * Store Type of double primitive type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_DOUBLE: Type = Type.from<undefined>()

    /**
     * Store Type of number primitive type (same as double)
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_NUMBER: Type = Type.from<undefined>()

    /**
     * Store Type of void type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_VOID: Type = Type.from<undefined>()

    /**
     * Store Type of primitive never type
     * @type { Type }
     * @readonly
     * @static
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public static readonly PRIMITIVE_NEVER: Type = Type.from<undefined>()

    static {
        Type.initializeStatics()
    }

    private constructor() { throw new Error("Type constructor called") }
    private native getNameInternal(): string
    private native getLinkerInternal(): Linker | undefined

    /**
     * Get the name of a class in assembly
     *
     * @returns { string } return class name
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getName(): string {
        if (this.name === undefined) {
            this.name = this.getNameInternal()
        }
        return this.name!
    }

    /**
     * Get the super class of a class
     *
     * @returns { Type | undefined } return the super class
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getSuper(): Type | undefined {
        return this.superClass
    }

    /**
     * Check if this class is a subtype of another class.
     *
     * @param { Type } other The class to check against.
     * @returns { boolean } Returns true if this class is a subtype of the other class, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native final isSubtypeOf(other: Type): boolean

    /**
     * Get the runtime linker associated with this class.
     *
     * @returns { Linker } the runtime linker for this class
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getLinker(): Linker {
        if (this.linker == undefined) {
            const linker = this.getLinkerInternal()
            this.linker = linker ?? getBootLinker()
        }
        return this.linker!
    }

    /**
     * Check if this class represents a namespace.
     *
     * @returns { boolean } true if this class is a namespace, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     */
    public native isNamespace(): boolean;

    public getNamespace(): Type | undefined {
        throw new Error("not implemented")
    }
    /**
     * Get the component type of this class if it is a fixed array.
     *
     * @returns { Type | undefined } the component type of the fixed array, or undefined if this class is not a fixed array.
     * @syscap SystemCapability.Utils.Lang
     */
    public native getFixedArrayComponentType(): Type | undefined

    /**
     * Get the interfaces implemented by this class.
     *
     * @returns { FixedArray<Type> } a fixed array of interfaces implemented by the class.
     * @syscap SystemCapability.Utils.Lang
     */
    public native getInterfaces(): FixedArray<Type>

    /**
     * Invoke class initializer once if class is not initialized.
     *
     * @syscap SystemCapability.Utils.Lang
     */
    public native initialize(): void

    private static native ofObject(obj: Object): Type

    /**
     * Get the class of an object of any type.
     *
     * @param { Any } obj The object to get the class from.
     * @returns { Type | undefined } the class of the object, or undefined if the object is not a class instance.
     * @static
     * @syscap SystemCapability.Utils.Lang
     */
    public static ofAny(obj: Any): Type | undefined {
        if (obj instanceof Object) {
            return Type.of(obj as Object)
        }
        if (obj === null) {
            return Type.from<null>()
        }
        return undefined
    }

    /**
     * Get the class of an object.
     *
     * @param { Object | null } obj The object to get the class from.
     * @returns { Type } the class of the object.
     * @static
     * @syscap SystemCapability.Utils.Lang
     */
    public static of(obj: Object | null): Type {
        if (obj instanceof Object) {
            return Type.ofObject(obj)
        }
        return Type.from<null>()
    }

    public static from<T>(): Type {
        //should never be executed
        throw new InternalError("Type.from call will be casted by frontend")
    }
    /**
     * Get current class.
     *
     * @returns { Type } the current class.
     * @static
     * @syscap SystemCapability.Utils.Lang
     */
    public static native current(): Type

    /**
     * Get class of caller.
     *
     * @returns { Type | undefined } the class of the caller, or undefined if there is no caller managed frame.
     * @static
     * @syscap SystemCapability.Utils.Lang
     */
    public static native ofCaller(): Type | undefined
    /**
     * Create a new instance of this class and invokes its public parameterless constructor.
     *
     * @returns { Object } a new instance of this class.
     * @throws { Error } if the class is not instantiable or does not have a public default constructor.
     * @throws { Error } if class was not previously initialized and initialization fails.
     * @throws { Error } if constructor throws.
     * @throws { OutOfMemoryError } if there is not enough memory to allocate the object.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native createInstance(): Object

    public native getDescriptor(): string
    /**
     * Check if this class is an enum.
     *
     * @returns { boolean } true if this class is an enum, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native isEnum(): boolean
    /**
     * Check if this class is an interface.
     *
     * @returns { boolean } true if this class is an interface, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native isInterface(): boolean
    /**
     * Check if this class is a fixed array.
     *
     * @returns { boolean } true if this class is a fixed array, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native isFixedArray(): boolean

    /**
     * Check if this class is a union type.
     *
     * @returns { boolean } true if this class is a union type, false otherwise.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native isUnion(): boolean

    /**
     * Get instance methods (including default methods from implemented interfaces) declared in the class.
     *
     * @returns { FixedArray<reflect.InstanceMethod> } a fixed array of instance methods.
     * @syscap SystemCapability.Utils.Lang
     */
    public getInstanceMethods(): FixedArray<reflect.InstanceMethod> {
        return this.getInstanceMethodsInternal(true)
    }

    /**
     * Look up a instance method (including default methods from implemented interfaces) among the methods
     * declared in the class.
     *
     * @param { string } name The method name to search for.
     * @param { FixedArray<Type> | undefined } [ signature ] Array of parameter classes defining the method signature.
     * @returns { reflect.InstanceMethod | undefined } the found instance method, or undefined if not found.
     * @throws { Error } When signature is omitted and multiple overloads exist
     * @syscap SystemCapability.Utils.Lang
     */
    public getInstanceMethod(name: string, signature?: FixedArray<Type>): reflect.InstanceMethod | undefined {
        // The native lookup reads each slot as a Type, including for arrays
        // supplied through unchecked casts. Validate the elements before passing them to the VM.
        if (signature !== undefined) {
            for (let i = 0; i < signature.length; ++i) {
                signature[i]
            }
        }
        return this.getInstanceMethodInternal(name, signature, true)
    }

    /**
     * Get static methods declared in the class.
     *
     * @returns { FixedArray<reflect.StaticMethod> } a fixed array of static methods.
     * @syscap SystemCapability.Utils.Lang
     */
    public getStaticMethods(): FixedArray<reflect.StaticMethod> {
        if (this.isInterface()) {
            return []
        }
        return this.getStaticMethodsInternal(true)
    }

    /**
     * Look up a static method among the methods declared in the class.
     *
     * @param { string } name The method name to search for.
     * @param { FixedArray<Type> | undefined } [ signature ] Array of parameter classes defining the method signature.
     * @returns { reflect.StaticMethod | undefined } the found static method, or undefined if not found.
     * @throws {Error} When signature is omitted and multiple overloads exist
     * @syscap SystemCapability.Utils.Lang
     */
    public getStaticMethod(name: string, signature?: FixedArray<Type>): reflect.StaticMethod | undefined {
        let methods = this.getStaticMethods()
        if (methods.length == 0) {
            return undefined
        }
        if (signature == undefined) {
            return Type.findStaticMethodByNameUnchecked(methods, name)
        }
        return Type.findStaticMethodBySignatureUnchecked(methods, name, signature)
    }

    /**
     * Get instance fields declared in the class.
     *
     * @returns { FixedArray<reflect.InstanceField> } a fixed array of instance fields.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getInstanceFields(): FixedArray<reflect.InstanceField> {
        if (this.isInterface()) {
            return []
        }
        return getInstanceFieldsInternal(this, true)
    }

    /**
     * Look up a instance field by name among the fields declared in this class.
     *
     * @param { string } name The field name to search for.
     * @returns { reflect.InstanceField | undefined } the found instance field, or undefined if not found.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getInstanceField(name: string): reflect.InstanceField | undefined {
        return getInstanceFieldByNameInternal(this, name, true)
    }

    /**
     * Get static fields declared in this class.
     *
     * @returns { FixedArray<reflect.StaticField> } a fixed array of static fields.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getStaticFields(): FixedArray<reflect.StaticField> {
        if (this.isInterface()) {
            return []
        }
        return this.getStaticFieldsInternal(true)
    }

    /**
     * Look up a static field by name among the fields declared in this class.
     *
     * @param { string } name The field name to search for.
     * @returns { reflect.StaticField | undefined } the found static field, or undefined if not found.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getStaticField(name: string): reflect.StaticField | undefined {
        return this.getStaticFieldByNameInternal(name, true)
    }

    /**
     * Get all constructors of a class.
     *
     * @returns { FixedArray<reflect.Constructor> } a fixed array of constructors.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getConstructors(): FixedArray<reflect.Constructor> {
        return this.getConstructorsInternal(true)
    }

    /**
     * Get all constituent types of a union class.
     *
     * @returns { FixedArray<Type> | undefined } a fixed array of constituent types,
     * or undefined if this is not a union class.
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public getUnionConstituentTypes(): FixedArray<Type> | undefined {
        if (!this.isUnion()) {
            return undefined
        }
        return this.getUnionConstituentTypesInternal()
    }

    /**
     * Check the class is final
     *
     * @returns { boolean } true if the class is fianl
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native isFinal(): boolean

    /**
     * Check the class is abstract
     *
     * @returns { boolean } true if the class is abstract
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native isAbstract(): boolean

    /**
     * Check if class is primitive type
     *
     * @returns { boolean } true if the class corresponds to a primitive type
     * @syscap SystemCapability.Utils.Lang
     * @FaAndStageModel
     */
    public native isPrimitive(): boolean

    // NOTE(kurnevichstanislav): squash two implementations into one after #31016 is fixed.
    private static findStaticMethodByNameUnchecked(
        methods: FixedArray<reflect.StaticMethod>,
        name: string
    ): reflect.StaticMethod | undefined {
        let candidate: reflect.StaticMethod | undefined = undefined

        for (let method of methods) {
            if (method.getName() == name) {
                if (candidate != undefined) {
                    throw new Error(`Found two methods with the same name '${name}'. Please specify signature.`)
                }
                candidate = method
            }
        }
        return candidate
    }

    // NOTE(kurnevichstanislav): squash two implementations into one after #31016 is fixed.
    private static findStaticMethodBySignatureUnchecked(
        methods: FixedArray<reflect.StaticMethod>,
        name: string,
        signature: FixedArray<Type>
    ): reflect.StaticMethod | undefined {
        for (let method of methods) {
            if (method.getName() == name && Type.compareSignatureStatic(method, signature)) {
                return method
            }
        }
        return undefined
    }

    // NOTE(kurnevichstanislav): squash two implementations into one after #31016 is fixed.
    private static compareSignatureStatic(method: reflect.StaticMethod, signature: FixedArray<Type>): boolean {
        if (method.getParametersNum() != signature.length) {
            return false
        }
        for (let idx = 0; idx < signature.length; ++idx) {
            if (method.getParameterType(idx) != signature[idx]) {
                return false
            }
        }
        return true
    }

    private native getInstanceMethodsInternal(publicOnly: boolean): FixedArray<reflect.InstanceMethod>
    private native getInstanceMethodInternal(name: string, signature: FixedArray<Type> | undefined, publicOnly: boolean): reflect.InstanceMethod | undefined
    private native getStaticMethodsInternal(publicOnly: boolean): FixedArray<reflect.StaticMethod>
    private native getStaticFieldsInternal(publicOnly: boolean): FixedArray<reflect.StaticField>
    private native getStaticFieldByNameInternal(name: string, publicOnly: boolean): reflect.StaticField | undefined
    private native getConstructorsInternal(publicOnly: boolean): FixedArray<reflect.Constructor>
    private native getUnionConstituentTypesInternal(): FixedArray<Type>
    private native static initializeStatics(): void
}

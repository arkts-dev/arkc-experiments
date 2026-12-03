/**
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
 * @file Defines the deepcopy for ArkTS
 * @kit ArkTS
 */


package std.core;

/**
 * Defines Cloneable interface
 *
 * @interface Cloneable
 * @syscap SystemCapability.Utils.Lang
 * @FaAndStageModel
 */
export interface Cloneable {
	/**
	 * Clone an object
	 *
	 * @returns { Cloneable }
	 * @syscap SystemCapability.Utils.Lang
	 * @FaAndStageModel
	 */
	clone(): Cloneable;
}

/**
 * deepcopy can be used to copy a instance deeply, like builtins types, class with
 * default constructor. If the instance is or contain a class without default
 * constructor, `Cloneable` can be used to help to implement copying deeply. At the
 * same time, DeepCopy supports cloning of subclasses that inherit from the parent
 * class provided that the clone method needs to be overridden and if the clone method
 * is not overridden in the parent and child classes an error will be thrown at runtime
 *
 * @param { T | null | undefined } src - Data that requires deep copying
 * @param { int } [depth] - The maximum depth for recursive replication. The default value is -1,
 *     indicating that all nested types will undergo deep copying
 * @returns { T | null | undefined }
 * @syscap SystemCapability.Utils.Lang
 * @FaAndStageModel
 */
export function deepcopy<T>(src: T | null | undefined, depth: int = -1): T | null | undefined {
	const maxDepth = (depth == -1) ? Int.MAX_VALUE : depth
	return new DeepCloner().clone<T>(src, maxDepth)
}

type Types = reflect.internals.Types
type ObjectEntryType = [reflect.InstanceField, Any] | null | undefined

class DeepCloner {
    // TODO #33602: replace with const enum
	//private static readonly OBJ_ENTRY_FIELD: int = 0
	//private static readonly OBJ_ENTRY_VALUE: int = 1

	private copies = new Map<Object, Object>()

	clone<T>(src: T | null | undefined, depth: int): T | null | undefined {
		if (src === null) {
			return null
		} else if (src === undefined) {
			return undefined
		} else if (src instanceof String) {
			// strings are immutable, cloning reference is enough here
			// because source string instance can't be changed through the cloned reference
            // @SuppressWarnings("W369037")
			return src as T
		} else if (src instanceof Boolean) {
            // @SuppressWarnings("W369037")
			return new Boolean(src) as T
		} else if (src instanceof Byte) {
            // @SuppressWarnings("W369037")
			return new Byte(src) as T
		} else if (src instanceof Char) {
            // @SuppressWarnings("W369037")
			return new Char(src) as T
		} else if (src instanceof Short) {
            // @SuppressWarnings("W369037")
			return new Short(src) as T
		} else if (src instanceof Int) {
            // @SuppressWarnings("W369037")
			return new Int(src) as T
		} else if (src instanceof Long) {
            // @SuppressWarnings("W369037")
			return new Long(src) as T
		} else if (src instanceof Float) {
            // @SuppressWarnings("W369037")
			return new Float(src) as T
		} else if (src instanceof Double) {
            // @SuppressWarnings("W369037")
			return new Double(src) as T
		} else if (src instanceof BaseEnum) {
            // @SuppressWarnings("W369037")
			return src as T
		} else if (src instanceof Date) {
            // @SuppressWarnings("W369037")
			return new Date(src) as T
		} else {
			const existingCopy = this.copies.get(src as Object)
			if (existingCopy !== undefined) {
                // @SuppressWarnings("W369037")
				return existingCopy as T
			}

			if (depth <= 0) {
				return src
			}

			if (src instanceof Array) {
                // @SuppressWarnings("W369037")
				return this.cloneDynamicArray(src, depth - 1) as T
			} else if (src instanceof Set) {
                // @SuppressWarnings("W369037")
				return this.cloneSet(src, depth - 1) as T
			} else if (src instanceof Map) {
                // @SuppressWarnings("W369037")
				return this.cloneMap(src, depth - 1) as T
			} else if (src instanceof Function) {
                // @SuppressWarnings("W369037")
				return src as T
			} else if (src instanceof Object) {
				const srcType = Class.of(src)
				const component = srcType.getFixedArrayComponentType()
				if (component !== undefined) {
					// @SuppressWarnings("W369037")
					return this.cloneFixedArray(src, component, depth - 1) as T
				}
				// @SuppressWarnings("W369037")
				return this.cloneObject(src, srcType, depth - 1) as T
			} else {
				throw new Error("unsupported source object type: " + Class.ofAny(src)?.getName())
			}
		}
	}

	private getEmptyConstructor(type: Class): reflect.Constructor | undefined {
		for (const ctor of type.getConstructors()) {
			if (ctor.getParametersNum() == 0) {
				return ctor
			}
		}
		return undefined
	}

	private hasOverrideClone(type: Class): boolean {
		for (const method of type.getInstanceMethods()) {
			if (method.getName() == "clone") {
				return true
			}
		}
		return false
	}

	private getObjectEntries(obj: Object): ObjectEntryType[] {
		const entries = new Array<ObjectEntryType>()

		let cls = Class.of(obj)
	    const classHierarchy = new Array<Class>()
	    while (cls.getSuper() !== undefined) {
	        classHierarchy.push(cls)
	        cls = cls.getSuper()!
	    }

	    const classHierarchyLength = classHierarchy.length
	    for (let i = classHierarchyLength - 1; i >= 0; i--) {
	        const currentCls = classHierarchy[i]
	        const clsFields = currentCls.getInstanceFields()
	        for (const field of clsFields) {
	            const entry: ObjectEntryType = [field, field.getValue(obj)]
	            entries.push(entry)
	        }
	    }

		return entries
	}

	private cloneObject(obj: Object, objType: Class, depth: int): Object {
		if (obj instanceof Cloneable) {
			if (this.hasOverrideClone(objType)) {
				let objClone = obj as Cloneable
				return objClone.clone()
			}
			throw new Error(`class ${objType.getName()} doesn't override clone`)
		}

		const emptyCtor = this.getEmptyConstructor(objType)
		if (emptyCtor === undefined) {
			throw new Error(`class ${objType.getName()} doesn't have default constructor`)
		}

		// this won't work for strings due to string special constructor mechanics
		// but string instance cloning is not handled here
		const objCopy = emptyCtor.createInstance() as object
		this.copies.set(obj, objCopy)

		const objEntries = this.getObjectEntries(obj)
		for (const objEntry of objEntries) {
		    // TODO #33602: replace with const enum
			const field = objEntry![/*DeepCloner.OBJ_ENTRY_FIELD*/0]
			const fieldValCopy = this.clone<Object>(objEntry![/*DeepCloner.OBJ_ENTRY_VALUE*/1] as (Object | undefined), depth)
			const fieldValCopyType = Class.ofAny(fieldValCopy)

			if (fieldValCopyType !== undefined && reflect.internals.Types.isAssignableFrom(field.getType(), fieldValCopyType)) {
				field.setValue(objCopy, fieldValCopy)
			}
		}

		return objCopy
	}

	private cloneFixedArray(src: Object, component: Class, depth: int): Object {
		if (component.isPrimitive()) {
			const copy = DeepCloner.copyValueArray(src)
			this.copies.set(src, copy)
			return copy
		}

		const array = src as FixedArray<Any>
		const copy = reflect.internals.createFixedArray(component, array.length) as FixedArray<Any>
		this.copies.set(src, copy)
		if (Types.isPrimitiveType(component) || Types.isCharType(component) || component === Class.from<string>()) {
			copyTo(array, copy, 0, 0, array.length)
		} else {
			for (let i = 0; i < array.length; ++i) {
				copy[i] = this.clone<Any>(array[i], depth)
			}
		}
		return copy
	}

	private static copyValueArray(src: Object): Object {
		if (src instanceof ValueArray<boolean>) {
			return slice(src, 0)
		}
		if (src instanceof ValueArray<byte>) {
			return slice(src, 0)
		}
		if (src instanceof ValueArray<char>) {
			return slice(src, 0)
		}
		if (src instanceof ValueArray<short>) {
			return slice(src, 0)
		}
		if (src instanceof ValueArray<int>) {
			return slice(src, 0)
		}
		if (src instanceof ValueArray<long>) {
			return slice(src, 0)
		}
		if (src instanceof ValueArray<float>) {
			return slice(src, 0)
		}
		if (src instanceof ValueArray<double>) {
			return slice(src, 0)
		}
		throw new TypeError("Unsupported primitive array type " + Class.of(src).getName())
	}

	private cloneDynamicArray<E>(array: Array<E>, depth: int): Array<E> {
		const arrayCopy = new Array<E>()
		this.copies.set(array, arrayCopy)

		array.forEach((elem: E) => {
			const elemCopy = this.clone<E>(elem, depth)
             // @SuppressWarnings("W369037")
		 	arrayCopy.push(elemCopy as E)
		})

		return arrayCopy
	}

	private cloneSet<E>(set: Set<E>, depth: int): Set<E> {
		const setCopy = new Set<E>()
		this.copies.set(set, setCopy)

		set.forEach((elem: E) => {
			const elemCopy = this.clone<E>(elem, depth)
            // @SuppressWarnings("W369037")
			setCopy.add(elemCopy as E)
		})

		return setCopy
	}

	private cloneMap<K, V>(map: Map<K, V>, depth: int): Map<K, V> {
		const mapCopy = new Map<K, V>()
		this.copies.set(map, mapCopy)

		map.forEach((val: V, key: K) => {
            // @SuppressWarnings("W369037")
			const keyCopy: K = this.clone<K>(key, depth) as K
            // @SuppressWarnings("W369037")
			const valCopy: V = this.clone<V>(val, depth) as V

			mapCopy.set(keyCopy, valCopy)
		})

		return mapCopy
	}
}

/*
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

package arkruntime;

/**
 * Base class for VM class loading. The loading operations are final:
 * subclasses of AbcLinker inherit its loading policy and cannot replace it.
 * Use BootLinker, AbcLinker, or InMemoryAbcLinker to supply a linker context.
 * A direct subclass without a VM loading context cannot be instantiated.
 */
export abstract class Linker {
    private classLinkerCtxPtr: long

    protected constructor() {
        this.initializeContext()
    }

    /**
     * Searches the already loaded class in this linker's context.
     *
     * @param clsName name of the class.
     *
     * @returns Type if it was found, undefined otherwise.
     */
    public final native findLoadedClass(clsName: string): Type | undefined

    /**
     * Resolves a named class through this linker's loading policy.
     * ABC linkers can also return already loaded array and union types through
     * delegation, but they do not construct application array or union types
     * by name. The boot linker can resolve synthetic types of boot classes.
     *
     * @param clsName name of the class.
     *
     * @param init indicator whether class must be initialized.
     *
     * @returns The found class.
     *
     * @throws LinkerClassNotFoundError if the class was not found or errors happened during class initialization.
     */
    public final loadClass(clsName: string, init: boolean = false): Type {
        const optClass = this.loadClassSafe(clsName, init)
        // @SuppressWarnings("implicit-truthiness")
        if (optClass) {
            return optClass
        }
        throw new LinkerClassNotFoundError(clsName)
    }


    /**
     * Find not yet loaded class and load it into this linker.
     *
     * @param clsName name of the class.
     *
     * @param init indicator whether class must be initialized.
     *
     * @returns Type if it was found, undefined otherwise.
     *
     * @throws errors happened during class initialization.
     */
    protected final native findAndLoadClass(clsName: string, init: boolean): Type | undefined

    /**
     * Version of loadClass which does not throw LinkerClassNotFoundError.
     */
    protected final loadClassSafe(clsName: string, init: boolean): Type | undefined {
        let optClass = this.findLoadedClass(clsName)
        // @SuppressWarnings("implicit-truthiness")
        if (optClass) {
            if (init) {
                // No-op if class is already initialized
                optClass.initialize()
            }
            return optClass
        }
        return this.findAndLoadClass(clsName, init)
    }

    /**
     * Initialization of runtime internal structs.
     */
    private native initializeContext(): void
}

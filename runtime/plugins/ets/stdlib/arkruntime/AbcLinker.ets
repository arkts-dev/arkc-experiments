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

module arkruntime part

/**
 * @class ABC files based Linker.
 */
export class AbcLinker extends Linker {
    private readonly parentLinker: Linker
    private abcFiles: FixedArray<AbcFile | undefined>
    private readonly sharedLibraryLoaders: FixedArray<AbcLinker | undefined>

    public constructor(parentLinker: Linker | undefined, paths: string[]) {
        super()
        this.parentLinker = parentLinker ?? getBootLinker()
        this.abcFiles = new FixedArray<AbcFile | undefined>(paths.length)
        this.sharedLibraryLoaders = []
        for (let i = 0; i < paths.length; i++) {
            this.abcFiles[i] = AbcFile.loadAbcFile(this, paths[i])
        }
    }

    public constructor(parentLinker: Linker | undefined, paths: string[], sharedLibraryLoaders: AbcLinker[]) {
        super()
        this.parentLinker = parentLinker ?? getBootLinker()
        this.abcFiles = new FixedArray<AbcFile | undefined>(paths.length)
        this.sharedLibraryLoaders = new FixedArray<AbcLinker | undefined>(sharedLibraryLoaders.length)
        for (let i = 0; i < sharedLibraryLoaders.length; i++) {
            this.sharedLibraryLoaders[i] = sharedLibraryLoaders[i]
        }
        for (let i = 0; i < paths.length; i++) {
            this.abcFiles[i] = AbcFile.loadAbcFile(this, paths[i])
        }
    }

    /**
     * Adds new ABC files in the linker's context.
     *
     * @param paths to new ABC files.
     *
     * @throws errors happened on loading ABC file.
     */
    public addAbcFiles(paths: string[]): void {
        const loadedFiles : FixedArray<AbcFile | undefined> =
            new FixedArray<AbcFile | undefined>(paths.length)
        let count = 0
        for (let i = 0; i < paths.length; i++) {
            const file = AbcFile.loadAbcFile(this, paths[i])
            // @SuppressWarnings("implicit-truthiness")
            if (file) {
                loadedFiles[count] = file
                count++
            } else {
                // NOTE: Skipping invalid path as a temporary workaround, should throw an exception instead
                console.error("Failed to load ABC file: " + paths[i])
            }
        }
        const newFiles : FixedArray<AbcFile | undefined> = 
            new FixedArray<AbcFile | undefined>(count)
        for (let i = 0; i < count; i++) {
            newFiles[i] = loadedFiles[i]
        }
        this.addAbcFiles(newFiles)
    }

    /**
     * Adds new ABC files in the linker's context.
     *
     * @param newFiles ABC files loaded into current context.
     */
    protected final native addAbcFiles(newFiles: FixedArray<AbcFile | undefined>): void
}

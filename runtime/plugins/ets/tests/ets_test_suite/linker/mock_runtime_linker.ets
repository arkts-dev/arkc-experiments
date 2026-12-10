/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import { AbcLinker, LinkerMethodConflictError } from "arkruntime";

function getAppFilesList(): string[] {
    let procManager = new StdProcess.ProcessManager();
    const abcFiles = procManager.getEnvironmentVar("APP_ABC_FILES");
    arktest.assertLT(0, abcFiles.length, "this test must have additional abc files")
    return abcFiles.split(":");
}

function main() {
    const paths = getAppFilesList()
    const path = new StdProcess.ProcessManager().getEnvironmentVar("CUSTOM_LINKER_ABC")
    arktest.assertLT(0, path.length)
    const ownLinker = new AbcLinker(undefined, [path])
    arktest.expectThrow(() => { ownLinker.loadClass("mock_runtime_linker.MockAbcRuntimeLinker", false) },
        (e) => e instanceof LinkerMethodConflictError && e.message.startsWith("Method overrides final method")
    )
    arktest.assertEQ(ownLinker.findLoadedClass("mock_runtime_linker.MockAbcRuntimeLinker"), undefined)

    const linker = new AbcLinker(undefined, paths)
    const cls = linker.loadClass("app.ETSGLOBAL")
    const result = cls.getStaticMethod("app")!.invoke()
    arktest.assertEQ(result, "original type")
}

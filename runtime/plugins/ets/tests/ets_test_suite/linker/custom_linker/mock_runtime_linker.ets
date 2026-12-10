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

import { AbcLinker, Type } from "arkruntime";

class MockAbcRuntimeLinker extends AbcLinker {
    private originalToMock: Map<string, string>

    constructor(paths: string[], originalToMock: Map<string, string>) {
        super(undefined, paths)
        this.originalToMock = originalToMock
    }

    protected final findAndLoadClass(clsName: string, init: boolean): Type | undefined {
        const mockName = this.originalToMock.get(clsName)
        return super.findAndLoadClass(mockName ?? clsName, init)
    }
}

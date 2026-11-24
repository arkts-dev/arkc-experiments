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

function fail(): never { throw new Error("stopped"); }
function ignore(value: Any): void {}
function mustThrow(action: () => void): void {
    arktest.expectError(action, new Error("stopped"));
}
function main() {
    mustThrow(() => { let value: never = fail(); });
    mustThrow(() => { ignore(fail()); });
    mustThrow(() => {
        try { throw new Error("stopped"); } catch (error) {
            if (true) { throw new Error("stopped"); }
            return;
        }
    });
    mustThrow(() => {
        try {
            if (false) { return; }
            throw new Error("stopped");
        } catch (error) { throw new Error("stopped"); }
    });
}

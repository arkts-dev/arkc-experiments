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

// An unrepresented branch fact must not become an invented Never expression
// type. Both arms remain type-checked even when this particular test is redundant.
function typeTestFallback(error: Error): int {
    if (error == undefined || error instanceof Error) {
        return 1;
    } else {
        return error!.toString().length;
    }
}

function main(): void {
    arktest.assertEQ(typeTestFallback(new Error("checked")), 1);
}

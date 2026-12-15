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

enum Code { Zero = 0 }

function fallback(x: Code | undefined): Code {
    return x || Code.Zero;
}

function both(x: Code): string {
    return x && "done";
}

function missing(x: Code | undefined): undefined {
    if (!x) { return x; }
    throw new Error();
}

function main() {
    arktest.assertTrue(fallback(undefined) === Code.Zero);
    arktest.assertEQ(both(Code.Zero), "done");
    arktest.assertTrue(missing(undefined) === undefined);
}

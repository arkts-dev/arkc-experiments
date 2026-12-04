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

class Link<T> {
    next: T;
    constructor(next: T) { this.next = next; }
}

type Chain = Link<Chain> | string | undefined;

function text(x: Chain): string {
    if (x !== undefined && typeof x === "string") { return x; }
    return "";
}

function main() {
    arktest.assertEQ(text("leaf"), "leaf");
    arktest.assertEQ(text(new Link<Chain>("leaf")), "");
    arktest.assertEQ(text(undefined), "");
}

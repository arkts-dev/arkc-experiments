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

class Reader<T> {
    private item: T;
    constructor(item: T) { this.item = item; }
    read(x: Reader<T>): string { return "other"; }
    read(x: Object): T { return this.item; }
    echo<U>(x: U): T { return this.item; }
}
class Override extends Reader<string> {
    constructor() { super("base"); }
    override read(x: Object): string { return "override"; }
}

function echo(r: Reader<int> | Reader<undefined>): int | undefined {
    return r.echo<string>("x");
}

function read(b: Reader<string> | Reader<int>, key: Reader<boolean>): string | int {
    return b.read(key);
}
function main() {
    const key = new Reader<boolean>(true);
    arktest.assertEQ(read(new Reader<int>(42), key), 42);
    arktest.assertEQ(read(new Reader<string>("yes"), key), "yes");
    arktest.assertEQ(read(new Override(), key), "override");
    arktest.assertEQ(echo(new Reader<int>(7)), 7);
    arktest.assertEQ(echo(new Reader<undefined>(undefined)), undefined);
}

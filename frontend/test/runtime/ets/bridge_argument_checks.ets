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

module bridge_argument_checks

abstract class Entry<T> {
    protected abstract apply(value: T): T;
    run(value: T): T { return this.apply(value); }
}

class Counter extends Entry<int> {
    calls: int = 0;
    protected override apply(value: int): int {
        ++this.calls;
        return value + 1;
    }
}

class Offset extends Counter {
    protected override apply(value: int): int {
        return super.apply(value) + 10;
    }
}

function unsafeCall(receiver: Entry<Any>, value: Any): void {
    receiver.run(value);
}

function main(): void {
    const receiver = new Offset();
    arktest.assertEQ(receiver.run(1), 12);
    const erased: Any = receiver;
    // @SuppressWarnings("unchecked-cast")
    const entry = erased as Entry<Any>;
    let failures = 0;
    try {
        unsafeCall(entry, "1");
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
        ++failures;
    }
    try {
        unsafeCall(entry, undefined);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
        ++failures;
    }
    arktest.assertEQ(failures, 2);
    arktest.assertEQ(receiver.calls, 1);
}

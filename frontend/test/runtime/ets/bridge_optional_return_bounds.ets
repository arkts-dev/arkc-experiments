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

class NullishBase<T extends null | undefined> {
    compute(value: T): T { return value; }
}
class NullishChild extends NullishBase<undefined> {
    compute(value: undefined): undefined { return undefined; }
}
class OptionalBase<T extends Object | undefined> {
    compute(value: T): T { return value; }
}
class OptionalChild extends OptionalBase<undefined> {
    compute(value: undefined): undefined { return undefined; }
}
class TupleBase<T extends Object | undefined> {
    compute(...values: [T]): T { return values[0]; }
}
class TupleChild extends TupleBase<undefined> {
    compute(...values: [undefined]): undefined { return values[0]; }
}

function nullish(receiver: NullishBase<undefined>): undefined {
    return receiver.compute(undefined);
}
function optional<T extends Object | undefined>(receiver: OptionalBase<T>, value: T): T {
    return receiver.compute(value);
}
function tuple<T extends Object | undefined>(receiver: TupleBase<T>, value: T): T {
    return receiver.compute(value);
}
function main(): void {
    arktest.assertEQ(nullish(new NullishChild()), undefined);
    arktest.assertEQ(optional<undefined>(new OptionalChild(), undefined), undefined);
    arktest.assertEQ(tuple<undefined>(new TupleChild(), undefined), undefined);
}

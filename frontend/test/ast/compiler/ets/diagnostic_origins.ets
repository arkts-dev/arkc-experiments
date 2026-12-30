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


module origins;

namespace Left {
    export class Item<T> {}
}
namespace Right {
    export class Item<T> {}
}

type Local = Left.Item<int>
type Remote = Right.Item<int>

function assign(from: Local[], to: Remote[]): void {
    to = /* @@ mismatch */from
}

function convert(fn: (x: Remote) => int): (x: Local) => int {
    return /* @@ callback */fn
}

function both(x: Local | Remote): int {
    return /* @@ union */x
}

function specialize(x: Left.Item<int>): Left.Item<string> {
    return /* @@ same */x
}

namespace Shadow {
    export class Array<X> {}
    export function array(x: int[]): Array<int> {
        return /* @@ bracket */x
    }
}

class Box<T> {
    take(x: T): void {}
    apply<T>(x: T): void { this.take(/* @@ binder */x) }
}

interface Visitor {
    take(arg: Local): void
}

function method(): Visitor {
    return { take: /* @@ method */(arg: Remote) => {} }
}

/* @@@ mismatch Error Semantic error ESE0318: Type 'Array<origins.Left.Item<Int>>' is not assignable to type 'Array<origins.Right.Item<Int>>'. */
/* @@@ callback Error Semantic error ESE0091: Cannot return a value of type '((p1: origins.Right.Item<Int>) => Int)' where '((p1: origins.Left.Item<Int>) => Int)' is required. */
/* @@@ union Error Semantic error ESE0091: Cannot return a value of type 'origins.Left.Item<Int>|origins.Right.Item<Int>' where 'Int' is required. */
/* @@@ same Error Semantic error ESE0091: Cannot return a value of type 'Item<Int>' where 'Item<String>' is required. */
/* @@@ bracket Error Semantic error ESE0091: Cannot return a value of type 'std.core.Array<Int>' where 'origins.Shadow.Array<Int>' is required. */
/* @@@ binder Error Semantic error ESE0046: Argument 1 has type 'T (diagnostic_origins.ets:54:11)'. Expected 'T (diagnostic_origins.ets:52:11)'. */
/* @@@ method Error Semantic error ESE0319: Type '(p1: origins.Right.Item<Int>) => undefined' is not assignable to type '(arg: origins.Left.Item<Int>) => undefined' for property 'take'. */

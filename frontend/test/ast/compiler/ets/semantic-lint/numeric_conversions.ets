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

class Container {
    value: double = 0.0;
    constructor(value: double) { this.value = value; }
}
class Entry { data: double = 0.0; }

function consume(n: double): void {}
function rest(...args: float[]): void {}
function generic<T>(x: T): T { return x; }

function conversions(n: long, i: int, b: boolean): double {
    let dst: double = /* @@ init */n;
    dst = /* @@ store */n;
    dst += /* @@ add */n;
    consume(/* @@ call */n);
    rest(/* @@ rest */i);
    generic<float>(/* @@ applied */i);
    const c = new Container(/* @@ ctor */n);
    c.value = /* @@ field */n;
    const entry: Entry = { data: /* @@ object */n };
    const filled = new FixedArray<double>(2, /* @@ fixed */n);
    const arrow: (l: long) => double = (l: long) => /* @@ arrow */l;
    const xs: double[] = [/* @@ array */n];
    const pair: [double, int] = [/* @@ tuple */n, i];
    const maybe: double | undefined = /* @@ union */n;
    return b ? /* @@ branch */n : 1.0;
}

function bounded<T extends long>(n: T): double {
    return /* @@ bound */n;
}

function spread(xs: int[]): void {
    rest(/* @@ spread */...xs);
}

function getLong(): long { return 7; }

class WithField {
    value: double = /* @@ memberInit */getLong();
}

function withDefault(x: double = /* @@ defaultValue */getLong()): double { return x; }

function exact(i: int, n: long, f: float): double {
    const wide: long = i;
    const boxed: Object = n;
    const unchanged: double | long = n;
    consume(i);
    consume(42);
    consume(f);
    consume(n.toDouble());
    // @SuppressWarnings("numeric-precision")
    consume(n);
    return i;
}

/* @@@ init Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ store Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ add Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ call Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ rest Warning Warning W696598: Implicit conversion to 'float' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ applied Warning Warning W696598: Implicit conversion to 'float' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ ctor Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ field Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ object Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ fixed Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ arrow Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ array Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ tuple Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ union Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ branch Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ bound Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ spread Warning Warning W696598: Implicit conversion to 'float' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ memberInit Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */
/* @@@ defaultValue Warning Warning W696598: Implicit conversion to 'double' can lose precision. Use an explicit conversion if rounding is intended. */

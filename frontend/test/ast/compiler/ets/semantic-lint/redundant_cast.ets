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

type Text = string;
type Mapper = (value: string) => string;

class Base {
    value: int = 0;
}
class Child extends Base {}
class Other {}

function same(value: string): string {
    return /* @@ same */value as string;
}
function alias(value: string): Text {
    return /* @@ alias */value as Text;
}
function generic<T>(value: T): T {
    return /* @@ generic */value as T;
}
function sameUnion(value: Base | Other): Other | Base {
    return /* @@ union */value as (Other | Base);
}
function narrowed(value: Base | Other): Base {
    if (value instanceof Base) {
        return /* @@ narrowed */value as Base;
    }
    return new Base();
}
function suppressed(value: string): string {
    // @SuppressWarnings("redundant-cast")
    return value as string;
}

function upcast(value: Child): Base { return value as Base; }
function downcast(value: Base): Child { return value as Child; }
function widenLiteral(value: "yes"): string { return value as string; }
function sameInt(value: int): int { return /* @@ sameInt */value as int; }

function booleanLiteral(): boolean { return true as boolean; }
function stringLiteral(): "yes" { return "yes" as "yes"; }
function templateLiteral(): string { return `yes` as string; }
function objectLiteral(value: int): Base { return {value: value} as Base; }
function arrayLiteral(): FixedArray<int> { return [1, 2] as FixedArray<int>; }
function lambda(): Mapper { return ((value) => value) as Mapper; }
function conditional(flag: boolean, left: int, right: int): long {
    return (flag ? left : right) as long;
}

function pick(value: short): int { return 1; }
function pick(value: int): int { return 2; }

// An untyped literal can match the short overload. The cast fixes its type.
function typedLiteral(): int { return pick(1 as int); }

/* @@@ same Warning Warning W816719: This cast has no effect. */
/* @@@ alias Warning Warning W816719: This cast has no effect. */
/* @@@ generic Warning Warning W816719: This cast has no effect. */
/* @@@ union Warning Warning W816719: This cast has no effect. */
/* @@@ narrowed Warning Warning W816719: This cast has no effect. */
/* @@@ sameInt Warning Warning W816719: This cast has no effect. */

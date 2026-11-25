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

enum Kind { First = 1, Second = 2 }

class Base {
    isKind(value: int): boolean { return value == 1; }
}
class Text extends Base { text: string = "text"; }
class Image extends Base { image: string = "image"; }

function direct(value: Text, kind: Kind): boolean { return value.isKind(kind); }
function inherited(value: Text | Image, kind: Kind): boolean { return value.isKind(kind); }

class First {
    read(value: int): int { return value + 10; }
}
class Second {
    read(value: int): int { return value + 20; }
}

class GenericBase<T> {
    echo(value: T): T { return value; }
}
class GenericInt extends GenericBase<int> {}
class Ordinary {
    echo(value: int): int { return value; }
}
function genericClass(value: GenericInt | Ordinary): int { return value.echo(argument()); }

let evaluations: int = 0;
function argument(): Kind {
    evaluations++;
    return Kind.Second;
}
function distinct(value: First | Second): int { return value.read(argument()); }

function main(): void {
    arktest.assertTrue(direct(new Text(), Kind.First));
    arktest.assertTrue(inherited(new Text(), Kind.First));
    arktest.assertTrue(inherited(new Image(), Kind.First));
    arktest.assertFalse(inherited(new Image(), Kind.Second));
    arktest.assertEQ(distinct(new First()), 12);
    arktest.assertEQ(evaluations, 1);
    arktest.assertEQ(distinct(new Second()), 22);
    arktest.assertEQ(evaluations, 2);
    arktest.assertEQ(genericClass(new GenericInt()), 2);
    arktest.assertEQ(evaluations, 3);
    arktest.assertEQ(genericClass(new Ordinary()), 2);
    arktest.assertEQ(evaluations, 4);
}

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

interface Mark {}
class Token implements Mark {}
interface Entry<T extends Object> { read(value: T): int }

class Parent {
    read(value: Token): string { return "wrong"; }
    read(value: Mark): int { return 37; }
}
class Child extends Parent implements Entry<Token> {}

class WideParent {
    read(value: Object): string { return "wrong"; }
    read(value: Mark): int { return 41; }
}
class WideChild extends WideParent implements Entry<Token> {}

function read(value: Entry<Token>): int { return value.read(new Token()); }
function main() {
    arktest.assertEQ(read(new Child()), 37);
    arktest.assertEQ(read(new WideChild()), 41);
}

/* @@? 24:52 Error Semantic error ESE0190: Child is not abstract and does not override abstract method read(value: Token): Int in Entry */
/* @@? 28:5 Warning Warning W2323: The order of entities in an overload set implies that the overloaded entity with the signature '(value: Mark) => Int' will never be selected for a call, as the preceding entity with the signature '(value: Object) => String' prevails. */
/* @@? 30:60 Error Semantic error ESE0190: WideChild is not abstract and does not override abstract method read(value: Token): Int in Entry */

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

module literal_class_contract

class Ordinary {
    constructor() { this.inspect() }
    inspect(): void {}
}

literal class /* @@ base */Derived extends Ordinary {
    name: string
    override inspect(): void { console.log(this.name) }
}

literal class Explicit {
    /* @@ constructor */constructor() {}
}

abstract literal class /* @@ abstract */Abstract {}

literal class Storage {
    private /* @@ storage */secret: string
    /* @@ late */delayed!: string
    value: int = /* @@ executable */make()
}

function make(): int { return 1 }

/* @@@ base Error Semantic error ESE0403: Literal class 'Derived' can extend only 'Object' or another literal class. */
/* @@@ constructor Error Semantic error ESE0404: Literal class 'Explicit' cannot declare a constructor. */
/* @@@ abstract Error Semantic error ESE0405: Literal class 'Abstract' cannot be abstract or require an enclosing instance. */
/* @@@ storage Error Semantic error ESE0406: Instance field 'secret' of a literal class must be public. */
/* @@@ late Error Semantic error ESE0408: Field 'delayed' of a literal class cannot use '!'. Omit '!' to require a value at construction. */
/* @@@ executable Error Semantic error ESE0407: The initializer for literal class field 'value' must be a compile-time constant. */

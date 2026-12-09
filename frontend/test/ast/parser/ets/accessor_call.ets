/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

class A {
    get x(): int { return 1 }
}

class B {
    static x: int = 2;
    static callback: Function = () => {};
    x(): int { return 3; }
}

function main(): void {
    /* @@ label */new A().x();
    /* @@ static_field */B.x();
    /* @@ untyped_callback */B.callback();
}


/* @@@ label Error Semantic error ESE0002: Type 'Int' has no call signatures. */
/* @@@ static_field Error Semantic error ESE0002: Type 'Int' has no call signatures. */
/* @@@ untyped_callback Error Semantic error ESE0002: Type 'Function' has no call signatures. */

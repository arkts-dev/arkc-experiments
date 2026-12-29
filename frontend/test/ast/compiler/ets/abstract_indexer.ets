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

abstract class Parent {
    abstract $_get(index: int): int;
}

class Child extends Parent {
    override $_get(index: int): int { return 1; }
    read(): int { return /* @@ abstract_getter */super[0]; }
}

/* @@@ abstract_getter Error Semantic error ESE0026: Cannot call abstract method '$_get' through 'super'. */

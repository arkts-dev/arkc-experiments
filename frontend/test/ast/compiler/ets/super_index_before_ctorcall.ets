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

class Indexed {
    $_get(index: int): int { return index; }
}

class Child extends Indexed {
    constructor() {
        const value = super[0];
        super();
        arktest.assertEQ(value, 0);
    }
}

/* @@? 22:23 Error Semantic error ESE0679: 'super' cannot be referenced before super() call or this() call. */

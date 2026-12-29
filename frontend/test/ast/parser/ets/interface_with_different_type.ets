/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

interface Interface {
    instance_field(): void {
        return
    }
}

abstract class Abstract {
    instance_field: number = -1
}

class Base extends Abstract {
}

class Derived extends Base implements Interface {
    instance_field: number = -1
}

function main() {
    let d = new Derived
}

class Conflict implements Interface {
    instance_field: number = -1
}

/* @@? 30:5 Error Semantic error ESE1357366: Cannot redeclare public field 'instance_field' inherited from 'Abstract'. */
/* @@? 16:1 Error Semantic error ESE0215: Class Conflict cannot implement interface Interface because the declaration type for field instance_field is not compatible with the declaration type required by the interface. */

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

module resolved_base_type;

namespace Model {
    export class Base {
        answer(): int { return 42 }
    }
    export type Result = ReturnType<() => Base>
}

type Result = ReturnType<() => Model.Base>
class Direct extends ReturnType<() => Model.Base> {}
class Local extends Result {}
class Qualified extends Model.Result {}

function main() {
    const instances: Model.Base[] = [new Direct(), new Local(), new Qualified()]
    for (let instance of instances) {
        arktest.assertEQ(instance.answer(), 42)
    }
}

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

module annotation_identity

@interface Target {}
@interface Retention {}
@interface SkipVarianceCheckDontUseItWillBeRemoved {}

namespace A { export @interface Tag {} }
namespace B { export @interface Tag {} }

@Target
@Retention
@SkipVarianceCheckDontUseItWillBeRemoved
@A.Tag
@B.Tag
class Client { value: int = 42 }

function main() {
    arktest.assertEQ(new Client().value, 42)
}

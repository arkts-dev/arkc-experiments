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

function make<T>(value: T): () => T { return () => value; }
function nest<T>(value: T): () => () => T { return () => () => value; }
class Factory { make<T>(value: T): () => T { return () => value; } }
function main() {
    const direct: string = make<string>("direct")();
    const nested: string = nest<string>("nested")()();
    const member: string = new Factory().make<string>("member")();
    arktest.assertEQ(direct, "direct");
    arktest.assertEQ(nested, "nested");
    arktest.assertEQ(member, "member");
}

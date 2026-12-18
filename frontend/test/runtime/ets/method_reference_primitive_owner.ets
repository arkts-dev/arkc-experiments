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

module method_reference_primitive_owner

// The wrapper stores an unboxed receiver. Only the method reference needs
// the Int class and its instance method in the external records.
function main(): void {
    const n: int = 5;
    const convert = n.toDouble;
    if (convert() != 5.0) {
        throw new Error("Unexpected conversion result");
    }
}

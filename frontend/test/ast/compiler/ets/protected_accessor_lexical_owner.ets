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

class ProtectedAccessorOwner {
    protected static get value(): int { return 1; }
    protected set item(value: int) {}
}
class UnrelatedAccessorUser {
    read(): int { return ProtectedAccessorOwner.value; }
    write(): void { new ProtectedAccessorOwner().item = 2; }
}
/* @@? 21:49 Error Semantic error ESE0139: Signature 'value(): Int' is not accessible here. */
/* @@? 22:50 Error Semantic error ESE0139: Signature 'item(value: Int): undefined' is not accessible here. */

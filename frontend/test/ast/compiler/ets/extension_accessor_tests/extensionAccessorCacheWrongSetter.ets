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

class AccessorCacheReceiver {
    numberValue: int = 0;
}

set value(this: AccessorCacheReceiver, next: int) { this.numberValue = next; }

let receiver = new AccessorCacheReceiver();
receiver.value = 1;
receiver.value = "wrong";

/* @@? 24:10 Error Semantic error ESE0209: Cannot assign to this property because it is readonly. */
/* @@? 24:18 Error Semantic error ESE0046: Type '"wrong"' is not compatible with type 'Int' at index 2 */

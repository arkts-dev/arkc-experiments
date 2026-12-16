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

interface Restricted { read<T extends string>(value: T): T }
class General implements Restricted {
    read<A>(value: A): A { return value; }
}
function restricted(value: Restricted): string { return value.read<string>("broader"); }

/* @@? 17:37 Error Semantic error ESE0190: General is not abstract and does not override abstract method read<T>(value: T): T in Restricted */
/* @@? 18:9 Error Semantic error ESE150729: Class member read with type A in General cannot override read with type T field from class Restricted because the overriding type parameter's constraints are not compatible with type parameter constraints of the overridden method. */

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

interface iface {}

function main(): void {
  /* @@ label */new iface[5](new iface);
}


/* @@@ label Error Semantic error ESE0127: No matching call signature for create(Int, ...) */
/* @@? 19:30 Error Semantic error ESE0275: iface is an interface therefore cannot be instantiated. */

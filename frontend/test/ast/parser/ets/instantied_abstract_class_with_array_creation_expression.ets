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

abstract class cls {}

function main(): void {
  /* @@ label */new cls[10](new cls);
}


/* @@@ label Error Semantic error ESE0127: No matching call signature for create(Int, ...) */
/* @@? 19:29 Error Semantic error ESE0052: cls is abstract therefore cannot be instantiated. */

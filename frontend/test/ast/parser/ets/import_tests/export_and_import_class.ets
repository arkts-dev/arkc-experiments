/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

/*---
    files: [./import_type_error_in_class.ets]
---*/

import {InImport} from "./import_type_error_in_class"

export class InExport {
    x: int = 0
}

let y = new InImport().y

// The imported annotation supplies the field type. Its defining module checks
// the initializer; importing the declaration must not check that initializer.
/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { ns } from "../ast/compiler/ets/import_export/eitest_dup_import/decl/eitest_import"
import { ns } from "../ast/compiler/ets/import_export/eitest_dup_import/eitest_import"
import First, { default as Second, A } from "./provider"
import Third, * as Api from "./provider"

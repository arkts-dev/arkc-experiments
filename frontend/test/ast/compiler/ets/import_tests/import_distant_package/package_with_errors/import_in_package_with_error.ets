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

module package_with_errors

import { notInit, importantInfo } from "./inner_package_with_errors/distant_package"

function bar(x: notInit) { (=_=) }

/* @@? import_in_package_with_error.ets:20:17 Error Semantic error ESE936923: 'notInit' names a value and cannot be used as a type. */
/* @@? import_in_package_with_error.ets:20:29 Error Syntax error ESY0227: Unexpected token '='. */
/* @@? import_in_package_with_error.ets:20:30 Error Syntax error ESY0228: Expected ')'. */
/* @@? import_in_package_with_error.ets:20:32 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? distant_package.ets:22:14 Error Syntax error ESY0100: A 'const' declaration requires an initializer. */

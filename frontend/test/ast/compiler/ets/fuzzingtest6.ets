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

interface inter<T> {  }

class B<T> extends A<T> implements inter<T> {
}

function foo1(b: B<string>) {
}


/* @@? 18:20 Error Semantic error ESE0371: Cannot find type 'A'. */
/* @@? 18:20 Error Semantic error ESE0176: The super type of 'B' class is not extensible. */
/* @@? 18:20 Error Semantic error ESE0169: Type '*ERROR_TYPE*' is not generic. */

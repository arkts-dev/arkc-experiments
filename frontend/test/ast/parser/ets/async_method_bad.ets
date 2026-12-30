/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

class Test {
    public async native /* @@ label */bar(): Promise;
}


/* @@@ label Error Syntax error ESY0116: A function or method cannot be both 'async' and 'native'. */
/* @@? 17:46 Error Semantic error ESE0170: Generic type 'Promise<T>' requires type arguments. */

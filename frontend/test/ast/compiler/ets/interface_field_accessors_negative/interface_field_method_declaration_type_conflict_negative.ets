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

interface INameProvider {
    name(): string
}

class NameProviderImpl implements INameProvider {
    name: string = "impl"
}

/* @@? 16:1 Error Semantic error ESE0215: Class 'NameProviderImpl' cannot implement 'INameProvider' because field 'name' has an incompatible type. */
/* @@? 20:49 Error Semantic error ESE0190: 'NameProviderImpl' must implement abstract method 'name(): String' from 'INameProvider'. */

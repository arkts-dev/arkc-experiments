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

class MethodReturnCycle {
    read() { return this.read; }
}

class GetterReturnCycle {
    get value() { return this.value; }
}

class MutualReturnCycle {
    first() { return this.second; }
    second() { return this.first; }
}

/* @@? 17:5 Error Semantic error ESE292623: An explicit return type is required for recursive function 'read'. */
/* @@? 21:9 Error Semantic error ESE292623: An explicit return type is required for recursive function 'value'. */
/* @@? 21:31 Warning Warning W0023: Reading the value of the property inside its getter may lead to an endless loop. */
/* @@? 25:5 Error Semantic error ESE292623: An explicit return type is required for recursive function 'first'. */

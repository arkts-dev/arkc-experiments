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

enum OrderedValue { FIRST, SECOND }
function compare(value: OrderedValue, flag: boolean): void {
    let a = value >= flag;
    let b = flag < value;
}

/* @@? 18:13 Error Semantic error ESE0105: Operator '>=' cannot be applied to types 'OrderedValue' and 'Boolean'. */
/* @@? 19:13 Error Semantic error ESE0105: Operator '<' cannot be applied to types 'Boolean' and 'OrderedValue'. */

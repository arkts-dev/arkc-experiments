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

class First { get(value: Int): Int { return value; } }
class Second { get(value: Int): Int { return value; } }
function consume(action: (value: Int) => Int): void {}
function check(value: First | Second): void { consume(value.get); }

/* @@? 19:47 Error Semantic error ESE0127: No matching call signature for consume(value.get) */
/* @@? 19:55 Error Semantic error ESE186623: Union member method reference is not supported now */

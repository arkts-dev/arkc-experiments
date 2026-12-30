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

function main() {
  let [a, [b, c]] = [1, [2, 3]];
  [a, [b, c]] = [10, [20, 30]];

  let d = 10, e = 20, f = 30;
  [d, [e, f]] = [1, [2, 3]];
}

/* @@? 17:11 Error Syntax error ESY385758: ArkTS does not support nested array patterns. */
/* @@? 18:7 Error Syntax error ESY385758: ArkTS does not support nested array patterns. */
/* @@? 21:7 Error Syntax error ESY385758: ArkTS does not support nested array patterns. */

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

class InvalidMethod {
    method<A extends B, B extends /* @@ cycle */A>(first: A, second: B): void {}
}
function main(): void { new InvalidMethod().method("first", "second"); }

/* @@@ cycle Error Semantic error ESE0184: Type parameter 'B' has circular constraint dependency. */

/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http: //www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

class A {
  fn<T>(t1: T, t2: int): Integral { return t2; }
}

class B extends A {
  override fn<D>(t1: D, t2: Object): int { return 1; }
}

/* @@? 21:14 Error Semantic error ESE0136: Method 'fn<D>(t1: D, t2: Object): Int' in 'B' does not override any method. */

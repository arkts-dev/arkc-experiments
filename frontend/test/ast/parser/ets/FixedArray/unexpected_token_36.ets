/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

export class AccessNSieve {
  static readonly n1: int  = 3;
  static readonly n2: int = 10000;
  static readonly expected: int = 14302;
  static isPrime: FixedArray<boolean>

  public setup(): void {
    AccessNSieve.isPrime = new FixedArray<boolean>((1 << AccessNSieve.n1) * AccessNSieve.n2 + 1)
  }

  private static nsieve(m: int): int {
    let count: int = 0;

    for (le i: int = 2; i <= m; i++) {
      AccessNSieve.isPrime[i] = true;
    }
  }
}

/* @@? 23:28 Error Semantic error ESE461884: Expected element type 'Boolean|undefined' for a 'FixedArray' without an initializer, got 'Boolean'. */
/* @@? 29:10 Error Semantic error ESE0143: Cannot resolve name 'le'. */
/* @@? 29:13 Error Syntax error ESY0230: Expected ';', got 'identifier'. */
/* @@? 29:13 Error Semantic error ESE0143: Cannot resolve name 'i'. */
/* @@? 29:14 Error Syntax error ESY0230: Expected ';', got ':'. */
/* @@? 29:14 Error Syntax error ESY0227: Unexpected token ':'. */
/* @@? 29:16 Error Syntax error ESY0230: Expected ')', got 'identifier'. */
/* @@? 29:16 Error Semantic error ESE134683: 'int' names a type and cannot be used as a value. */
/* @@? 29:25 Error Semantic error ESE0143: Cannot resolve name 'i'. */
/* @@? 29:33 Error Semantic error ESE0143: Cannot resolve name 'i'. */
/* @@? 29:36 Error Syntax error ESY0227: Unexpected token ')'. */
/* @@? 29:38 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 30:28 Error Semantic error ESE0143: Cannot resolve name 'i'. */

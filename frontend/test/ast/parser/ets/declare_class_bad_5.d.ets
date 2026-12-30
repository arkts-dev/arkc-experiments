/**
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

class A {
  private constructor()
  internal constructor(x : int)
  private foo1() : int
  internal foo2() : int
  private get x1() : int
  internal get x2() : int
  private set x1(x : int)
  internal set x2(x : int)
}

class CIterator implements Iterator<string> {

  public ind_: int;
  public base_: C;

  constructor (base: C)

  override next(): IteratorResult<string>
}

class B {
  private [Symbol.iterator] () : CIterator;
}

class C {
  internal [Symbol.iterator] () : CIterator;
}

class D {
  private [index: number]: number
}

class E {
  internal [index: number]: number
}

/* @@? 17:3 Error Syntax error ESY0238: A member of an ambient class cannot use 'private'. */
/* @@? 18:11 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 19:3 Error Syntax error ESY0238: A member of an ambient class cannot use 'private'. */
/* @@? 20:3 Error Semantic error ESE0351: The name 'internal' is already declared in this scope. */
/* @@? 20:11 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 21:3 Error Syntax error ESY0238: A member of an ambient class cannot use 'private'. */
/* @@? 22:3 Error Semantic error ESE0351: The name 'internal' is already declared in this scope. */
/* @@? 22:11 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 23:3 Error Syntax error ESY0238: A member of an ambient class cannot use 'private'. */
/* @@? 24:3 Error Semantic error ESE0351: The name 'internal' is already declared in this scope. */
/* @@? 24:11 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 38:3 Error Syntax error ESY0238: A member of an ambient class cannot use 'private'. */
/* @@? 42:11 Error Syntax error ESY0121: Expected a field type annotation. */
/* @@? 46:3 Error Syntax error ESY0238: A member of an ambient class cannot use 'private'. */
/* @@? 50:11 Error Syntax error ESY0121: Expected a field type annotation. */
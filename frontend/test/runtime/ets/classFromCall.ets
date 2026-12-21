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


import { Type } from "arkruntime";

class Factory {
  static from<T>(): int { return 7; }
}

function reflected(): Type { return Type.from<C>(); }
function ordinary(): int { return Factory.from<C>(); }

function main(){
  arktest.assertEQ(reflected(), Type.of(new C()))
  arktest.assertEQ(ordinary(), 7)
  foo(Type.from<Int| String | null | undefined >());
  foo(Type.from<String>());
  foo(Type.from<int>());
  foo(Type.from<undefined>());
  foo(Type.from<never>());
  foo(Type.from<void>());

  InstanceTesting<Object>();
  ArrayInstanceTesting();
}

class C {
    retUnion() : int | string {return 1}
}

class G<T> {}

class A {
  public x: never

  public static y: never = A.staticNeverFunc()

  public constructor() {
    this.x = this.neverFunc()
  }

  public neverFunc(): never {
    throw new Error("")
  }

  public static staticNeverFunc(): never {
    throw new Error("")
  }

  public neverParam(x: never): void {
  }

  public static staticNeverParam(x: never): void {
  }
}

function InstanceTesting<T>(){
  arktest.assertEQ(Type.from<C>(), Type.of(new C))

  arktest.assertEQ(Type.from<null>(), Type.of(null))
  arktest.assertEQ(Type.from<int | string>(), Type.from<C>().getInstanceMethod('retUnion')!.getReturnType())
  arktest.assertEQ(Type.from<string | int>(), Type.from<int | string>())
  arktest.assertEQ(Type.from<int | undefined>(), Type.from<int>())
  arktest.assertEQ(Type.from<C | undefined>(), Type.from<C>())
  arktest.assertNE(Type.from<int>(), Type.from<FixedArray<int | undefined>>())
  arktest.assertNE(Type.from<int>(), Type.from<FixedArray<int>>())
  arktest.assertEQ(Type.from<int>(), Type.from<FixedArray<int | undefined>>().getFixedArrayComponentType())
  arktest.assertEQ(Type.from<int>(), Type.from<FixedArray<int>>().getFixedArrayComponentType())
  arktest.assertEQ(Type.from<G<number>>(), Type.from<G<string>>())
  arktest.assertEQ(Type.from<Array<G<string>>>(), Type.from<Array<int>>())

  arktest.assertEQ(Type.from<undefined>(), Type.from<void>())
  arktest.assertEQ(Type.from<undefined>(), Type.from<never>())
  arktest.assertEQ(Type.from<void>(), Type.from<never>())

  arktest.assertNE(Type.from<never>(), Type.PRIMITIVE_NEVER)

  arktest.assertEQ(Type.from<T>(), Type.from<Any>())

  arktest.assertEQ(Type.PRIMITIVE_NEVER, Type.from<A>().getInstanceMethod("neverFunc")!.getReturnType())
  arktest.assertEQ(Type.PRIMITIVE_NEVER, Type.from<A>().getStaticMethod("staticNeverFunc")!.getReturnType())
  arktest.assertEQ(Type.from<never>(), Type.from<A>().getInstanceMethod("neverParam")!.getParameterType(0))
  arktest.assertEQ(Type.from<never>(), Type.from<A>().getStaticMethod("staticNeverParam")!.getParameterType(0))
  arktest.assertEQ(Type.from<never>(), Type.from<A>().getInstanceField("x")!.getType())
  arktest.assertEQ(Type.from<never>(), Type.from<A>().getStaticField("y")!.getType())
}

function ArrayInstanceTesting(){
  arktest.assertEQ(Type.from<FixedArray<boolean>>(), Type.from<FixedArray<boolean|undefined>>())
  arktest.assertEQ(Type.from<FixedArray<byte>>(), Type.from<FixedArray<byte|undefined>>())
  arktest.assertEQ(Type.from<FixedArray<char>>(), Type.from<FixedArray<char|undefined>>())
  arktest.assertEQ(Type.from<FixedArray<short>>(), Type.from<FixedArray<short|undefined>>())
  arktest.assertEQ(Type.from<FixedArray<int>>(), Type.from<FixedArray<int|undefined>>())
  arktest.assertNE(Type.from<FixedArray<long>>(), Type.from<FixedArray<int|undefined>>())
  arktest.assertNE(Type.from<FixedArray<float>>(), Type.from<FixedArray<int|undefined>>())
  arktest.assertEQ(Type.from<FixedArray<double>>(), Type.from<FixedArray<double|undefined>>())
  arktest.assertEQ(Type.from<FixedArray<number>>(), Type.from<FixedArray<number|undefined>>())
}

function anyMethod(): Any {
  return undefined
}

function foo(a:Type){}

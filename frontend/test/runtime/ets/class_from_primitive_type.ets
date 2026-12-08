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
  * See the License from the specific language governing permissions and
  * limitations under the License.
  */

function main(){
   let byte1  = Class.from<byte>();
   let byte2  = Class.from<byte>();
   let byte3  = Class.from<Byte>();
   arktest.assertTrue(byte1 == byte2)
   arktest.assertTrue(byte1 == byte3)

   let char1  = Class.from<char>();
   let char2  = Class.from<char>();
   let char3  = Class.from<Char>();
   arktest.assertTrue(char1 == char2)
   arktest.assertTrue(char1 == char3)

   let short1  = Class.from<short>();
   let short2 = Class.from<short>();
   let short3  = Class.from<Short>();
   arktest.assertTrue(short1 == short2)
   arktest.assertTrue(short1 == short3)

   let int1  = Class.from<int>();
   let int2  = Class.from<int>();
   let int3  = Class.from<Int>();
   arktest.assertTrue(int1 == int2)
   arktest.assertTrue(int1 == int3)

   let long1  = Class.from<long>();
   let long2  = Class.from<long>();
   let long3  = Class.from<Long>();
   arktest.assertTrue(long1 == long2)
   arktest.assertTrue(long1 == long3)

   let float1  = Class.from<float>();
   let float2  = Class.from<float>();
   let float3  = Class.from<Float>();
   arktest.assertTrue(float1 == float2)
   arktest.assertTrue(float1 == float3)

   let double1  = Class.from<double>();
   let double2  = Class.from<double>();
   let double3  = Class.from<Double>();
   arktest.assertTrue(double1 == double2)
   arktest.assertTrue(double1 == double3)


   let number1  = Class.from<number>();
   let number2  = Class.from<number>();
   let number3  = Class.from<Number>();
   arktest.assertTrue(number1 == number2)
   arktest.assertTrue(number1 == number3)


   let boolean1  = Class.from<boolean>();
   let boolean2 = Class.from<boolean>();
   let boolean3  = Class.from<Boolean>();
   arktest.assertTrue(boolean1 == boolean2)
   arktest.assertTrue(boolean1 == boolean3)

  let void1  = Class.from<void>();
  let void2 = Class.from<void>();
  let void3 = Class.from<undefined>();
  arktest.assertTrue(void1 == void2)
  arktest.assertTrue(void1 == void3)


}

/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
 
enum Test1: byte{
	A = 0x1,
	B = 0x01 + 1,
	C = B,
	D = (C + 0x02).toByte(),
	E = (D - 2).toByte(),
	F = (D * C).toByte(),
}

enum Test2: double{
	A = 1.1,
	B = 1.2 + 1.3,
	C = B,
	D = C + 1.5,
	E = D - 2.5,
	F = D * C,
}

enum Test3: int{
	A = 1,
	B = 2 + 3,
	C = B,
	D = C + 1,
	E = D - 2,
	F = D * C,
}

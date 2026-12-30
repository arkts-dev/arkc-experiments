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

class A {
	func1(list : number, final : number) {
		while(true) {
			if(false) {
				break;
			} else {
				let endSequence = false
				this.func(list, final, endSequence)
			}
		}
	}
}

/* @@? 17:23 Error Syntax error ESY0316: The keyword 'final' cannot be used as an identifier. */
/* @@? 19:14 Warning Warning W0026: Unreachable statement. */
/* @@? 23:10 Error Semantic error ESE0087: Property 'func' does not exist on type 'A'. */
/* @@? 23:21 Error Syntax error ESY0227: Unexpected token 'final'. */

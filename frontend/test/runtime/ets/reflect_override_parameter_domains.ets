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

// Keep the public inherited receiver domain and erased native parameter types.
import { Type, reflect } from "arkruntime";

class Reflected {
    value: int = 1;
    read(): int { return this.value; }
    static readStatic(): int { return 3; }
}
class Named {
    toString(): string { return "value"; }
}

function readField(field: reflect.Field, receiver: Object | undefined): Any {
    return field.getValue(receiver);
}

function writeField(field: reflect.Field, receiver: Object | undefined, value: Any): void {
    field.setValue(receiver, value);
}

function localize(value: Object): string {
    return value.toLocaleString();
}

function main(): void {
    const value = new Reflected();
    const field = Type.from<Reflected>().getInstanceField("value")!;
    arktest.assertEQ(field.getValue(value) as int, 1);
    field.setValue(value, 2);
    arktest.assertEQ(field.getValue(value) as int, 2);
    arktest.assertEQ(readField(field, value) as int, 2);
    writeField(field, value, 4);
    arktest.assertEQ(field.getValue(value) as int, 4);
    arktest.expectThrow(() => { field.getValue(undefined); }, (e: Error) => e instanceof NullPointerError);
    arktest.expectThrow(() => { field.setValue(undefined, 3); }, (e: Error) => e instanceof TypeError);
    arktest.expectThrow(() => { readField(field, undefined); }, (e: Error) => e instanceof NullPointerError);
    arktest.expectThrow(() => { writeField(field, undefined, 3); }, (e: Error) => e instanceof TypeError);
    const method = Type.from<Reflected>().getInstanceMethod("read")!;
    arktest.assertEQ(method.invoke(value) as int, 4);
    const staticMethod = Type.from<Reflected>().getStaticMethod("readStatic")!;
    arktest.assertEQ(staticMethod.invoke() as int, 3);
    const fieldRead = Type.from<reflect.InstanceField>().getInstanceMethod("getValue")!;
    arktest.assertEQ(fieldRead.getParametersNum(), 1);
    arktest.assertEQ(fieldRead.getParameterType(0), Type.from<Object>());
    const fieldWrite = Type.from<reflect.InstanceField>().getInstanceMethod("setValue")!;
    arktest.assertEQ(fieldWrite.getParametersNum(), 2);
    arktest.assertEQ(fieldWrite.getParameterType(0), Type.from<Object>());
    const invoke = Type.from<reflect.InstanceMethod>().getInstanceMethod("invoke")!;
    arktest.assertEQ(invoke.getParametersNum(), 2);
    arktest.assertEQ(invoke.getParameterType(0), Type.from<Object>());
    const array = new SparseArray<Named>();
    array.push(new Named());
    arktest.assertEQ(array.toLocaleString(), "value");
    arktest.assertEQ(array.toLocaleString(undefined, undefined), "value");
    arktest.assertEQ(localize(array), "value");
}

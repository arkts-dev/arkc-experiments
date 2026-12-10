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

import { std } from '@idlizer/ost';

export const OUT_TYPE_NAME = 'Out';
export const DIRECT_ANNOTATION = 'ani.unsafe.Direct';

export const ARKTSX_TYPES = {
  OutI8: 'arktsx.utils.OutI8',
  OutI16: 'arktsx.utils.OutI16',
  OutI32: 'arktsx.utils.OutI32',
  OutI64: 'arktsx.utils.OutI64',
  OutF32: 'arktsx.utils.OutF32',
  OutF64: 'arktsx.utils.OutF64',
  OutBoolean: 'arktsx.utils.OutBoolean',
};

export const INTEROP_NAMES = {
  getPtr: 'koalaui.interop.getPtr',
  registerNativeModuleLibraryName: 'koalaui.interop.registerNativeModuleLibraryName',
  loadNativeModuleLibrary: 'koalaui.interop.loadNativeModuleLibrary',
  InteropNativeModule: 'koalaui.interop.InteropNativeModule',
};

export const INTEROP_TYPES = {
  pointer: 'koalaui.interop.pointer',
  finalizable: 'koalaui.interop.Finalizable',
};

export const BASIC_TYPES = {
  i8: std.names.types.i8,
  u8: std.names.types.u8,
  i16: std.names.types.i16,
  u16: std.names.types.u16,
  i32: std.names.types.i32,
  u32: std.names.types.u32,
  i64: std.names.types.i64,
  u64: std.names.types.u64,
  f32: std.names.types.f32,
  f64: std.names.types.f64,
};

export const TYPES = {
  ...BASIC_TYPES,
  ...INTEROP_TYPES,
};

export const NATIVE_TYPES = {
  i8: 'koala_types.KByte',
  u8: 'koala_types.KByte',
  i16: 'koala_types.KShort',
  u16: 'koala_types.KShort',
  i32: 'koala_types.KInt',
  u32: 'koala_types.KInt',
  i64: 'koala_types.KLong',
  u64: 'koala_types.KLong',
  f32: 'koala_types.KFloat',
  f64: 'koala_types.KDouble',
  boolean: 'koala_types.KBoolean',
  string: 'koala_types.KStringPtr',
  object: 'koala_types.KVMObjectHandle',
  nativePointer: 'koala_types.KNativePointer',
  void: 'void', // FIX OST
};

export function makeKnownImports() {
  return new Map([
    ['koalaui.interop', '@koalaui/interop'],
    ['arktsx.utils', '^arktsx.utils'],
  ]);
}

export function makeKnownReferences() {
  return Object.values(INTEROP_TYPES)
    .map((name) => [name, 'koalaui.interop'])
    .concat(Object.values(INTEROP_NAMES).map((name) => [name, 'koalaui.interop']))
    .concat(Object.values(ARKTSX_TYPES).map((name) => [name, 'arktsx.utils']))
    .reduce((r, k) => {
      r.set(k[0], k[1]);
      return r;
    }, new Map<string, string>());
}

export function makeKnownIncludes(): Map<string, string> {
  return new Map([['koala_types', 'koala-types.h']]);
}

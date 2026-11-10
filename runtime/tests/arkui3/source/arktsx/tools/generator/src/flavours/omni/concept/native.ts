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

import {
  IDLMethod,
  IDLInterface,
  isInterface,
  hasExtAttribute,
  IDLExtendedAttributes,
  getExtAttribute,
  getFQName,
  IDLType,
  IDLBooleanType,
  IDLI8Type,
  IDLU8Type,
  IDLI16Type,
  IDLU16Type,
  IDLI32Type,
  IDLU32Type,
  IDLF32Type,
  IDLI64Type,
  IDLU64Type,
  IDLF64Type,
  IDLPointerType,
  isReferenceType,
  isEnum,
  IDLProperty,
  linearizeNamespaceMembers,
} from '@idlizer/core/idl';
import {
  E,
  LWKind,
  std,
  FunctionDeclaration,
  T,
  S,
  LWType,
  Annotation,
  DecoratorKind,
  D,
  DD,
  Md,
  processNPrintCXX,
  LWExpression,
  LWStatement,
  StructureDeclaration,
  Hs,
  LWDeclaration,
} from '@idlizer/ost';
import { GeneratorLibrary } from '../../../library';
import { Selector } from '../../../engine/selector';
import { TYPES } from '../../../shared';

/**
 * Build the OST `impl_*` FunctionDeclaration for the synthesised finalizer
 * entry point.  The finalizer takes no IDL parameters and returns
 * KNativePointer, so it cannot be handled by `buildNativeImplWrapper` (which
 * requires an `IDLMethod`).  The callee is resolved from the binding mode
 * exactly as `generateBridgeAndNM` resolves callees for regular methods.
 */
export function buildFinalizerWrapper(
  nmFinalizerName: string, // e.g. "_ShowcaseApi_GetFinalizer" (has '_' prefix)
  lib: GeneratorLibrary
): FunctionDeclaration {
  const symbol = nmFinalizerName.slice(1); // strip leading '_'
  const bindingMode = lib.config.generated.nativeBindingMode ?? 'user-impl';
  const callee =
    bindingMode === 'user-impl'
      ? `user_impl_${symbol}`
      : bindingMode === 'direct'
        ? symbol
        : `${lib.config.generated.nativeCApiPrefix ?? 'capi_'}${symbol}`;
  const retType = 'KNativePointer';
  const macro = buildKoalaInteropAnnotation(symbol, [], false, retType);
  return D.func(`impl_${symbol}`, [], T.c(retType), S.block([S.return(E.call(E.v(callee), []))]), [macro]);
}

// ---------------------------------------------------------------------------
// Native C++ wrapper helpers — OST-based
// ---------------------------------------------------------------------------

/**
 * Lookup table mapping OST type names to their C/C++ equivalents.
 * Modelled after INTEROP_TYPES / COMMON_TYPES in shared.ts: one named constant
 * that documents the full mapping, usable outside the function body.
 */
const OST_TO_C_TYPE_NAME: Readonly<Record<string, string>> = {
  // Managed interop aliases (from TYPES / COMMON_TYPES / INTEROP_TYPES)
  [TYPES.pointer]: 'KNativePointer',
  [TYPES.i32]: 'KInt',
  [TYPES.i64]: 'KLong',
  [TYPES.i16]: 'KShort',
  [TYPES.i8]: 'KByte',
  [TYPES.f32]: 'KFloat',
  [TYPES.f64]: 'KDouble',
  // OST abstract primitive names (std.names.types.*)
  [std.names.types.nativePointer]: 'KNativePointer',
  [std.names.types.i32]: 'KInt',
  [std.names.types.i64]: 'KLong',
  [std.names.types.i16]: 'KShort',
  [std.names.types.i8]: 'KByte',
  [std.names.types.f32]: 'KFloat',
  [std.names.types.f64]: 'KDouble',
  [std.names.types.u8]: 'uint8_t',
  [std.names.types.u16]: 'uint16_t',
  [std.names.types.u32]: 'uint32_t',
  [std.names.types.u64]: 'uint64_t',
  [std.names.types.boolean]: 'KBoolean',
  [std.names.types.void]: 'void',
  [std.names.types.string]: 'KStringPtr',
  [std.names.types.interopString]: 'KStringPtr',
  [std.names.types.buffer]: 'KInteropBuffer',
  [std.names.types.interopReturnBuffer]: 'KNativePointer',
};

/**
 * Maps an abstract OST type (as produced by the managed-side selectors) to the
 * concrete C/C++ type name expected in generated native wrapper files.
 *
 * The fallback `t.name` transparently passes concrete C names (e.g. `Vec2_Pod`)
 * that the receiver/producer already put into the OST directly.
 */
export function ostToCTypeName(t: LWType): string {
  if (t.kind !== LWKind.ValueType) return '/*?*/';
  return OST_TO_C_TYPE_NAME[t.name] ?? t.name;
}

/**
 * Maps an OST type in a parameter (input) position to its C/C++ ABI type:
 *  - @VECTOR<KNativePointer>  (sequence<DataClass> input)  → KArray<KLong>
 *  - @VECTOR<T>               (Out<T> single-value ref)    → T*
 *  - anything else                                          → ostToCTypeName
 */
function nativeAbiCType(type: LWType): string {
  if (type.kind === LWKind.ValueType && type.name === std.names.types.vector && type.args.length === 1) {
    const elemCName = ostToCTypeName(type.args[0]);
    // FixedArray<pointer> arrives as ani_fixedarray_long → KArray<KLong>;
    // Out<T> primitives keep the T* pointer convention.
    return elemCName === 'KNativePointer' ? 'KArray<KLong>' : `${elemCName}*`;
  }
  return ostToCTypeName(type);
}

function buildKoalaInteropAnnotation(
  symbol: string,
  abiParams: { name: string; type: LWType }[],
  isVoidReturn: boolean,
  returnTypeName: string
): Annotation {
  const n = abiParams.length;
  let macroName: string;
  const macroArgs: (string | LWType)[] = [symbol];
  if (isVoidReturn) {
    macroName = `KOALA_INTEROP_V${n}`;
    if (n > 0) abiParams.forEach((p) => macroArgs.push(T.c(nativeAbiCType(p.type))));
  } else {
    macroName = `KOALA_INTEROP_${n}`;
    macroArgs.push(T.c(returnTypeName));
    abiParams.forEach((p) => macroArgs.push(T.c(nativeAbiCType(p.type))));
  }
  return { kind: DecoratorKind.MacroInvocation, name: macroName, args: macroArgs };
}

// =============================================================================
// Native C++ binding generation
//
// Co-located with the managed (ETS/ArkTS) generator so that both outputs are
// produced from the same source of truth.  The selector receiver/producer
// descriptions in buildSelectors() are the shared dual representation: the
// same DataClass toNative/fromNative decisions that shape the managed bridge
// also shape the C++ impl_* wrapper bodies.
// =============================================================================

// ─────────────────────────────────────────────────────────────────────────────
// Public types
// ─────────────────────────────────────────────────────────────────────────────

export interface NativeParam {
  name: string;
  cType: string;
}

export interface NativeMethodPlan {
  /** Bare symbol without leading underscore, e.g. "ShowcaseApi_EchoVec2" */
  symbol: string;
  /** Full NM function name, e.g. "_ShowcaseApi_EchoVec2" */
  nmName: string;
  /** All C++ impl_ parameters including self + extra out-buffers */
  params: NativeParam[];
  /** C return type, e.g. "void", "KBoolean", "KNativePointer" */
  cReturn: string;
  /** True when cReturn === "void" */
  isVoid: boolean;
  /** Method-level escape hatch: force user_impl_* even in c-api mode */
  forceUserImpl: boolean;
  /** Original method shape used for advanced c-api adaptation */
  sourceMethod?: IDLMethod;
  /** c-api signature params when different from ABI impl_* params */
  cApiParams?: NativeParam[];
  /** c-api return type when different from ABI impl_* return */
  cApiReturn?: string;
  /**
   * Direct binding symbol override from [NativeDirect] / [NativeDirect="sym"].
   * - undefined: no [NativeDirect] attribute
   * - null:      [NativeDirect] without value → use bare symbol (plan.symbol)
   * - string:    [NativeDirect="x"] → use "x" as callee
   */
  directSymbol?: string | null;
}

export interface NativeInterfacePlan {
  iface: IDLInterface;
  finalizer: NativeMethodPlan;
  methods: NativeMethodPlan[];
}

export type NativeBindingMode = 'user-impl' | 'c-api' | 'direct';

export interface NativeGenOptions {
  interopHeader: string;
  bindingMode?: NativeBindingMode;
  cApiPrefix?: string;
  customImpl?: string[];
}

export interface NativeGenOutput {
  /** Relative path within nativeOutput dir */
  relativePath: string;
  content: string;
}

// ─────────────────────────────────────────────────────────────────────────────
// Interface filtering
// ─────────────────────────────────────────────────────────────────────────────

function isNativeIgnored(fqName: string, lib: GeneratorLibrary): boolean {
  return lib.config.declarations.ignore.some((record) => {
    if (typeof record === 'string') return record === fqName;
    return record.name === fqName;
  });
}

function isNativeCustom(fqName: string, lib: GeneratorLibrary): boolean {
  return lib.config.declarations.custom.includes(fqName);
}

export function isConsumerInterface(decl: IDLInterface, lib: GeneratorLibrary): boolean {
  if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) return false;
  if (getExtAttribute(decl, IDLExtendedAttributes.DataClass) === 'Spread') return false;
  if (isNativeIgnored(getFQName(decl), lib)) return false;
  if (isNativeCustom(getFQName(decl), lib)) return false;
  return true;
}

// ─────────────────────────────────────────────────────────────────────────────
// OST declaration builders for .gen.h forward decls and .gen.cc source
// ─────────────────────────────────────────────────────────────────────────────

export function buildSimpleImplDecl(plan: NativeMethodPlan, callee: string): FunctionDeclaration {
  const params = plan.params.map((p) => ({ name: p.name, type: T.c(p.cType) }));
  const args = plan.params.map((p) => E.v(p.name));
  const callExpr = E.call(E.v(callee), args);
  const body = plan.isVoid ? S.block([S.e(callExpr)]) : S.block([S.return(callExpr)]);

  const n = plan.params.length;
  let macroName: string;
  const macroArgs: (string | LWType)[] = [plan.symbol];
  if (plan.isVoid) {
    macroName = `KOALA_INTEROP_V${n}`;
    if (n > 0) plan.params.forEach((p) => macroArgs.push(T.c(p.cType)));
  } else {
    macroName = `KOALA_INTEROP_${n}`;
    macroArgs.push(T.c(plan.cReturn));
    plan.params.forEach((p) => macroArgs.push(T.c(p.cType)));
  }
  const macro: Annotation = {
    kind: DecoratorKind.MacroInvocation,
    name: macroName,
    args: macroArgs,
  };

  return D.func(`impl_${plan.symbol}`, params, T.c(plan.cReturn), body, [macro]);
}

function buildNativeUserImplForwardDecl(plan: NativeMethodPlan): FunctionDeclaration {
  const params = plan.params.map((p) => ({ name: p.name, type: T.c(p.cType) }));
  return D.func(`user_impl_${plan.symbol}`, params, T.c(plan.cReturn));
}

function buildNativeCApiForwardDecl(plan: NativeMethodPlan, prefix: string): FunctionDeclaration {
  const params = (plan.cApiParams ?? plan.params).map((p) => ({
    name: p.name,
    type: T.c(p.cType),
  }));
  const cReturn = plan.cApiReturn ?? plan.cReturn;
  return DD({ modifiers: [Md.externC()] }).func(`${prefix}${plan.symbol}`, params, T.c(cReturn));
}

function buildNativeDirectForwardDecl(plan: NativeMethodPlan, symbol: string): FunctionDeclaration {
  const params = (plan.cApiParams ?? plan.params).map((p) => ({
    name: p.name,
    type: T.c(p.cType),
  }));
  const cReturn = plan.cApiReturn ?? plan.cReturn;
  return DD({ modifiers: [Md.externC()] }).func(symbol, params, T.c(cReturn));
}

// ─────────────────────────────────────────────────────────────────────────────
// Mode resolution helpers
// ─────────────────────────────────────────────────────────────────────────────

function useUserImplForPlan(plan: NativeMethodPlan, opts: Required<NativeGenOptions>): boolean {
  if (plan.forceUserImpl) return true;
  if (opts.bindingMode === 'user-impl') return true;
  return opts.customImpl.includes(plan.symbol);
}

/**
 * Resolve the C callee name for an impl_* wrapper.
 *
 * Priority:
 *  1. [NativeCustom] / user-impl mode → `user_impl_<symbol>`
 *  2. [NativeDirect="x"] → `x`
 *  3. [NativeDirect] (no value) → bare `<symbol>`
 *  4. 'direct' mode → bare `<symbol>` (equivalent to empty-prefix c-api)
 *  5. 'c-api' mode → `<cApiPrefix><symbol>`
 */
function resolveNativeCallee(plan: NativeMethodPlan, opts: Required<NativeGenOptions>): string {
  if (useUserImplForPlan(plan, opts)) return `user_impl_${plan.symbol}`;
  if (plan.directSymbol !== undefined) {
    return plan.directSymbol ?? plan.symbol;
  }
  if (opts.bindingMode === 'direct') return plan.symbol;
  return `${opts.cApiPrefix}${plan.symbol}`;
}

// ─────────────────────────────────────────────────────────────────────────────
// Header generation (plan-based, needed for typed capi_* forward decls)
// ─────────────────────────────────────────────────────────────────────────────

const NATIVE_GENERATED_BANNER = `\
// WARNING: GENERATED FILE. DO NOT EDIT.
// Produced by the IDL native generator (skgen 0.3.0).
// Source: IDL definitions — re-run the generator to update.
`;

export function generateInterfaceHeader(plan: NativeInterfacePlan, interopHeaderInclude: string): string {
  return generateInterfaceHeaderWithOptions(plan, {
    interopHeader: interopHeaderInclude,
    bindingMode: 'user-impl',
    cApiPrefix: 'capi_',
    customImpl: [],
  });
}

function generateInterfaceHeaderWithOptions(plan: NativeInterfacePlan, opts: Required<NativeGenOptions>): string {
  const parts: string[] = [
    NATIVE_GENERATED_BANNER,
    '#pragma once',
    `#include "${opts.interopHeader}"`,
    '#include "dataclass-layout.gen.h"',
    '',
    `// Forward declarations for interface: ${plan.iface.name}`,
    '',
  ];

  const decls: FunctionDeclaration[] = [plan.finalizer, ...plan.methods].map((m) => {
    if (useUserImplForPlan(m, opts)) return buildNativeUserImplForwardDecl(m);
    if (m.directSymbol !== undefined || opts.bindingMode === 'direct') {
      return buildNativeDirectForwardDecl(m, resolveNativeCallee(m, opts));
    }
    return buildNativeCApiForwardDecl(m, opts.cApiPrefix);
  });
  parts.push(processNPrintCXX(decls));
  parts.push('');

  return parts.join('\n');
}

/**
 * Build a .gen.cc source file from pre-collected OST FunctionDeclaration
 * wrappers gathered during the main forEachSeed pass.  This is the primary
 * path used when a `nativeWrappers` map is supplied to `generateNativeFiles`
 * — no re-planning of IDL types is required.  The plan-based fallback path
 * is retained for standalone (no prior forEachSeed) invocations.
 */
function generateInterfaceSourceFromWrappers(
  ifaceName: string,
  wrappers: FunctionDeclaration[],
  headerName: string
): string {
  const parts: string[] = [NATIVE_GENERATED_BANNER, `#include "${headerName}"`, '', `// Interface: ${ifaceName}`, ''];
  wrappers.forEach((wrapper) => {
    parts.push(processNPrintCXX([wrapper]));
    parts.push('');
  });
  return parts.join('\n');
}

// ─────────────────────────────────────────────────────────────────────────────
// DataClass codec header generation — OST-based
// ─────────────────────────────────────────────────────────────────────────────

/** Field size for the C++ Pod struct layout (distinct from ETS native-buffer layout). */
function cppFieldSizeOf(type: IDLType, lib: GeneratorLibrary): number {
  type = lib.followTypedefs(type);
  if (type === IDLBooleanType || type === IDLI8Type || type === IDLU8Type) return 1;
  if (type === IDLI16Type || type === IDLU16Type) return 2;
  if (type === IDLI32Type || type === IDLU32Type || type === IDLF32Type) return 4;
  if (type === IDLI64Type || type === IDLU64Type || type === IDLF64Type || type === IDLPointerType) return 8;
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) return 4;
    if (isInterface(decl) && hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
      return cppStructureSize(decl, lib);
    }
    if (isInterface(decl)) return 8;
  }
  return 0;
}

function cppStructureSize(decl: IDLInterface, lib: GeneratorLibrary): number {
  let size = 0;
  decl.properties.forEach((p) => {
    size += cppFieldSizeOf(p.type, lib);
  });
  return size;
}

function cppFieldCType(type: IDLType, lib: GeneratorLibrary): string {
  type = lib.followTypedefs(type);
  if (type === IDLBooleanType) return 'bool';
  if (type === IDLI8Type || type === IDLU8Type) return 'uint8_t';
  if (type === IDLI16Type || type === IDLU16Type) return 'int16_t';
  if (type === IDLI32Type || type === IDLU32Type) return 'int32_t';
  if (type === IDLF32Type) return 'float';
  if (type === IDLI64Type || type === IDLU64Type) return 'int64_t';
  if (type === IDLF64Type) return 'double';
  if (type === IDLPointerType) return 'uintptr_t';
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) return 'int32_t';
    if (isInterface(decl)) {
      if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) return `${decl.name}_Pod`;
      return 'uintptr_t';
    }
  }
  return 'uint8_t /* TODO */';
}

function cppReadHelperName(type: IDLType, lib: GeneratorLibrary): [string, string] | null {
  type = lib.followTypedefs(type);
  if (type === IDLI8Type || type === IDLU8Type) return ['read_u8', 'write_u8'];
  if (type === IDLI16Type || type === IDLU16Type) return ['read_i16', 'write_i16'];
  if (type === IDLI32Type || type === IDLU32Type) return ['read_i32', 'write_i32'];
  if (type === IDLF32Type) return ['read_f32', 'write_f32'];
  if (type === IDLI64Type || type === IDLU64Type) return ['read_i64', 'write_i64'];
  if (type === IDLF64Type) return ['read_f64', 'write_f64'];
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) return ['read_i32', 'write_i32'];
  }
  return null;
}

// ─────────────────────────────────────────────────────────────────────────────
// OST builders for DataClass codec declarations
// ─────────────────────────────────────────────────────────────────────────────

/**
 * OST expression for `reinterpret_cast<KNativePointer>(reinterpret_cast<uint8_t*>(base) + offset)`.
 * Used to get a KNativePointer to a nested DataClass stored inline at the
 * given byte offset inside the parent buffer `base`.
 */
function podPtrAtExpr(base: string, offset: number): LWExpression {
  return E.cast(E.bin('+', E.cast(E.v(base), T.c('uint8_t*')), E.c(offset)), T.c('KNativePointer'));
}

/**
 * Build the RHS expression for `out.<field> = <expr>` inside an unpack function.
 */
function podFieldUnpackExpr(prop: IDLProperty, offset: number, lib: GeneratorLibrary): LWExpression {
  const type = lib.followTypedefs(prop.type);
  if (type === IDLBooleanType) {
    return E.bin('!=', E.call(E.v('read_u8'), [E.v('p'), E.c(offset)]), E.c(0));
  }
  const rw = cppReadHelperName(type, lib);
  if (rw) {
    // Primitive or enum — types are compatible, no cast needed.
    return E.call(E.v(rw[0]), [E.v('p'), E.c(offset)]);
  }
  if (isReferenceType(type)) {
    const refDecl = lib.toDeclaration(type);
    if (isInterface(refDecl) && hasExtAttribute(refDecl, IDLExtendedAttributes.DataClass)) {
      return E.call(E.v(`unpack_${refDecl.name}`), [podPtrAtExpr('p', offset)]);
    }
    if (isInterface(refDecl)) {
      return E.cast(E.call(E.v('read_i64'), [E.v('p'), E.c(offset)]), T.c('uintptr_t'));
    }
  }
  // Fallback — should not occur in well-formed IDL
  return E.c(`/* TODO unpack ${prop.name} */`);
}

/**
 * Build the statement `write_X(p, offset, v.<field>)` or `pack_X(ptrAt, v.<field>)`
 * for use inside a pack function.
 */
function podFieldPackStmt(prop: IDLProperty, offset: number, lib: GeneratorLibrary): LWStatement {
  const type = lib.followTypedefs(prop.type);
  const fieldExpr = E.get(E.v('v'), prop.name);
  const rw = cppReadHelperName(type, lib);
  if (type === IDLBooleanType || rw) {
    // Primitive, boolean, enum — call the matching write_* helper.
    // Boolean: bool implicitly converts to uint8_t in C++.
    // Enum: cppFieldCType returns 'int32_t' and KInt is int32_t — compatible.
    const helper = rw ? rw[1] : 'write_u8';
    return S.e(E.call(E.v(helper), [E.v('p'), E.c(offset), fieldExpr]));
  }
  if (isReferenceType(type)) {
    const refDecl = lib.toDeclaration(type);
    if (isInterface(refDecl) && hasExtAttribute(refDecl, IDLExtendedAttributes.DataClass)) {
      return S.e(E.call(E.v(`pack_${refDecl.name}`), [podPtrAtExpr('p', offset), fieldExpr]));
    }
    if (isInterface(refDecl)) {
      return S.e(E.call(E.v('write_i64'), [E.v('p'), E.c(offset), E.cast(fieldExpr, T.c('KLong'))]));
    }
  }
  return S.e(E.c(`/* TODO pack ${prop.name} */`));
}

/**
 * Build the 12 boilerplate read_* / write_* helper functions that act as typed
 * accessors into raw byte buffers.  All are `inline`.
 */
function buildBoilerplateHelpers(): FunctionDeclaration[] {
  const inlineMod = [Md.custom('inline')];

  function rwPair(
    rName: string,
    wName: string,
    kType: string, // return / value-param type (KFloat, KInt, …)
    cType: string // C element type used in the cast (float, int32_t, …)
  ): FunctionDeclaration[] {
    const ptrParam = { name: 'ptr', type: T.c('KNativePointer') };
    const offParam = { name: 'offset', type: T.c('KInt') };
    const valParam = { name: 'value', type: T.c(kType) };

    const readBody = S.block([
      S.return(
        E.unary(
          '*',
          E.cast(E.bin('+', E.cast(E.v('ptr'), T.c(`const uint8_t*`)), E.v('offset')), T.c(`const ${cType}*`))
        )
      ),
    ]);
    const writeBody = S.block([
      S.e(
        E.bin(
          '=',
          E.unary('*', E.cast(E.bin('+', E.cast(E.v('ptr'), T.c('uint8_t*')), E.v('offset')), T.c(`${cType}*`))),
          E.v('value')
        )
      ),
    ]);

    return [
      DD({ modifiers: inlineMod }).func(rName, [ptrParam, offParam], T.c(kType), readBody),
      DD({ modifiers: inlineMod }).func(wName, [ptrParam, offParam, valParam], T.c('void'), writeBody),
    ];
  }

  return [
    ...rwPair('read_f32', 'write_f32', 'KFloat', 'KFloat'),
    ...rwPair('read_i32', 'write_i32', 'KInt', 'KInt'),
    ...rwPair('read_i64', 'write_i64', 'KLong', 'KLong'),
    ...rwPair('read_f64', 'write_f64', 'KDouble', 'KDouble'),
    ...rwPair('read_u8', 'write_u8', 'uint8_t', 'uint8_t'),
    ...rwPair('read_i16', 'write_i16', 'int16_t', 'int16_t'),
  ];
}

/** Build `struct X_Pod { T field; ... };` for a DataClass. */
function buildPodStruct(decl: IDLInterface, lib: GeneratorLibrary): StructureDeclaration {
  return D.struct(
    `${decl.name}_Pod`,
    decl.properties.map((prop) => ({
      name: prop.name,
      type: T.c(cppFieldCType(prop.type, lib)),
    }))
  );
}

/**
 * Build per-field `inline T read_X_field(KNativePointer p) { … }` and
 * `inline void write_X_field(KNativePointer p, T v) { … }` accessors.
 * Only emitted for fields that have a matching read/write helper (i.e.
 * primitives and enums, NOT nested DataClass fields).
 */
function buildPodFieldAccessors(decl: IDLInterface, lib: GeneratorLibrary): FunctionDeclaration[] {
  const inlineMod = [Md.custom('inline')];
  const result: FunctionDeclaration[] = [];
  let offset = 0;
  for (const prop of decl.properties) {
    const fSize = cppFieldSizeOf(prop.type, lib);
    const rw = cppReadHelperName(prop.type, lib);
    if (rw) {
      const fieldType = T.c(cppFieldCType(prop.type, lib));
      const pParam = { name: 'p', type: T.c('KNativePointer') };
      const off = offset;
      result.push(
        DD({ modifiers: inlineMod }).func(
          `read_${decl.name}_${prop.name}`,
          [pParam],
          fieldType,
          S.block([S.return(E.call(E.v(rw[0]), [E.v('p'), E.c(off)]))])
        ),
        DD({ modifiers: inlineMod }).func(
          `write_${decl.name}_${prop.name}`,
          [pParam, { name: 'v', type: fieldType }],
          T.c('void'),
          S.block([S.e(E.call(E.v(rw[1]), [E.v('p'), E.c(off), E.v('v')]))])
        )
      );
    }
    offset += fSize;
  }
  return result;
}

/** Build `inline X_Pod unpack_X(KNativePointer p) { X_Pod out = {}; … return out; }`. */
function buildPodUnpack(decl: IDLInterface, lib: GeneratorLibrary): FunctionDeclaration {
  const podType = `${decl.name}_Pod`;
  const stmts: LWStatement[] = [
    // X_Pod out = {};  (value-initializes all fields to zero)
    S.declaration('out', T.c(podType), true, E.instance2(T.c(podType), [], [Hs.asStruct()])),
  ];
  let offset = 0;
  for (const prop of decl.properties) {
    stmts.push(S.e(E.bin('=', E.get(E.v('out'), prop.name), podFieldUnpackExpr(prop, offset, lib))));
    offset += cppFieldSizeOf(prop.type, lib);
  }
  stmts.push(S.return(E.v('out')));

  return DD({ modifiers: [Md.custom('inline')] }).func(
    `unpack_${decl.name}`,
    [{ name: 'p', type: T.c('KNativePointer') }],
    T.c(podType),
    S.block(stmts)
  );
}

/** Build `inline void pack_X(KNativePointer p, const X_Pod& v) { … }`. */
function buildPodPack(decl: IDLInterface, lib: GeneratorLibrary): FunctionDeclaration {
  const podType = `${decl.name}_Pod`;
  const stmts: LWStatement[] = [];
  let offset = 0;
  for (const prop of decl.properties) {
    stmts.push(podFieldPackStmt(prop, offset, lib));
    offset += cppFieldSizeOf(prop.type, lib);
  }

  return DD({ modifiers: [Md.custom('inline')] }).func(
    `pack_${decl.name}`,
    [
      { name: 'p', type: T.c('KNativePointer') },
      { name: 'v', type: T.c(`const ${podType}&`) },
    ],
    T.c('void'),
    S.block(stmts)
  );
}

export function generateDataClassLayoutHeader(lib: GeneratorLibrary): string {
  const parts: string[] = [
    NATIVE_GENERATED_BANNER,
    '#pragma once',
    '#include <cstdint>',
    '#include <cstddef>',
    '',
    // Boilerplate read_*/write_* typed buffer accessors — generated via OST
    processNPrintCXX(buildBoilerplateHelpers()),
    '',
  ];

  const allDecls = lib.files
    .flatMap((f) => linearizeNamespaceMembers(f.entries))
    .filter((e) => isInterface(e)) as IDLInterface[];

  const dataClasses = allDecls.filter(
    (d) =>
      hasExtAttribute(d, IDLExtendedAttributes.DataClass) &&
      !(getExtAttribute(d, IDLExtendedAttributes.DataClass) === 'Spread')
  );

  const remaining = dataClasses.slice();
  const emitted = new Set<string>();
  const ordered: IDLInterface[] = [];

  const depsOf = (decl: IDLInterface): string[] => {
    const deps: string[] = [];
    decl.properties.forEach((prop) => {
      const t = lib.followTypedefs(prop.type);
      if (!isReferenceType(t)) return;
      const refDecl = lib.toDeclaration(t);
      if (
        isInterface(refDecl) &&
        hasExtAttribute(refDecl, IDLExtendedAttributes.DataClass) &&
        getExtAttribute(refDecl, IDLExtendedAttributes.DataClass) !== 'Spread'
      ) {
        deps.push(refDecl.name);
      }
    });
    return deps;
  };

  while (remaining.length > 0) {
    let progressed = false;
    for (let i = 0; i < remaining.length; i++) {
      const cand = remaining[i];
      const deps = depsOf(cand);
      if (deps.every((d) => emitted.has(d) || d === cand.name)) {
        ordered.push(cand);
        emitted.add(cand.name);
        remaining.splice(i, 1);
        progressed = true;
        i--;
      }
    }
    if (!progressed) {
      ordered.push(...remaining);
      break;
    }
  }

  for (const decl of ordered) {
    const structSize = cppStructureSize(decl, lib);

    // Struct definition, size constant, and codec functions — all via OST
    const declBlock: LWDeclaration[] = [buildPodStruct(decl, lib)];
    parts.push(processNPrintCXX(declBlock));
    parts.push('');

    // `constexpr size_t sizeof_X = N;` — no natural OST representation for a
    // top-level variable declaration; kept as a literal string.
    parts.push(`// DataClass: ${decl.name} (${structSize} bytes)`);
    parts.push(`constexpr size_t sizeof_${decl.name} = ${structSize};`);

    const codecFns: FunctionDeclaration[] = [
      ...buildPodFieldAccessors(decl, lib),
      buildPodUnpack(decl, lib),
      buildPodPack(decl, lib),
    ];
    parts.push(processNPrintCXX(codecFns));
    parts.push('');
  }

  return parts.join('\n');
}

// ─────────────────────────────────────────────────────────────────────────────
// Top-level entry point
// ─────────────────────────────────────────────────────────────────────────────

/**
 * Generate all native C++ files for the given library.
 *
 * @param lib             Generator library (IDL + config)
 * @param interopHeader   Include path from generated dir to the interop header
 * @returns               List of {relativePath, content} objects to write to disk
 */
export function generateNativeFiles(
  lib: GeneratorLibrary,
  interopHeader: string,
  selector: Selector,
  nativeWrappers?: Map<string, FunctionDeclaration[]>
): NativeGenOutput[];
export function generateNativeFiles(
  lib: GeneratorLibrary,
  options: NativeGenOptions,
  selector: Selector,
  nativeWrappers?: Map<string, FunctionDeclaration[]>
): NativeGenOutput[];
export function generateNativeFiles(
  lib: GeneratorLibrary,
  _interopHeaderOrOptions: string | NativeGenOptions,
  _selector: Selector,
  nativeWrappers?: Map<string, FunctionDeclaration[]>
): NativeGenOutput[] {
  const outputs: NativeGenOutput[] = [];

  const allDecls = lib.files
    .flatMap((f) => linearizeNamespaceMembers(f.entries))
    .filter((e) => isInterface(e)) as IDLInterface[];

  const consumers = allDecls.filter((d) => isConsumerInterface(d, lib));

  consumers.forEach((iface) => {
    const baseName = iface.name;
    const headerName = `${baseName}.gen.h`;
    const sourceName = `${baseName}.gen.cc`;

    // Use pre-collected wrappers from the main pass when available.
    // These were built by buildNativeImplWrapper via the selector system
    // during forEachSeed, avoiding a separate re-planning pass over IDL.
    const prebuiltWrappers = nativeWrappers?.get(baseName);
    if (prebuiltWrappers)
      outputs.push({
        relativePath: sourceName,
        content: generateInterfaceSourceFromWrappers(baseName, prebuiltWrappers, headerName),
      });
  });

  outputs.push({
    relativePath: 'dataclass-layout.gen.h',
    content: generateDataClassLayoutHeader(lib),
  });

  return outputs;
}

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

import { capitalize } from '@idlizer/core';
import {
  DebugUtils,
  IDLInterface,
  isInterface,
  hasExtAttribute,
  IDLExtendedAttributes,
  getFQName,
  createReferenceType,
  IDLBooleanType,
  IDLF32Type,
  IDLF64Type,
  IDLI16Type,
  IDLI32Type,
  IDLI64Type,
  IDLI8Type,
  IDLPointerType,
  IDLType,
  IDLU16Type,
  IDLU32Type,
  IDLU64Type,
  IDLU8Type,
  isEnum,
  isReferenceType,
} from '@idlizer/core/idl';
import { T, D, Md, Ts, DD, S, E, Vs, std, FunctionDeclaration, Hs, LWExpression, LWStatement } from '@idlizer/ost';
import { computeNativeLayout, makeStructureInfo } from '../../../inspect/dataLayout';
import { GO } from '../../../seed';
import { produceAlways, receiveAlways, selectDeclaration, SelectorBuilder } from '../../../engine/selector';
import { TYPES, INTEROP_NAMES } from '../../../shared';
import {
  useNativeDataClassBackend,
  nativeAddress,
  DATA_CLASS_INTEROP_METHOD,
  DATA_CLASS_INTEROP_ALIAS_METHOD,
  UNSAFE_WRITE_INT8,
  UNSAFE_READ_INT8,
  UNSAFE_READ_FLOAT32,
  UNSAFE_READ_FLOAT64,
  UNSAFE_READ_INT16,
  UNSAFE_READ_INT32,
  UNSAFE_READ_INT64,
  UNSAFE_WRITE_FLOAT32,
  UNSAFE_WRITE_FLOAT64,
  UNSAFE_WRITE_INT16,
  UNSAFE_WRITE_INT32,
  UNSAFE_WRITE_INT64,
} from './common';
import { terminate } from '@idlizer/kit';
import { GeneratorLibrary } from '../../../library';
import { isInterfaceWhitelisted } from '../../../configuration/filter';

function nativeZeroLiteral(type: IDLType, lib: GeneratorLibrary): LWExpression {
  type = lib.followTypedefs(type);
  if (type === IDLF32Type) return E.c('0.0f');
  if (type === IDLF64Type) return E.c('0.0');
  if (type === IDLI64Type || type === IDLU64Type || type === IDLPointerType) return E.c(0);
  return E.c(0);
}

function generateNativeWriteStatements(
  type: IDLType,
  param: LWExpression,
  addrExpr: LWExpression,
  lib: GeneratorLibrary,
  optional: boolean
): LWStatement[] {
  type = lib.followTypedefs(type);
  if (type === IDLBooleanType) {
    const normalizedBool = optional ? E.bin('??', param, E.c('false')) : param;
    return [
      S.if(normalizedBool, S.block([S.e(E.call(UNSAFE_WRITE_INT8, [addrExpr, E.c(1)]))])),
      S.if(E.unary('!', normalizedBool), S.block([S.e(E.call(UNSAFE_WRITE_INT8, [addrExpr, E.c(0)]))])),
    ];
  }
  if (type === IDLI8Type || type === IDLU8Type)
    return [
      S.e(E.call(UNSAFE_WRITE_INT8, [addrExpr, optional ? E.bin('??', param, nativeZeroLiteral(type, lib)) : param])),
    ];
  if (type === IDLI16Type || type === IDLU16Type)
    return [
      S.e(E.call(UNSAFE_WRITE_INT16, [addrExpr, optional ? E.bin('??', param, nativeZeroLiteral(type, lib)) : param])),
    ];
  if (type === IDLI32Type || type === IDLU32Type)
    return [
      S.e(E.call(UNSAFE_WRITE_INT32, [addrExpr, optional ? E.bin('??', param, nativeZeroLiteral(type, lib)) : param])),
    ];
  if (type === IDLF32Type)
    return [
      S.e(
        E.call(UNSAFE_WRITE_FLOAT32, [addrExpr, optional ? E.bin('??', param, nativeZeroLiteral(type, lib)) : param])
      ),
    ];
  if (type === IDLI64Type || type === IDLU64Type || type === IDLPointerType)
    return [
      S.e(E.call(UNSAFE_WRITE_INT64, [addrExpr, optional ? E.bin('??', param, nativeZeroLiteral(type, lib)) : param])),
    ];
  if (type === IDLF64Type)
    return [
      S.e(
        E.call(UNSAFE_WRITE_FLOAT64, [addrExpr, optional ? E.bin('??', param, nativeZeroLiteral(type, lib)) : param])
      ),
    ];
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) {
      const enumValue = optional
        ? E.bin('??', E.call(E.get(param, 'valueOf', [Hs.questionMark()]), []), E.c(0))
        : E.call(E.get(param, 'valueOf'), []);
      return [S.e(E.call(UNSAFE_WRITE_INT32, [addrExpr, enumValue]))];
    }
    if (isInterface(decl)) {
      if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
        if (!optional) {
          return [S.e(E.call(E.get(param, 'cloneTo'), [addrExpr, E.c(0)]))];
        }
        const nestedSize = computeNativeLayout(decl, lib).structureSize;
        return [
          S.if(param, S.block([S.e(E.call(E.get(param, 'cloneTo'), [addrExpr, E.c(0)]))])),
          S.if(
            E.unary('!', param),
            S.block([
              S.declaration('ii', Ts.prim.i32, true, E.c(0)),
              S.loop(
                E.bin('<', E.v('ii'), E.c(nestedSize)),
                S.block([
                  S.e(E.call(UNSAFE_WRITE_INT8, [nativeAddress(addrExpr, E.v('ii')), E.c(0)])),
                  S.e(E.bin('+=', E.v('ii'), E.c(1))),
                ])
              ),
            ])
          ),
        ];
      }
      const ptrExpr = optional ? E.bin('??', E.get(param, 'ptr', [Hs.questionMark()]), E.c(0)) : E.get(param, 'ptr');
      return [S.e(E.call(UNSAFE_WRITE_INT64, [addrExpr, ptrExpr]))];
    }
  }
  terminate(
    `generateNativeWriteStatements(): Cannot generate native write statements for type "${DebugUtils.debugPrintType(type)}". This type is not supported by the native DataClass backend. Supported types: primitives, enums, DataClass interfaces, and peer interfaces.`
  );
}

function generateNativeReadExpression(
  type: IDLType,
  addrExpr: LWExpression,
  lib: GeneratorLibrary,
  optional: boolean
): LWExpression {
  type = lib.followTypedefs(type);
  if (type === IDLBooleanType) return E.bin('!=', E.c(0), E.call(UNSAFE_READ_INT8, [addrExpr]));
  if (type === IDLI8Type || type === IDLU8Type) return E.call(UNSAFE_READ_INT8, [addrExpr]);
  if (type === IDLI16Type || type === IDLU16Type) return E.call(UNSAFE_READ_INT16, [addrExpr]);
  if (type === IDLI32Type || type === IDLU32Type) return E.call(UNSAFE_READ_INT32, [addrExpr]);
  if (type === IDLF32Type) return E.call(UNSAFE_READ_FLOAT32, [addrExpr]);
  if (type === IDLI64Type || type === IDLU64Type || type === IDLPointerType)
    return E.call(UNSAFE_READ_INT64, [addrExpr]);
  if (type === IDLF64Type) return E.call(UNSAFE_READ_FLOAT64, [addrExpr]);
  if (isReferenceType(type)) {
    const decl = lib.toDeclaration(type);
    if (isEnum(decl)) {
      return E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'fromValue'), [
        E.call(UNSAFE_READ_INT32, [addrExpr]),
      ]);
    }
    if (isInterface(decl)) {
      if (hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
        return E.instance2(GO.typeName(createReferenceType(decl)), [addrExpr, E.c(0), E.c('false')]);
      }
      const pointerExpr = E.call(UNSAFE_READ_INT64, [addrExpr]);
      if (optional) {
        return E.call(E.get(E.v('InteropUtils'), 'maybeFromPointer'), [
          pointerExpr,
          E.lambda(
            [{ name: 'ptr', type: T.c(TYPES.pointer) }],
            S.block([S.return(E.instance2(GO.typeName(createReferenceType(decl)), [E.v('ptr'), E.c('true')]))])
          ),
        ]);
      }
      return E.instance2(GO.typeName(createReferenceType(decl)), [pointerExpr, E.c('true')]);
    }
  }
  terminate(
    `generateNativeReadExpression(): Cannot generate native read expression for type "${DebugUtils.debugPrintType(type)}". This type is not supported by the native DataClass backend. Supported types: primitives, enums, DataClass interfaces, and peer interfaces.`
  );
}

export const classDataProducer = SelectorBuilder.single<IDLInterface>({
  select: selectDeclaration(isInterface, (x) => hasExtAttribute(x, IDLExtendedAttributes.DataClass)),
  makeDeclaration(decl, lib) {
    if (!isInterfaceWhitelisted(getFQName(decl), lib)) {
      return { continuation: T.c(getFQName(decl)), declarations: [] };
    }

    lib.tracker.track(decl);
    const name = getFQName(decl);

    if (useNativeDataClassBackend(lib)) {
      const layout = computeNativeLayout(decl, lib);
      const ptrName = 'ptr';
      const offsetName = 'offset';
      return {
        continuation: T.c(name),
        declarations: [
          D.class(
            name,
            [
              {
                name: 'peer',
                type: T.c(TYPES.finalizable),
                modifiers: [Md.private()],
              },
              { name: offsetName, type: Ts.prim.i32, modifiers: [Md.private()] },
            ],
            [
              DD({ modifiers: [Md.static()] }).func(
                'getFinalizer',
                [],
                T.c(TYPES.pointer),
                S.block([S.return(E.call(E.get(E.v(INTEROP_NAMES.InteropNativeModule), '_GetMallocFinalizer'), []))])
              ),
              DD({ modifiers: [Md.getter()] }).func(
                ptrName,
                [],
                T.c(TYPES.pointer),
                S.block([S.return(E.get(E.get(Vs.self, 'peer'), 'ptr'))])
              ),
              D.func(
                std.names.members.ctor,
                decl.properties.map((param) => {
                  let paramType = GO.typeName(param.type);
                  if (param.isOptional) {
                    paramType = Ts.union([paramType, Ts.prim.undefined]);
                  }
                  return { name: param.name, type: paramType };
                }),
                Ts.prim.void,
                S.block([
                  S.declaration(
                    'rawPtr',
                    T.c(TYPES.pointer),
                    true,
                    E.call(E.get(E.v(INTEROP_NAMES.InteropNativeModule), '_Malloc'), [E.c(layout.structureSize)])
                  ),
                  S.e(
                    E.bin(
                      '=',
                      E.get(Vs.self, 'peer'),
                      E.instance2(T.c(TYPES.finalizable), [
                        E.v('rawPtr'),
                        E.call(E.get(E.type(T.c(name)), 'getFinalizer'), []),
                        E.c('true'),
                      ])
                    )
                  ),
                  S.e(E.bin('=', E.get(Vs.self, offsetName), E.c(0))),
                  ...decl.properties.flatMap((prop, idx) => {
                    const addr = nativeAddress(
                      E.get(Vs.self, ptrName),
                      E.bin('+', E.get(Vs.self, offsetName), E.c(layout.offsets[idx]))
                    );
                    return generateNativeWriteStatements(prop.type, E.v(prop.name), addr, lib, prop.isOptional);
                  }),
                ])
              ),
              D.func(
                std.names.members.ctor,
                [
                  { name: ptrName, type: T.c(TYPES.pointer) },
                  { name: 'off', type: Ts.prim.i32 },
                  { name: 'managed', type: Ts.prim.boolean },
                ],
                Ts.prim.void,
                S.block([
                  S.e(
                    E.bin(
                      '=',
                      E.get(Vs.self, 'peer'),
                      E.instance2(T.c(TYPES.finalizable), [
                        E.v(ptrName),
                        E.call(E.get(E.type(T.c(name)), 'getFinalizer'), []),
                        E.v('managed'),
                      ])
                    )
                  ),
                  S.e(E.bin('=', E.get(Vs.self, offsetName), E.v('off'))),
                ])
              ),
              DD({ modifiers: [Md.static()] }).func(
                'create',
                decl.properties.map((param) => {
                  let paramType = GO.typeName(param.type);
                  if (param.isOptional) {
                    paramType = Ts.union([paramType, Ts.prim.undefined]);
                  }
                  return { name: param.name, type: paramType };
                }),
                T.c(name),
                S.block([
                  S.return(
                    E.instance2(
                      T.c(name),
                      decl.properties.map((param) => E.v(param.name))
                    )
                  ),
                ])
              ),
              DD({ modifiers: [Md.static()] }).func(
                'empty',
                [],
                T.c(name),
                S.block([
                  S.declaration(
                    'rawPtr',
                    T.c(TYPES.pointer),
                    true,
                    E.call(E.get(E.v(INTEROP_NAMES.InteropNativeModule), '_Malloc'), [E.c(layout.structureSize)])
                  ),
                  S.return(E.instance2(T.c(name), [E.v('rawPtr'), E.c(0), E.c('true')])),
                ])
              ),
              ...decl.properties.flatMap((param, idx) => {
                const accessors: FunctionDeclaration[] = [];
                const addr = nativeAddress(
                  E.get(Vs.self, ptrName),
                  E.bin('+', E.get(Vs.self, offsetName), E.c(layout.offsets[idx]))
                );
                const getter = DD({ modifiers: [Md.getter()] }).func(
                  param.name,
                  [],
                  param.isOptional ? Ts.union([GO.typeName(param.type), Ts.prim.undefined]) : GO.typeName(param.type),
                  S.block([S.return(generateNativeReadExpression(param.type, addr, lib, param.isOptional))])
                );
                accessors.push(getter);
                if (!param.isReadonly) {
                  const setter = DD({ modifiers: [Md.setter()] }).func(
                    param.name,
                    [
                      {
                        name: 'value',
                        type: param.isOptional
                          ? Ts.union([GO.typeName(param.type), Ts.prim.undefined])
                          : GO.typeName(param.type),
                      },
                    ],
                    Ts.prim.void,
                    S.block(generateNativeWriteStatements(param.type, E.v('value'), addr, lib, param.isOptional))
                  );
                  accessors.push(setter);
                }
                return accessors;
              }),
              ...decl.properties.map((param, i) =>
                D.func(
                  'with' + capitalize(param.name),
                  [
                    {
                      name: 'value',
                      type: param.isOptional
                        ? Ts.union([GO.typeName(param.type), Ts.prim.undefined])
                        : GO.typeName(param.type),
                    },
                  ],
                  T.c(name),
                  S.block([
                    S.return(
                      E.instance2(
                        T.c(name),
                        decl.properties.map((p, j) => (i === j ? E.v('value') : E.get(Vs.self, p.name)))
                      )
                    ),
                  ])
                )
              ),
              D.func(
                DATA_CLASS_INTEROP_METHOD,
                [],
                T.c(TYPES.pointer),
                S.block([S.return(nativeAddress(E.get(Vs.self, ptrName), E.get(Vs.self, offsetName)))])
              ),
              D.func(
                DATA_CLASS_INTEROP_ALIAS_METHOD,
                [],
                T.c(TYPES.pointer),
                S.block([S.return(E.call(E.get(Vs.self, DATA_CLASS_INTEROP_METHOD), []))])
              ),
              D.func(
                'cloneTo',
                [
                  { name: 'dst', type: T.c(TYPES.pointer) },
                  { name: 'dstOffset', type: Ts.prim.i32 },
                ],
                Ts.prim.void,
                S.block([
                  // Temporary workaround: keep memcpy disabled and copy byte-by-byte.
                  // S.e(E.call(E.get(E.v(INTEROP_NAMES.InteropNativeModule), '_Memcpy'), [
                  //     nativeAddress(E.v('dst'), E.v('dstOffset')),
                  //     nativeAddress(E.get(Vs.self, ptrName), E.get(Vs.self, offsetName)),
                  //     E.c(layout.structureSize)
                  // ])),
                  S.declaration('ii', Ts.prim.i32, true, E.c(0)),
                  S.loop(
                    E.bin('<', E.v('ii'), E.c(layout.structureSize)),
                    S.block([
                      S.e(
                        E.call(UNSAFE_WRITE_INT8, [
                          nativeAddress(nativeAddress(E.v('dst'), E.v('dstOffset')), E.v('ii')),
                          E.call(UNSAFE_READ_INT8, [
                            nativeAddress(
                              nativeAddress(E.get(Vs.self, ptrName), E.get(Vs.self, offsetName)),
                              E.v('ii')
                            ),
                          ]),
                        ])
                      ),
                      S.e(E.bin('+=', E.v('ii'), E.c(1))),
                    ])
                  ),
                ])
              ),
            ],
            { kind: 'class' }
          ),
        ],
      };
    }

    const info = makeStructureInfo(decl, lib);
    const bufferName = 'memory';
    const offsetName = 'offset';
    return {
      continuation: T.c(name),
      declarations: [
        D.class(
          name,
          [
            { name: bufferName, type: info.bufferType, modifiers: [Md.private()] },
            { name: offsetName, type: Ts.prim.i32, modifiers: [Md.private()] },
          ],
          [
            D.func(
              std.names.members.ctor,
              decl.properties.map((param) => {
                let paramType = GO.typeName(param.type);
                if (param.isOptional) {
                  paramType = Ts.union([paramType, Ts.prim.undefined]);
                }
                return {
                  name: param.name,
                  type: paramType,
                };
              }),
              Ts.prim.void,
              S.block([
                S.e(E.bin('=', E.get(Vs.self, bufferName), info.init())),
                S.e(E.bin('=', E.get(Vs.self, offsetName), E.c(0))),
                ...decl.properties.flatMap((prop, idx) =>
                  info.assignTo(idx, E.get(Vs.self, offsetName), E.get(Vs.self, bufferName), E.v(prop.name))
                ),
              ])
            ),
            D.func(
              std.names.members.ctor,
              [
                { name: 'buf', type: info.bufferType },
                { name: 'off', type: Ts.prim.i32 },
              ],
              Ts.prim.void,
              S.block([
                S.e(E.bin('=', E.get(Vs.self, bufferName), E.v('buf'))),
                S.e(E.bin('=', E.get(Vs.self, offsetName), E.v('off'))),
              ])
            ),
            DD({ modifiers: [Md.static()] }).func(
              'create',
              decl.properties.map((param) => {
                let paramType = GO.typeName(param.type);
                if (param.isOptional) {
                  paramType = Ts.union([paramType, Ts.prim.undefined]);
                }
                return {
                  name: param.name,
                  type: paramType,
                };
              }),
              T.c(name),
              S.block([
                S.return(
                  E.instance2(
                    T.c(name),
                    decl.properties.map((param) => E.v(param.name))
                  )
                ),
              ])
            ),
            DD({ modifiers: [Md.static()] }).func(
              'empty',
              [],
              T.c(name),
              S.block([
                S.declaration(bufferName, info.bufferType, true, info.init()),
                S.return(E.instance2(T.c(name), [E.v(bufferName), E.c(0)])),
              ])
            ),
            ...decl.properties.flatMap((param, idx) => {
              const [stmt, expr] = info.readFrom(idx, E.get(Vs.self, offsetName), E.get(Vs.self, bufferName));
              const accessors: FunctionDeclaration[] = [];
              const getter = DD({ modifiers: [Md.getter()] }).func(
                param.name,
                [],
                param.isOptional ? Ts.union([GO.typeName(param.type), Ts.prim.undefined]) : GO.typeName(param.type),
                S.block([...stmt, S.return(expr)])
              );
              accessors.push(getter);
              if (!param.isReadonly) {
                const setter = DD({ modifiers: [Md.setter()] }).func(
                  param.name,
                  [
                    {
                      name: 'value',
                      type: param.isOptional
                        ? Ts.union([GO.typeName(param.type), Ts.prim.undefined])
                        : GO.typeName(param.type),
                    },
                  ],
                  Ts.prim.void,
                  S.block(info.assignTo(idx, E.get(Vs.self, offsetName), E.get(Vs.self, bufferName), E.v('value')))
                );
                accessors.push(setter);
              }
              return accessors;
            }),
            ...decl.properties.map((param, i) => {
              return D.func(
                'with' + capitalize(param.name),
                [
                  {
                    name: 'value',
                    type: param.isOptional
                      ? Ts.union([GO.typeName(param.type), Ts.prim.undefined])
                      : GO.typeName(param.type),
                  },
                ],
                T.c(name),
                S.block([
                  S.return(
                    E.instance2(
                      T.c(name),
                      decl.properties.map((p, j) => {
                        if (i === j) {
                          return E.v('value');
                        }
                        return E.get(Vs.self, p.name);
                      })
                    )
                  ),
                ])
              );
            }),
            D.func(
              DATA_CLASS_INTEROP_METHOD,
              [],
              info.bufferType,
              S.block([
                S.if(E.bin('==', E.get(Vs.self, offsetName), E.c(0)), S.block([S.return(E.get(Vs.self, bufferName))])),
                S.declaration('clonedBuff', info.bufferType, true, info.init()),
                S.e(E.call(E.get(Vs.self, 'cloneTo'), [E.v('clonedBuff'), E.c(0)])),
                S.return(E.v('clonedBuff')),
              ])
            ),
            D.func(
              DATA_CLASS_INTEROP_ALIAS_METHOD,
              [],
              info.bufferType,
              S.block([S.return(E.call(E.get(Vs.self, DATA_CLASS_INTEROP_METHOD), []))])
            ),
            D.func(
              'cloneTo',
              [
                { name: 'dst', type: info.bufferType },
                { name: 'dstOffset', type: Ts.prim.i32 },
              ],
              Ts.prim.void,
              S.block(info.clone(E.get(Vs.self, bufferName), E.get(Vs.self, offsetName), E.v('dst'), E.v('dstOffset')))
            ),
          ],
          { kind: 'class' }
        ),
      ],
    };
  },
  fromNative(decl, returnValue, context) {
    if (useNativeDataClassBackend(context.lib)) {
      const ref = GO.typeName(createReferenceType(decl));
      return {
        expectedType: Ts.prim.void,
        returnExpression: E.v('returnBuffer'),
        beforeNativeStatements: [S.declaration('returnBuffer', ref, true, E.call(E.get(E.type(ref), 'empty'), []))],
        extendCallArguments: [
          {
            name: 'returnBuffer',
            expression: E.call(E.get(E.v('returnBuffer'), DATA_CLASS_INTEROP_METHOD), []),
            type: T.c(TYPES.pointer),
          },
        ],
        producer: produceAlways((retVal) => ({
          returnValue: E.call(E.v(`pack_${decl.name}`), [E.v('returnBuffer'), retVal]),
        })),
      };
    }
    const info = makeStructureInfo(decl, context.lib);
    if (info.isWriteable) {
      const ref = GO.typeName(createReferenceType(decl));
      return {
        expectedType: Ts.prim.void,
        returnExpression: E.v('returnBuffer'),
        beforeNativeStatements: [S.declaration('returnBuffer', ref, true, E.call(E.get(E.type(ref), 'empty'), []))],
        extendCallArguments: [
          {
            name: 'returnBuffer',
            expression: E.call(E.get(E.v('returnBuffer'), DATA_CLASS_INTEROP_METHOD), []),
            type: info.bufferType,
          },
        ],
      };
    }
    return {
      expectedType: info.bufferType,
      returnExpression: E.instance2(GO.typeName(createReferenceType(decl)), [returnValue]),
    };
  },
  toNative(decl, param, context) {
    if (useNativeDataClassBackend(context.lib)) {
      const podVarName = 'podLocalVar';
      return {
        arguments: [
          {
            expression: E.get(param, 'ptr'),
            type: T.c(TYPES.pointer),
            bridgeType: T.c(`${decl.name}_Pod`),
          },
        ],
        receiver: receiveAlways(([param]) => ({
          prepareStatements: [
            S.declaration(podVarName, T.c(`${decl.name}_Pod`), false, E.call(E.v(`unpack_${decl.name}`), [param])),
          ],
          arguments: [
            {
              expression: E.v(podVarName),
              type: T.c(`${decl.name}_Pod`),
            },
          ],
        })),
      };
    }
    const info = makeStructureInfo(decl, context.lib);
    return {
      arguments: [
        {
          expression: E.call(E.get(param, DATA_CLASS_INTEROP_METHOD), []),
          type: info.bufferType,
        },
      ],
    };
  },
});

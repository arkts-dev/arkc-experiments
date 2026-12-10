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
  IDLMethod,
  createMethod,
  createParameter,
  IDLVoidType,
  linkParentBack,
  IDLContainerUtils,
  IDLType,
  isContainerType,
  isOptionalType,
  isPrimitiveType,
  isReferenceType,
  isUnionType,
} from '@idlizer/core/idl';
import { T, FunctionDeclaration, DD, Md, S, E, Vs, D, std, Ts, LWStatement, LWType, DecoratorKind } from '@idlizer/ost';
import { GO } from '../../../seed';
import { produceAlways, receiveAlways, selectDeclaration, SelectorBuilder } from '../../../engine/selector';
import { DIRECT_ANNOTATION, NATIVE_TYPES, TYPES } from '../../../shared';
import { KNOWN_PRIMITIVE_TYPES } from './common';
import { terminate } from '@idlizer/kit';
import { GeneratorLibrary } from '../../../library';
import { evalBlacklistMethodFilter, isInterfaceWhitelisted, isWhitelistedMember } from '../../../configuration/filter';
import { guessNativeModuleFunctionByParent } from '../../../configuration/naming';
import { force } from '../../../utils';

function guessNativeModuleFinalizerName(parent: IDLInterface) {
  return guessNativeModuleFunctionByParent(parent) + 'GetFinalizer';
}

function printIDLTypeForce(type: IDLType, lib: GeneratorLibrary): LWType {
  type = lib.followTypedefs(type);
  if (isPrimitiveType(type)) {
    if (KNOWN_PRIMITIVE_TYPES.has(type)) {
      return force(KNOWN_PRIMITIVE_TYPES.get(type))[0];
    }
  }
  if (isContainerType(type)) {
    if (IDLContainerUtils.isSequence(type)) {
      return Ts.array(printIDLTypeForce(type.elementType[0], lib));
    }
    if (IDLContainerUtils.isRecord(type)) {
      return Ts.map(printIDLTypeForce(type.elementType[0], lib), printIDLTypeForce(type.elementType[1], lib));
    }
  }
  if (isUnionType(type)) {
    return Ts.union(type.types.map((t) => printIDLTypeForce(t, lib)));
  }
  if (isOptionalType(type)) {
    return Ts.optional(printIDLTypeForce(type.type, lib));
  }
  if (isReferenceType(type)) {
    return T.c(type.name, ...(type.typeArguments?.map((t) => printIDLTypeForce(t, lib)) ?? []));
  }
  terminate(
    `printIDLTypeForce(): Cannot convert IDL type "${DebugUtils.debugPrintType(type)}" to LWType. This type is not supported by the peer producer. Supported types: primitives, sequences, records, unions, optionals, and references.`
  );
}

function generateCustomMethod(method: IDLMethod, lib: GeneratorLibrary): FunctionDeclaration {
  const body: LWStatement[] = [];
  const callee = E.get(E.v('custom'), 'impl' + getFQName(method).split('.').map(capitalize).join(''));
  const callArgs = method.parameters.map((param) => E.v(param.name));
  if (!method.isStatic) {
    callArgs.unshift(Vs.self);
  }
  const call = E.call(callee, callArgs);
  if (method.returnType === IDLVoidType) {
    body.push(S.e(call));
  } else {
    body.push(S.return(call));
  }
  return D.func(
    method.name,
    method.parameters.map((p) => ({ name: p.name, type: printIDLTypeForce(p.type, lib) })),
    printIDLTypeForce(method.returnType, lib),
    S.block(body)
  );
}

export const classPeerProducer = SelectorBuilder.single<IDLInterface>({
  select: selectDeclaration(isInterface, (x) => !hasExtAttribute(x, IDLExtendedAttributes.DataClass)),
  makeDeclaration(decl, lib, selector) {
    if (!isInterfaceWhitelisted(getFQName(decl), lib)) {
      return { continuation: T.c(getFQName(decl)), declarations: [] };
    }

    lib.tracker.track(decl);

    const name = getFQName(decl);

    const nativeModuleMethods: FunctionDeclaration[] = [];
    const generatedMethods: FunctionDeclaration[] = [];
    const nativeBridgeMethods: FunctionDeclaration[] = [];

    // finalizers
    const nmFinalizerName = guessNativeModuleFinalizerName(decl);
    generatedMethods.push(
      DD({ modifiers: [Md.static()] }).func(
        'getFinalizer',
        [],
        T.c(TYPES.pointer),
        S.block([S.return(E.call(E.get(E.v(lib.config.nativeModule), nmFinalizerName), []))])
      )
    );
    nativeModuleMethods.push(
      DD({ modifiers: [Md.static(), Md.native()] }).func(
        nmFinalizerName,
        [],
        T.c(TYPES.pointer),
        undefined,
        lib.config.generated.useDirect ? [{ kind: DecoratorKind.SimpleAnnotation, name: DIRECT_ANNOTATION }] : []
      )
    );
    lib.config.generated.native.forEach((desc) => {
      nativeBridgeMethods.push(
        D.func(
          'impl' + nmFinalizerName,
          [],
          T.c(NATIVE_TYPES.nativePointer),
          S.block([S.return(E.cast(E.unary('&', E.v('defaultFinalizer')), T.c(NATIVE_TYPES.nativePointer)))]),
          [
            { kind: DecoratorKind.SimpleAnnotation, name: 'backendTag', value: desc.tag },
            ...(lib.config.generated.useDirect
              ? [{ kind: DecoratorKind.SimpleAnnotation, name: DIRECT_ANNOTATION } as const]
              : []),
          ]
        )
      );
    });

    if (!lib.config.generated.inheritedFinalizer) {
      // ptr
      generatedMethods.push(
        DD({ modifiers: [Md.getter()] }).func(
          'ptr',
          [],
          T.c(TYPES.pointer),
          S.block([S.return(E.get(E.get(Vs.self, 'peer'), 'ptr'))])
        )
      );

      // constructor
      generatedMethods.push(
        D.func(
          std.names.members.ctor,
          [
            { name: 'ptr', type: T.c(TYPES.pointer) },
            { name: 'managed', type: Ts.prim.boolean },
          ],
          Ts.prim.void,
          S.block([
            S.e(
              E.bin(
                '=',
                E.get(Vs.self, 'peer'),
                E.instance2(T.c(TYPES.finalizable), [
                  E.v('ptr'),
                  E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'getFinalizer'), []),
                  E.v('managed'),
                ])
              )
            ),
          ])
        )
      );
    } else {
      // constructor
      generatedMethods.push(
        D.func(
          std.names.members.ctor,
          [
            { name: 'ptr', type: T.c(TYPES.pointer) },
            { name: 'managed', type: Ts.prim.boolean },
          ],
          Ts.prim.void,
          S.block([
            S.e(
              E.call(Vs.base, [
                E.v('ptr'),
                E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'getFinalizer'), []),
                E.v('managed'),
              ])
            ),
          ])
        )
      );
    }

    // regular methods
    const methodsToGenerate: IDLMethod[] = [];
    decl.properties.forEach((prop) => {
      if (!isWhitelistedMember(getFQName(decl), prop, lib)) {
        return;
      }
      if (lib.config.declarations.censor.methods.some((pred) => evalBlacklistMethodFilter(pred, lib, prop))) {
        return;
      }

      let isSetter = true;
      let isGetter = true;

      const accessAttrs = prop.extendedAttributes
        ?.filter((attr) => attr.name === IDLExtendedAttributes.Accessor)
        .map((attr) => attr.value ?? '')
        .join(',');
      if (accessAttrs) {
        isGetter = false;
        isSetter = false;
        if (accessAttrs.includes('Getter')) {
          isGetter = true;
        }
        if (accessAttrs.includes('Setter')) {
          isSetter = true;
        }
      }

      lib.tracker.track(prop);
      if (isSetter) {
        const proxySetMethod = createMethod(
          'set' + capitalize(prop.name),
          [createParameter('value', prop.type)],
          IDLVoidType
        );
        proxySetMethod.extendedAttributes = prop.extendedAttributes?.slice();
        proxySetMethod.parent = decl;
        linkParentBack(proxySetMethod);
        generatedMethods.push(
          DD({ modifiers: [Md.setter()] }).func(
            prop.name,
            [{ name: 'val', type: GO.typeName(prop.type) }],
            Ts.prim.void,
            S.block([S.return(E.call(E.get(Vs.self, proxySetMethod.name), [E.v('val')]))])
          )
        );
        methodsToGenerate.push(proxySetMethod);
      }
      if (isGetter) {
        const proxyGetMethod = createMethod('get' + capitalize(prop.name), [], prop.type);
        proxyGetMethod.parent = decl;
        proxyGetMethod.extendedAttributes = prop.extendedAttributes?.slice();
        linkParentBack(proxyGetMethod);
        generatedMethods.push(
          DD({ modifiers: [Md.getter()] }).func(
            prop.name,
            [],
            GO.typeName(prop.type),
            S.block([S.return(E.call(E.get(Vs.self, proxyGetMethod.name), []))])
          )
        );
        methodsToGenerate.push(proxyGetMethod);
      }
    });
    decl.methods.forEach((method) => {
      if (!isWhitelistedMember(getFQName(decl), method, lib)) {
        return;
      }
      if (lib.config.declarations.censor.methods.some((pred) => evalBlacklistMethodFilter(pred, lib, method))) {
        return;
      }
      methodsToGenerate.push(method);
    });
    const censoredMethods: IDLMethod[] = [];
    methodsToGenerate.forEach((method) => {
      if (
        method.parameters
          .map((p) => p.type)
          .concat(method.returnType)
          .some((t) => !selector.isRegistered(t, lib) || lib.isCustom(t))
      ) {
        generatedMethods.push(generateCustomMethod(method, lib));
        return;
      }
      censoredMethods.push(method);
    });
    censoredMethods.forEach((method) => {
      lib.tracker.track(method);
      const { managedBridgeFunction, nativeModuleSignature, nativeBridgeFunctions } = selector.interopBridges(
        method,
        lib
      );
      nativeBridgeFunctions.forEach((func) => {
        nativeBridgeMethods.push(func);
      });
      generatedMethods.push(managedBridgeFunction);
      nativeModuleMethods.push(nativeModuleSignature);
    });

    return {
      continuation: T.c(name),
      declarations: [
        lib.config.generated.inheritedFinalizer
          ? D.class(name, [], generatedMethods, {
              kind: 'class',
              base: T.c(TYPES.finalizable),
            })
          : D.class(name, [{ name: 'peer', type: T.c(TYPES.finalizable) }], generatedMethods),
        D.class(lib.config.nativeModule, [], nativeModuleMethods),
        ...nativeBridgeMethods,
      ],
    };
  },
  fromNative(decl, returnParam, context) {
    const foundNoManaged = !!context.attrs.find((x) => x.name === 'Managed' && x.value === 'false');
    const managedExp = foundNoManaged ? E.c('false') : E.c('true');
    return {
      expectedType: T.c(TYPES.pointer),
      returnExpression: E.instance2(GO.typeName(createReferenceType(decl)), [returnParam, managedExp]),
      expectedBridgeType: T.c(NATIVE_TYPES.nativePointer),
      producer: produceAlways((cReturnVal) => ({
        returnValue: cReturnVal,
      })),
    };
  },
  toNative(_, param) {
    return {
      arguments: [
        {
          expression: E.get(param, 'ptr'),
          type: T.c(TYPES.pointer),
          bridgeType: T.c(NATIVE_TYPES.nativePointer),
        },
      ],
      receiver: receiveAlways(([arg]) => ({
        arguments: [
          {
            expression: arg,
            type: T.c(NATIVE_TYPES.nativePointer),
          },
        ],
      })),
    };
  },
});

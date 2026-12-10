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
  IDLType,
  IDLExtendedAttribute,
  isInterface,
  createReferenceType,
  IDLVoidType,
  IDLThisType,
  printType,
  getFQName,
} from '@idlizer/core/idl';
import {
  FunctionDeclaration,
  Modifier,
  Md,
  LWExpression,
  Vs,
  E,
  LWStatement,
  LWType,
  Ts,
  S,
  LWKind,
  DD,
  DecoratorKind,
} from '@idlizer/ost';
import { GeneratorLibrary } from '../library';
import { GO } from '../seed';
import { DIRECT_ANNOTATION } from '../shared';
import { Selector } from './selector';
import { guessNativeModuleFunctionName } from '../configuration/naming';
import { logger } from '@idlizer/kit';

interface NativeFunctionDescription {
  nativeBody: LWStatement[];
  nativeParams: FunctionDeclaration['parameters'];
  endPointArgs: [LWExpression, LWType][];
  nativeReturnType: LWType;
  nativeBroken: boolean;
  backendTag: string;
}

export interface InteropBridgeResult {
  managedBridgeFunction: FunctionDeclaration;
  nativeModuleSignature: FunctionDeclaration;
  nativeBridgeFunctions: FunctionDeclaration[];
}

export function generateInteropBridge(
  method: IDLMethod,
  lib: GeneratorLibrary,
  selector: Selector
): InteropBridgeResult {
  const modifiers: Modifier[] = [];
  if (method.isStatic) {
    modifiers.push(Md.static());
  }

  const commonAttrs = method.extendedAttributes ?? [];
  const universalParameters: {
    name: string;
    expr: LWExpression;
    type: IDLType;
    bridgeType?: IDLType;
    attrs: IDLExtendedAttribute[];
  }[] = [];

  if (!method.isStatic && method.parent && isInterface(method.parent)) {
    universalParameters.push({
      name: 'self',
      expr: Vs.self,
      type: createReferenceType(method.parent),
      attrs: commonAttrs,
    });
  }
  method.parameters.forEach((param) => {
    universalParameters.push({
      name: param.name,
      expr: E.v(param.name),
      type: param.type,
      attrs: commonAttrs.concat(param.extendedAttributes ?? []),
    });
  });

  const nmName = guessNativeModuleFunctionName(method);
  const nmParams: FunctionDeclaration['parameters'] = [];
  const nmArgs: LWExpression[] = [];
  const bridgeBody: LWStatement[] = [];

  const nativeFunctionsDesc: NativeFunctionDescription[] = [];
  lib.config.generated.native.forEach((backend) => {
    nativeFunctionsDesc.push({
      nativeBroken: backend.skip.includes(getFQName(method)),
      endPointArgs: [],
      nativeBody: [],
      nativeParams: [],
      nativeReturnType: Ts.prim.void,
      backendTag: backend.tag,
    });
  });

  const usedParamNames = new Set<string>();
  const makeParamName = (name: string) => {
    let newName = name;
    let nameCounter = 0;
    while (usedParamNames.has(newName)) {
      newName = name + nameCounter.toFixed(0);
      ++nameCounter;
    }
    usedParamNames.add(newName);
    return newName;
  };

  universalParameters.forEach((param) => {
    const toDesc = selector.toNative(param.type, param.expr, { attrs: param.attrs, lib });
    const { arguments: args, prepareStatements, receiver: receiverBuilder } = toDesc;
    bridgeBody.push(...(prepareStatements ?? []));
    const nmAddedParams: {
      name: string;
      type: LWType;
      bridgeType?: LWType;
    }[] = [];
    args.forEach(({ expression, type, bridgeType }) => {
      nmArgs.push(expression);
      nmAddedParams.push({
        name: makeParamName(param.name),
        type,
        bridgeType,
      });
    });
    nativeFunctionsDesc.forEach((desc) => {
      const receiver = receiverBuilder?.(desc.backendTag);
      if (receiver) {
        const nativeSide = receiver(nmAddedParams.map((p) => E.v(p.name)));
        nativeSide.arguments.forEach((cArg) => {
          desc.endPointArgs.push([cArg.expression, cArg.type]);
        });
        if (nativeSide.prepareStatements) {
          desc.nativeBody.push(...nativeSide.prepareStatements);
        }
      } else {
        logger.debug('CONVERTOR TO MANGED WAS NOT FOUND FOR', printType(param.type, {}));
        desc.nativeBroken = true;
      }
      desc.nativeParams.push(
        ...nmAddedParams.map((p) => ({
          name: p.name,
          type: p.bridgeType ?? p.type,
        }))
      );
    });
    nmAddedParams.forEach((param) => {
      nmParams.push(param);
    });
  });
  let nmReturnType: LWType = Ts.prim.void;
  let nativeReturnType: LWType = Ts.prim.void;
  const theNativeCall = E.call(E.get(E.v(lib.config.nativeModule), nmName), nmArgs);
  if (method.returnType === IDLVoidType || method.returnType === IDLThisType) {
    bridgeBody.push(S.e(theNativeCall));
    nativeFunctionsDesc.forEach((desc) => {
      const theCCall =
        selector.selectNativeName(desc.backendTag, method, desc.endPointArgs, Ts.prim.void) ??
        E.call(
          E.v(guessNativeModuleFunctionName(method)),
          desc.endPointArgs.map((x) => x[0])
        );
      desc.nativeBody.push(S.e(theCCall));
    });
    if (method.returnType === IDLThisType) {
      bridgeBody.push(S.return(Vs.self));
    }
  } else {
    const RETVAL = 'retval';
    const NATIVE_RETVAL = 'retval';
    const {
      returnExpression,
      expectedType,
      expectedBridgeType,
      beforeNativeStatements,
      afterNativeStatements,
      extendCallArguments,
      producer: producerBuilder,
    } = selector.fromNative(method.returnType, E.v(RETVAL), { attrs: commonAttrs, lib });
    if (extendCallArguments) {
      extendCallArguments.forEach((extArg) => {
        nmArgs.push(extArg.expression);
        nmParams.push({ name: extArg.name, type: extArg.type });
      });
    }
    nmReturnType = expectedType;
    bridgeBody.push(...(beforeNativeStatements ?? []));
    if (nmReturnType.kind === LWKind.ValueType && nmReturnType.name === Ts.prim.void.name) {
      bridgeBody.push(S.e(theNativeCall));
    } else {
      bridgeBody.push(S.declaration(RETVAL, expectedType, true, theNativeCall));
    }
    bridgeBody.push(...(afterNativeStatements ?? []));
    bridgeBody.push(S.return(returnExpression));

    nativeFunctionsDesc.forEach((desc) => {
      const producer = producerBuilder?.(desc.backendTag);
      if (producer) {
        nativeReturnType = expectedBridgeType ?? expectedType;
        const theCCall = selector.selectNativeName(desc.backendTag, method, desc.endPointArgs, nativeReturnType);
        const nativeProducer = producer(E.v(NATIVE_RETVAL), extendCallArguments?.map((e) => E.v(e.name)) ?? []);
        desc.nativeBody.push(...(nativeProducer.beforeCall ?? []));
        if (nmReturnType.kind === LWKind.ValueType && nmReturnType.name === Ts.prim.void.name) {
          desc.nativeBody.push(S.e(theCCall));
        } else {
          desc.nativeBody.push(S.declaration(NATIVE_RETVAL, nativeReturnType, true, theCCall));
        }
        desc.nativeBody.push(...(nativeProducer.afterCall ?? []));
        desc.nativeBody.push(S.return(nativeProducer.returnValue));
      } else {
        logger.debug('CONVERTOR FROM NATIVE WAS NOT FOUND FOR', printType(method.returnType));
        desc.nativeBroken = true;
      }
    });
  }

  const bridge = DD({ modifiers }).func(
    method.name,
    method.parameters.map((param) => ({ name: param.name, type: GO.typeName(param.type) })),
    GO.typeName(method.returnType),
    S.block(bridgeBody)
  );
  const nativeModule = DD({ modifiers: [Md.static(), Md.native()] }).func(nmName, nmParams, nmReturnType);
  const allTypesDirect = nmParams
    .map((p) => p.type)
    .concat([nmReturnType])
    .every((t) => t.kind === LWKind.ValueType && lib.wellKnownDirectTypes.has(t.name));
  const directMethod =
    lib.config.generated.useDirect &&
    allTypesDirect &&
    !method.extendedAttributes?.some((x) => x.name === 'ForceContext');
  if (directMethod) {
    nativeModule.annotations.push({
      kind: DecoratorKind.SimpleAnnotation,
      name: DIRECT_ANNOTATION,
    });
  }
  const nativeBridgeFunctions = nativeFunctionsDesc
    .filter((desc) => !desc.nativeBroken)
    .map((desc) => {
      return DD({}).func('impl' + nmName, desc.nativeParams, nativeReturnType, S.block(desc.nativeBody), [
        { kind: DecoratorKind.SimpleAnnotation, name: 'backendTag', value: desc.backendTag },
        ...(directMethod
          ? [
              {
                kind: DecoratorKind.SimpleAnnotation,
                name: DIRECT_ANNOTATION,
              } as const,
            ]
          : []),
      ]);
    });

  return {
    managedBridgeFunction: bridge,
    nativeModuleSignature: nativeModule,
    nativeBridgeFunctions,
  };
}

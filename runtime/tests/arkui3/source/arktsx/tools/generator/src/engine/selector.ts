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
 * WITHOUT WARRANTIES OR CONDITIONS OF ForceAny KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import {
  IDLType,
  IDLReferenceType,
  isReferenceType,
  IDLEntry,
  DebugUtils,
  IDLExtendedAttribute,
  IDLMethod,
} from '@idlizer/core/idl';
import { LWExpression, LWStatement, LWType } from '@idlizer/ost';
import { terminate, ProducerResult } from '@idlizer/kit';
import { GeneratorLibrary } from '../library';
import { generateInteropBridge, InteropBridgeResult } from './interop';

export function selectEQ<T>(x: T): (x: IDLType) => T | undefined {
  return (type) => (type === x ? (type as T) : undefined);
}

export function selectReference(name: string): (x: IDLType) => IDLReferenceType | undefined {
  return (type) => (isReferenceType(type) && type.name === name ? type : undefined);
}

export function selectType<T extends IDLType>(
  pred: (x: IDLType, lib: GeneratorLibrary) => x is T,
  ...conds: ((x: T, lib: GeneratorLibrary) => boolean)[]
): (x: IDLType, lib: GeneratorLibrary) => T | undefined {
  return (type, lib) => (pred(type, lib) && conds.every((c) => c(type, lib)) ? type : undefined);
}

export function selectDeclaration<T extends IDLEntry>(
  pred: (x: IDLEntry) => x is T,
  ...conds: ((x: T) => boolean)[]
): (x: IDLType, lib: GeneratorLibrary) => T | undefined {
  return (type, lib) => {
    if (!isReferenceType(type)) {
      return undefined;
    }
    const decl = lib.toDeclaration(type);
    return pred(decl) && conds.every((c) => c(decl)) ? decl : undefined;
  };
}

///

export type ToNativeReceiver = (params: LWExpression[]) => {
  prepareStatements?: LWStatement[];
  arguments: {
    expression: LWExpression;
    type: LWType;
  }[];
};

export interface ToNativeDescription {
  arguments: {
    expression: LWExpression;
    type: LWType;
    bridgeType?: LWType;
  }[];
  prepareStatements?: LWStatement[];
  receiver?: (tag: string) => ToNativeReceiver | undefined;
}

export type FromNativeProducer = (
  callReturnVal: LWExpression,
  extendedParams: LWExpression[]
) => {
  beforeCall?: LWStatement[];
  afterCall?: LWStatement[];
  outArguments?: LWExpression[];
  returnValue: LWExpression;
};

export interface FromNativeDescription {
  expectedType: LWType;
  returnExpression: LWExpression;
  expectedBridgeType?: LWType;
  beforeNativeStatements?: LWStatement[];
  afterNativeStatements?: LWStatement[];
  extendCallArguments?: {
    name: string;
    expression: LWExpression;
    type: LWType;
  }[];
  producer?: (tag: string) => FromNativeProducer | undefined;
}

///

export function receiveAlways(receiver: ToNativeReceiver): ToNativeDescription['receiver'] {
  return () => receiver;
}

export function produceAlways(producer: FromNativeProducer): FromNativeDescription['producer'] {
  return () => producer;
}

///

export interface SerializerContext {
  attrs: IDLExtendedAttribute[];
  lib: GeneratorLibrary;
  selector: Selector;
}

export interface GeneratorBox<T> {
  select: (type: IDLType, lib: GeneratorLibrary) => T | undefined;
  makeDeclaration: (decl: T, lib: GeneratorLibrary, selector: Selector) => ProducerResult;
  toNative: (decl: T, param: LWExpression, context: SerializerContext) => ToNativeDescription;
  fromNative: (decl: T, returnValue: LWExpression, context: SerializerContext) => FromNativeDescription;
}

/* eslint-disable-next-line @typescript-eslint/no-explicit-any */
type ForceAny = any;

export type CNameSelector = (
  tag: string
) => ((method: IDLMethod, args: [LWExpression, LWType][], retVal: LWType) => LWExpression) | undefined;

interface SelectorBuilderOptions {
  nativeCallGenerator?: CNameSelector | undefined;
}

export class SelectorBuilder {
  private constructor(private boxes: GeneratorBox<ForceAny>[] = []) {}

  static empty(): SelectorBuilder {
    return new SelectorBuilder();
  }

  static single<T>(box: GeneratorBox<T>): SelectorBuilder {
    return new SelectorBuilder().register(box);
  }

  register<T>(box: GeneratorBox<T>): this {
    this.boxes.push(box);
    return this;
  }

  build(options?: SelectorBuilderOptions): Selector {
    return new Selector(this.boxes, options?.nativeCallGenerator);
  }

  add(other: SelectorBuilder): SelectorBuilder {
    return new SelectorBuilder(this.boxes.concat(other.boxes));
  }
}

export class Selector {
  constructor(
    private specs: GeneratorBox<ForceAny>[],
    private selectCName?: CNameSelector
  ) {}

  private findSafe(type: IDLType, library: GeneratorLibrary): [GeneratorBox<ForceAny>, ForceAny] | undefined {
    for (const spec of this.specs) {
      const result = spec.select(type, library);
      if (result) {
        return [spec, result];
      }
    }
    return undefined;
  }

  private find(type: IDLType, library: GeneratorLibrary): [GeneratorBox<ForceAny>, ForceAny] {
    return (
      this.findSafe(type, library) ??
      terminate(`GENERATOR FOR THE TYPE "${DebugUtils.debugPrintType(type)}" is not specified`)
    );
  }

  isRegistered(type: IDLType, library: GeneratorLibrary): boolean {
    return !!this.findSafe(type, library);
  }

  generate(type: IDLType, library: GeneratorLibrary): ProducerResult {
    const [spec, arg] = this.find(type, library);
    return spec.makeDeclaration(arg, library, this);
  }

  interopBridges(method: IDLMethod, library: GeneratorLibrary): InteropBridgeResult {
    return generateInteropBridge(method, library, this);
  }

  toNative(type: IDLType, param: LWExpression, context: Omit<SerializerContext, 'selector'>): ToNativeDescription {
    const [spec, arg] = this.find(type, context.lib);
    return spec.toNative(arg, param, { ...context, selector: this });
  }

  selectNativeName(
    tag: string,
    method: IDLMethod,
    args: [LWExpression, LWType][],
    retType: LWType
  ): LWExpression | undefined {
    return this.selectCName?.(tag)?.(method, args, retType);
  }

  fromNative(
    type: IDLType,
    returnValue: LWExpression,
    context: Omit<SerializerContext, 'selector'>
  ): FromNativeDescription {
    const [spec, arg] = this.find(type, context.lib);
    return spec.fromNative(arg, returnValue, { ...context, selector: this });
  }
}

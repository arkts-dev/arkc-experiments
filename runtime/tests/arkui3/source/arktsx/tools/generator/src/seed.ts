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
  DebugUtils,
  IDLType,
  isContainerType,
  isOptionalType,
  isPrimitiveType,
  isReferenceType,
  printType,
} from '@idlizer/core/idl';
import { Seed, terminate } from '@idlizer/kit';
import { LWType, T } from '@idlizer/ost';

export class GeneratorSeed extends Seed {
  constructor(public typeToGenerate: IDLType) {
    super();
  }

  private hashFromType(type: IDLType): string {
    if (isReferenceType(type)) {
      return 'REF:' + type.name;
    }
    if (isPrimitiveType(type)) {
      return 'PRIMITIVE:' + type.name;
    }
    if (isOptionalType(type)) {
      return 'OPTIONAL:' + this.hashFromType(type.type);
    }
    if (isContainerType(type)) {
      return 'CONTAINER:' + type.elementType.map((e) => this.hashFromType(e)).join(':');
    }
    terminate(`CAN NOT HASH TYPE "${DebugUtils.debugPrintType(type)}"`);
  }

  hash(): string {
    return this.hashFromType(this.typeToGenerate);
  }

  debugMessage(): string {
    return `Generating "${printType(this.typeToGenerate)}"`;
  }
}

export const GO = {
  typeName: (type: IDLType): LWType => T.hole(new GeneratorSeed(type)),
};

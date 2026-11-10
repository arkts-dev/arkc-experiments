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
  createReferenceType,
  forEachChild,
  IDLFile,
  IDLType,
  isEnum,
  isImport,
  isInterface,
  isReferenceType,
  isType,
  linearizeNamespaceMembers,
} from '@idlizer/core/idl';
import { IDLFileLibrary } from '@idlizer/kit';

import { ProjectConfig } from './configuration/schema';
import { Tracker } from './tracker';
import { BASIC_TYPES, INTEROP_TYPES } from './shared';
import { std } from '@idlizer/ost';

export class GeneratorLibrary extends IDLFileLibrary {
  constructor(
    public files: IDLFile[],
    public config: ProjectConfig
  ) {
    super(files);
  }

  public tracker = new Tracker();

  rootDeclarations() {
    return this.files
      .flatMap((file) => linearizeNamespaceMembers(file.entries))
      .filter((decl) => isInterface(decl) || isEnum(decl))
      .map((decl) => createReferenceType(decl));
  }

  ///

  isCustom(type: IDLType): boolean {
    type = this.followTypedefs(type);
    const test = (type: IDLType) => isReferenceType(type) && this.config.declarations.custom.includes(type.name);
    let found = false;
    forEachChild(type, (node) => {
      if (isType(node) && test(node)) {
        found = true;
      }
    });
    return found;
  }

  public wellKnownDirectTypes = new Set([
    ...Object.values(BASIC_TYPES),
    INTEROP_TYPES.pointer,
    std.names.types.u8,
    std.names.types.i8,
    std.names.types.i16,
    std.names.types.u16,
    std.names.types.i32,
    std.names.types.u32,
    std.names.types.i64,
    std.names.types.u64,
    std.names.types.f32,
    std.names.types.f64,
    std.names.types.pointer,
    std.names.types.boolean,
    std.names.types.void,
  ]);

  ///

  prepareReport() {
    return this.tracker.prepareReport(
      'State of ' + this.config.name,
      this.files.flatMap((file) => linearizeNamespaceMembers(file.entries)).filter((entry) => !isImport(entry))
    );
  }
}

export function createLibrary(files: IDLFile[], projectConfig: ProjectConfig): GeneratorLibrary {
  return new GeneratorLibrary(files, projectConfig);
}

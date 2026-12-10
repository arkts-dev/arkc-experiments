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
  E,
  IdentityTransformer,
  LWDeclaration,
  LWExpression,
  LWKind,
  LWType,
  processNPrintArkTS,
  processNPrintCXX,
  std,
  ValueType,
} from '@idlizer/ost';
import { moduleLike, legacy, IdlizerAppInstallFile } from '@idlizer/kit';
import { join } from 'node:path';
import { Language } from '@idlizer/core';
import { DIRECT_ANNOTATION, makeKnownImports, makeKnownReferences } from './shared';
import { force } from './utils';

class MapArkTsTypes extends IdentityTransformer {
  goValueType(type: ValueType): LWType {
    const mapped = super.goValueType(type);
    if (mapped.kind === LWKind.ValueType) {
      // TODO: update to new @idlizer/ost version
      mapped.name = ((): string => {
        switch (mapped.name) {
          case std.names.types.vector:
            return 'ValueArray';
          case std.names.types.i8:
            return 'byte';
          case std.names.types.u8:
            return 'byte';
          case std.names.types.i16:
            return 'short';
          case std.names.types.u16:
            return 'short';
          case std.names.types.i32:
            return 'int';
          case std.names.types.u32:
            return 'int';
          case std.names.types.i64:
            return 'long';
          case std.names.types.u64:
            return 'long';
          case std.names.types.f32:
            return 'float';
          case std.names.types.f64:
            return 'double';
          default:
            return mapped.name;
        }
      })();
    }
    return mapped;
  }
}

const EXT = '.ets';

export function print(outDir: string, declarations: LWDeclaration[], packages: Set<string>): IdlizerAppInstallFile[] {
  const managedDeclarations = moduleLike.postprocess(declarations);
  const managedModules = moduleLike.formFiles(packages, managedDeclarations, {
    knownReference: makeKnownReferences(),
    knownImports: makeKnownImports(),
    onUnknownImport: (name) => {
      // Runtime APIs require explicit imports.
      if (name === 'memory') {
        return { source: 'arkruntime/unsafe', name };
      }
      // handwritten
      for (const pkg of packages) {
        const prefix = pkg + '.';
        if (name.startsWith(prefix)) {
          name = name.substring(prefix.length);
          break;
        }
      }
      return {
        source: '#handwritten',
        name: name,
      };
    },
  });
  const printedFiles: IdlizerAppInstallFile[] = [];
  const indexedFiles: string[] = [];
  managedModules.forEach((module, moduleName) => {
    const ext = EXT;
    const fileName = moduleName + ext;
    const importPrinter = legacy.createLanguageWriter(Language.TS);
    module.moduleLikeImports.print(importPrinter, moduleName);
    let text = '';
    text += importPrinter.getOutput().join('\n');

    // Annotations are not type references and do not participate in moduleLike's import discovery.
    // All generated Direct declarations are native methods of the native module class.
    if (
      module.body.some(
        (declaration) =>
          declaration.kind === LWKind.ClassDeclaration &&
          declaration.methods.some((method) =>
            method.annotations.some((annotation) => annotation.name === DIRECT_ANNOTATION)
          )
      )
    ) {
      text += '\nimport { ani } from "arkruntime";';
    }
    text += '\n\n';
    module.body.forEach((declaration) => {
      declaration = new MapArkTsTypes().goDeclaration(declaration);
      text += processNPrintArkTS(declaration, moduleName, new Set()) + '\n';
    });
    printedFiles.push({
      filePath: join(outDir, fileName),
      content: text,
    });
    indexedFiles.push(moduleName);
  });
  const indexName = 'index' + EXT;
  return printedFiles.concat([
    {
      filePath: join(outDir, indexName),
      content: indexedFiles.map((f) => `export * from './${f}'`).join('\n'),
    },
  ]);
}

class NativeRefSolver extends IdentityTransformer {
  constructor(
    private knownPrefixes: Map<string, string>,
    private includes: Set<string>
  ) {
    super();
  }

  goType(type: LWType): LWType {
    const updated = super.goType(type);
    if (updated.kind !== LWKind.ValueType) {
      return updated;
    }
    // fix in OST
    switch (updated.name) {
      case std.names.types.void: {
        updated.name = 'void';
        return updated;
      }
    }
    const nameChunks = updated.name.split('.');
    const collectedPrefix: string[] = [];
    while (nameChunks.length) {
      const prefix = collectedPrefix.join('.');
      if (this.knownPrefixes.has(prefix)) {
        updated.name = nameChunks.join('::');
        this.includes.add(force(this.knownPrefixes.get(prefix)));
        return updated;
      }
      collectedPrefix.push(force(nameChunks.shift()));
    }
    return updated;
  }
}

export function printNative(
  outDir: string,
  moreIncludes: string[],
  declarations: LWDeclaration[],
  knownTypes: Map<string, string>
): IdlizerAppInstallFile[] {
  const includes = new Set<string>();
  const fqRefFlattener = new NativeRefSolver(knownTypes, includes);

  let text = '';
  declarations.forEach((declaration) => {
    declaration = fqRefFlattener.goDeclaration(declaration);
    text += processNPrintCXX([declaration]);
    // Too bad, too late, fix me
    if (declaration.kind === LWKind.FunctionDeclaration) {
      text += '\n';
      let suffix = '_';
      const args: LWExpression[] = [];
      args.push(E.v(declaration.name.substring('impl_'.length)));
      if (declaration.returnType.kind === LWKind.ValueType && declaration.returnType.name === 'void') {
        suffix = '_V';
      } else {
        args.push(E.type(declaration.returnType));
      }
      suffix += declaration.parameters.length.toFixed(0);
      if (declaration.annotations.some((annotation) => annotation.name === DIRECT_ANNOTATION)) {
        suffix = '_DIRECT' + suffix;
      }
      text += processNPrintCXX([
        {
          kind: LWKind.TopLevelExpression,
          name: `MACRO_KOALA_INTEROP${suffix}`,
          generics: [],
          expression: E.call(
            E.v(`KOALA_INTEROP${suffix}`),
            args.concat(declaration.parameters.map((p) => E.type(p.type)))
          ),
        },
      ]);
      text += '\n\n';
    }
  });
  text += '\n';

  let head = '';
  includes.forEach((inc) => {
    head += `#include <${inc}>\n`;
  });
  head += `#include "common-interop.h"\n`;
  moreIncludes.forEach((inc) => {
    head += `#include "${inc}"\n`;
  });

  let content = '';
  content += head;
  content += '\n';
  content += text;

  return [
    {
      content,
      filePath: join(outDir, 'bridges.cc'),
    },
  ];
}

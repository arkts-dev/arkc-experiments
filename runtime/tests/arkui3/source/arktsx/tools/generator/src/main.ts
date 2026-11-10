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

import { logger, forEachSeed, onlyFor, idlizer, ProducerContext, ProducerResult, terminate } from '@idlizer/kit';
import { GeneratorLibrary } from './library';
import { print, printNative } from './install';
import { CONFIG_SEARCH_PATHS, resolveConfigPaths } from './configuration/resolve';
import { join } from 'node:path';
import { doInputDiagnostics } from './diagnostics';
import { GeneratorSeed } from './seed';
import { D, DecoratorKind, E, LWDeclaration, LWKind, S, std, Ts } from '@idlizer/ost';
import { INTEROP_NAMES, makeKnownIncludes } from './shared';
import { ProjectConfigSchema } from './configuration/schema';
import { Selector } from './engine/selector';
import { selectors } from './flavours/flavours';

export interface RollProps {
  library: GeneratorLibrary;
  selector: Selector;
}

function roll(query: GeneratorSeed, ctx: ProducerContext<RollProps, undefined>): ProducerResult {
  query.typeToGenerate = ctx.library.library.followTypedefs(query.typeToGenerate);
  return ctx.library.selector.generate(query.typeToGenerate, ctx.library.library);
}

function splitDeclarations(declarations: LWDeclaration[]) {
  const managedDeclarations: LWDeclaration[] = [];
  const nativeDeclarations = new Map<string, LWDeclaration[]>();
  declarations.forEach((decl) => {
    if (decl.kind === LWKind.FunctionDeclaration && !!decl.annotations.find((x) => x.name === 'backendTag')) {
      const ann = decl.annotations.find((x) => x.name === 'backendTag');
      if (!ann || ann.kind !== DecoratorKind.SimpleAnnotation) {
        terminate(
          `splitDeclarations(): @backendTag annotation on function "${decl.name}" must be a SimpleAnnotation, but got ${ann ? ann.kind : 'undefined'}. Check the annotation syntax in the OST.`
        );
      }
      const tagValue =
        ann.value ??
        terminate(
          `splitDeclarations(): @backendTag annotation on function "${decl.name}" must have a value (e.g., @backendTag("jni")). The annotation value is missing.`
        );
      if (!nativeDeclarations.has(tagValue)) {
        nativeDeclarations.set(tagValue, []);
      }
      nativeDeclarations.get(tagValue)?.push(decl);
    } else {
      managedDeclarations.push(decl);
    }
  });
  return {
    managedDeclarations,
    nativeDeclarations,
  };
}

idlizer({ name: 'arktsx-gen', version: '0.5.0' }, async ($) => {
  logger.info('Loading');
  const { data: userConfig, path: configPath } = await $.readConfig(
    ProjectConfigSchema,
    CONFIG_SEARCH_PATHS.map((p) => join(process.cwd(), p))
  );
  const config = resolveConfigPaths(userConfig, configPath);
  const files = await $.readFiles(config.declarations.source);
  const library = new GeneratorLibrary(files, config);
  $.diagnostics(() => doInputDiagnostics(library));

  logger.info('Generating');
  const selector = selectors(config.flavour);

  try {
    const generated = forEachSeed(
      {
        context: { library, selector },
        begin: library.rootDeclarations().map((ref) => new GeneratorSeed(ref)),
      },
      onlyFor(GeneratorSeed, roll)
    );

    // attach load native library
    const nativeModuleFound = generated.find((decl) => decl.name === config.nativeModule);
    if (nativeModuleFound && nativeModuleFound.kind === LWKind.ClassDeclaration) {
      const nativeModuleSoName = config.nativeModule.split('.').at(-1) ?? '<error native module>';
      nativeModuleFound.methods.unshift(
        D.func(
          std.names.members.staticCtor,
          [],
          Ts.prim.void,
          S.block([
            S.e(
              E.call(E.v(INTEROP_NAMES.registerNativeModuleLibraryName), [
                E.s('InteropNativeModule'),
                E.s(nativeModuleSoName),
              ])
            ),
            S.e(E.call(E.v(INTEROP_NAMES.loadNativeModuleLibrary), [E.s(nativeModuleSoName)])),
          ])
        )
      );
    }

    const { managedDeclarations, nativeDeclarations } = splitDeclarations(generated);

    logger.info('Installing');
    const packageName = config.nativeModule.split('.').at(0) ?? 'framework';
    await $.install(() => print(config.generated.output, managedDeclarations, library.allPackages([packageName])));
    for (const [tag, decls] of nativeDeclarations) {
      const findConfigDesc =
        config.generated.native.find((x) => x.tag === tag) ??
        terminate(
          `main(): No native configuration found for tag "${tag}". Available tags: [${config.generated.native.map((x) => `"${x.tag}"`).join(', ')}]. Add the missing tag configuration to the "generated.native" array in your project config.`
        );
      await $.install(() => printNative(findConfigDesc.output, findConfigDesc.includes, decls, makeKnownIncludes()));
    }
    if (config.generated.outputReport) {
      const report = library.prepareReport();
      await $.io.mkdir(config.generated.outputReport, { recursive: true });
      await $.io.writeFile(join(config.generated.outputReport, 'GENERATED_STATE.md'), report);
    }

    logger.info('Done');
  } catch (e) {
    console.error('Error during generation:', e);
    throw e;
  }
});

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

import { D as Conf, ConfigTypeInfer } from '@idlizer/core';

export const GeneratedNativeSchema = Conf.object({
  tag: Conf.string(),
  output: Conf.string(),
  skip: Conf.default(Conf.array(Conf.string()), []),
  includes: Conf.default(Conf.array(Conf.string()), []),
});

export const GeneratedSchema = Conf.object({
  output: Conf.string(),
  outputReport: Conf.maybe(Conf.string()),
  useDirect: Conf.default(Conf.boolean(), true),
  inheritedFinalizer: Conf.default(Conf.boolean(), false),
  native: Conf.default(Conf.array(GeneratedNativeSchema), []),
  // Internal switch for DataClass storage backend.
  // fixed-array: legacy FixedArray slot-based implementation (default)
  // native-buffer: pointer + arkruntime/unsafe memory read/write
  dataClassBackend: Conf.default(
    Conf.union(Conf.literal.string('native-buffer'), Conf.literal.string('fixed-array')),
    'fixed-array'
  ),
  // Optional: directory (relative to config file) for generated C++ binding stubs.
  // When set, the native generator emits <Interface>.gen.h/.gen.cc and
  // dataclass-layout.gen.h into this directory.
  nativeOutput: Conf.maybe(Conf.string()),
  // Include path inserted into each generated C++ header, relative to
  // the nativeOutput directory (e.g. "../demo-interop.h").
  nativeInteropHeader: Conf.default(Conf.string(), ''),
  // Native binding generation mode:
  // - user-impl: generated wrappers call user_impl_* hooks (current behavior)
  // - c-api: generated wrappers call existing C symbols directly
  // - direct: generated wrappers call library symbols with no prefix;
  //           equivalent to c-api with nativeCApiPrefix: '' but emits
  //           extern "C" library declarations in headers instead of capi_*.
  nativeBindingMode: Conf.default(
    Conf.union(Conf.literal.string('user-impl'), Conf.literal.string('c-api'), Conf.literal.string('direct')),
    'user-impl'
  ),
  // Prefix for generated C API symbol names in c-api mode.
  // Effective symbol is: <nativeCApiPrefix><MethodSymbol>
  nativeCApiPrefix: Conf.default(Conf.string(), 'capi_'),
  // Per-method escape hatch for c-api mode.
  // Methods listed here continue to use user_impl_* hooks.
  // Names are matched against generated method symbols, for example:
  // "ShowcaseApi_EchoVec2"
  nativeCustomImpl: Conf.default(Conf.array(Conf.string()), []),
});

export const DeclarationsSchema = Conf.object({
  /**
   * a list of idl source directories.
   * EXAMPLE ["./declarations/idl"]
   */
  source: Conf.array(Conf.string()),
  /**
   * a list of interfaces that should be ignored in the generation.
   * EXAMPLE {["Finalizable.Finalizable", "DoNotGenerateMe"]}
   *
   * another option, is specify methods to ignore.
   * EXAMPLE "[{ name: "GenerateExcept", member: ["ThisMethod", "ThisAttribute"] }]"
   *
   * both options can be mixed
   */
  ignore: Conf.default(
    Conf.array(
      Conf.union(
        Conf.string(),
        Conf.object({
          name: Conf.string(),
          members: Conf.array(Conf.string()),
        })
      )
    ),
    []
  ),
  /**
   * interfaces that are ignored in the generation, but imported from handwritten if necessary
   * EXAMPLE ["DoNotGenerate.ButIamUseful"]
   */
  custom: Conf.default(Conf.array(Conf.string()), []),
  /**
   * filters to remove specific methods
   *
   * SYNTAX
   * `$<COMMAND>:arg1:arg2:...:argN `
   *
   * EXAMPLE
   * `$NAME:getFinalizer` -- do not generate members with `getFinalizer` name
   *
   * COMMANDS
   * + $NAME:X -- remove members with name X
   * + $PARAM_IS:reference:X -- remove member if there is an parameter with X type
   * + $RET_TYPE_IS:reference:X -- remove member if it's return type is X
   * There is more: check generator.ts, evalBlacklistMethodFilter
   *
   */
  censor: Conf.default(
    Conf.object({
      methods: Conf.default(Conf.array(Conf.string()), []),
    }),
    {
      methods: [],
    }
  ),
});

export const ProjectConfigSchema = Conf.object({
  name: Conf.string(),
  flavour: Conf.default(Conf.union(Conf.literal.string('omni'), Conf.literal.string('lite')), 'omni'),
  declarations: DeclarationsSchema,
  generated: GeneratedSchema,
  nativeModule: Conf.default(Conf.string(), ''),
});
export type ProjectUserConfig = ConfigTypeInfer<typeof ProjectConfigSchema>;

export interface ProjectEnvConfig {
  rootDirectory: string;
}
export type ProjectConfig = ProjectUserConfig & ProjectEnvConfig;

/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

/**
 * The tool's target-architecture vocabulary (x64|arm64). It matches the
 * `hook/build.yml` arch keys, the Panda host-tools slices
 * (`linux_host_tools` / `linux_arm64_host_tools`) and the
 * `platforms/linux/linux_<arch>.cmake` cross toolchains.
 */

/** Target architectures selectable for the linux platform. */
export const SUPPORTED_TARGET_ARCHES = ["x64", "arm64"];

/** Map a Node `process.arch` value onto the tool's architecture vocabulary. */
export function hostArch(): string {
  return process.arch === "arm64" ? "arm64" : "x64";
}

/** Resolve an optional `--arch` value against the host default. */
export function resolveTargetArch(value?: string): string {
  return value ?? hostArch();
}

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
 * Grasp integration for ArkTS framework
 *
 * This module provides automatic grasp proxy integration for ArkTS applications.
 * When GRASP_PROXY environment variable is set, the framework will automatically:
 * 1. Parse the environment variable (format: deviceId@host:port[?query])
 * 2. Register WebsocketsNativeModule
 * 3. Connect to the grasp proxy (with optional authentication)
 * 4. Register the device for remote control
 *
 * Authentication (optional):
 * - Provide key via query parameter: deviceId@host:port?key=secret
 * - Or set GRASP_AUTH_KEY or AUTH_KEY environment variable
 * - The key is sent as Bearer token in Authorization header
 *
 * Usage:
 *   Simply set the GRASP_PROXY environment variable when running:
 *   GRASP_PROXY=myapp@localhost:3000 npm run run
 *   GRASP_PROXY=myapp@localhost:3000?key=secret npm run run
 *   GRASP_AUTH_KEY=secret npm run run
 *
 * No application code changes required - the framework handles everything.
 */

export { GraspAdaptor } from "./grasp-adaptor"
export { GraspCommandHandler } from "./handler"
export { getGraspProxyEnv, parseGraspProxyString, getGraspAuthKeyEnv, GraspConfig } from "./env"
export { ComponentHierarchyDumper, DUMP_SCHEMA_VERSION } from "./component-hierarchy"

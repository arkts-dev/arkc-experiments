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

import { ComponentNode } from "../components/component"
import { ComputableState } from "arkui.incremental.runtime"
import { ApplicationControl } from "../window/application"
import { Dispatcher } from "arktsx.io"

/**
 * Interface for handling grasp commands that require application-level access.
 * Decouples GraspAdaptor from AppImpl, enabling better testability and flexibility.
 */
export interface GraspCommandHandler {
    /**
     * Get the root component node for screen hierarchy dumping.
     * Used by the get_screen grasp command.
     */
    getRootNode(): ComputableState<ComponentNode> | undefined

    /**
     * Inject a click event at the given coordinates.
     * Used by the click grasp command.
     * Returns true if a component was clicked, false otherwise.
     */
    injectClick(x: int, y: int): boolean

    /**
     * Get the ApplicationControl instance for controlling the application.
     * Used to expose all ApplicationControl operations via grasp commands.
     */
    getApplicationControl(): ApplicationControl

    /**
     * Get the Dispatcher instance for timer scheduling.
     * Used by grasp adaptor for reconnection timers.
     */
    getDispatcher(): Dispatcher

    // Handle arbitrary JSON data sent via the grasp send_json protocol.
    // Return an optional JsonElement to send a response back to the caller.
    onGraspMessage(data: jsonx.JsonElement): jsonx.JsonElement | undefined
}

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

import { memo, memo_skip } from 'arkui.incremental.runtime.annotations'
import { rememberDisposable } from 'arkui.incremental.runtime'
import { ComponentNode } from 'arktsx.ui'
import { GazeController } from './gaze-controller'
import { GazeEvent, WinkGazeEvent, SmileGazeEvent, GazeFrame } from './types'

// Binds the current component node to the controller for the lifetime of the
// enclosing component. This mirrors OnGrasp() in the framework: register against
// contextNode() once via rememberDisposable(), release on dispose. The handler is
// @memo_skip so a fresh arrow function on each recomposition does not re-run the
// registration (which would otherwise re-attach an OnDispose listener every frame).
@memo
export function OnGaze(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    const node = ComponentNode.byContext('OnGaze')
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerGaze(node, handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Fires once per wink (one eye) completed while gazing at the component. The
// event carries which of the user's eyes closed.
@memo
export function OnWink(controller: GazeController, @memo_skip handler: (event: WinkGazeEvent) => void): void {
    const node = ComponentNode.byContext('OnWink')
    rememberDisposable(
        (): (event: WinkGazeEvent) => void => {
            controller.registerWink(node, handler)
            return handler
        },
        (_h: ((event: WinkGazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Fires once per blink (both eyes) completed while gazing at the component.
@memo
export function OnBlink(controller: GazeController, @memo_skip handler: (event: WinkGazeEvent) => void): void {
    const node = ComponentNode.byContext('OnBlink')
    rememberDisposable(
        (): (event: WinkGazeEvent) => void => {
            controller.registerBlink(node, handler)
            return handler
        },
        (_h: ((event: WinkGazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Fires once per nod (head pitch down then back up) while gazing at the component.
@memo
export function OnNod(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    const node = ComponentNode.byContext('OnNod')
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerNod(node, handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Fires once per nod-up (head pitch up then back down) while gazing at the component.
@memo
export function OnNodUp(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    const node = ComponentNode.byContext('OnNodUp')
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerNodUp(node, handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Fires once per shake that starts toward the user's right (then back left) while
// gazing at the component.
@memo
export function OnShakeRight(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    const node = ComponentNode.byContext('OnShakeRight')
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerShakeRight(node, handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Fires once per shake that starts toward the user's left (then back right) while
// gazing at the component.
@memo
export function OnShakeLeft(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    const node = ComponentNode.byContext('OnShakeLeft')
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerShakeLeft(node, handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Global head-gesture handlers — fire on any head gesture regardless of which
// component node is under gaze. Use for navigation gestures (shake-to-switch-tab,
// nod-to-dismiss) that must work even when the current tab's content unmounts on
// switch. If a per-node handler fires, the global handler is skipped for that
// gesture.

@memo
export function OnGlobalNod(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerGlobalNod(handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregisterGlobalNod()
        }
    )
}

@memo
export function OnGlobalNodUp(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerGlobalNodUp(handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregisterGlobalNodUp()
        }
    )
}

@memo
export function OnGlobalShakeRight(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerGlobalShakeRight(handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregisterGlobalShakeRight()
        }
    )
}

@memo
export function OnGlobalShakeLeft(controller: GazeController, @memo_skip handler: (event: GazeEvent) => void): void {
    rememberDisposable(
        (): (event: GazeEvent) => void => {
            controller.registerGlobalShakeLeft(handler)
            return handler
        },
        (_h: ((event: GazeEvent) => void) | undefined): void => {
            controller.unregisterGlobalShakeLeft()
        }
    )
}

// Fires once per completed smile (mouth-corner spread above the user's
// resting baseline for at least SMILE_MIN_MS, then relaxed) while gazing at
// the component. The event carries the episode's peak smile intensity.
@memo
export function OnSmile(controller: GazeController, @memo_skip handler: (event: SmileGazeEvent) => void): void {
    const node = ComponentNode.byContext('OnSmile')
    rememberDisposable(
        (): (event: SmileGazeEvent) => void => {
            controller.registerSmile(node, handler)
            return handler
        },
        (_h: ((event: SmileGazeEvent) => void) | undefined): void => {
            controller.unregister(node)
        }
    )
}

// Global smile handler — fires on any completed smile regardless of which
// component node is under gaze (see OnGlobalNod).
@memo
export function OnGlobalSmile(controller: GazeController, @memo_skip handler: (event: SmileGazeEvent) => void): void {
    rememberDisposable(
        (): (event: SmileGazeEvent) => void => {
            controller.registerGlobalSmile(handler)
            return handler
        },
        (_h: ((event: SmileGazeEvent) => void) | undefined): void => {
            controller.unregisterGlobalSmile()
        }
    )
}

// Per-frame handler: fires on the UI thread after every processed camera
// frame with a snapshot of all continuous tracking signals (head pose, eye
// openness, gaze point, face box). The wiring point for consumers that mirror
// the user continuously — discrete gestures go through OnNod/OnWink/etc.
// instead. Registering imperatively from the dispatch path (rather than
// subscribing to states) is what keeps the per-frame delivery reliable.
@memo
export function OnGazeFrame(controller: GazeController, @memo_skip handler: (frame: GazeFrame) => void): void {
    rememberDisposable(
        (): (frame: GazeFrame) => void => {
            controller.registerFrameHandler(handler)
            return handler
        },
        (_h: ((frame: GazeFrame) => void) | undefined): void => {
            controller.unregisterFrameHandler(handler)
        }
    )
}

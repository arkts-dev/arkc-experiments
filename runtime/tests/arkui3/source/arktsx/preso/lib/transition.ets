/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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
 * Slide transition kinds. The player maps these onto Swipe's transition
 * options (see presoSwipeOptions in player.ets) — Swipe is the animated page
 * host Tabs uses; it owns selection and transition state.
 */
export enum SlideTransitionKind {
    /** Hard cut. */
    None = 0,
    /** Crossfade. */
    Fade = 1,
    /** Horizontal push, direction-aware. */
    Slide = 2,
    /** Vertical push. */
    SlideUp = 3,
    /** Approximated as a crossfade (Swipe has no zoom). */
    Zoom = 4,
}

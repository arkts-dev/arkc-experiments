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

// The content-authoring surface a deck builds slides with, re-exported so a
// presentation imports from `arktsx.preso` alone. Keeping this list curated is
// what freezes the deck-facing ABI while the rest of the framework evolves —
// add a primitive here only when a deck genuinely needs it.

export {
    Alignment,
    AnimatedSVG,
    Color,
    Column,
    Container,
    getGraspProxyEnv,
    getStfProxyEnv,
    HorizontalAlignment,
    IconByPathSVG,
    IconColorLayer,
    Image,
    ImageFit,
    indents,
    Markdown,
    MultiColorIcon,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    SvgIcons,
    Text,
    TextAlignment,
    VerticalAlignment,
    ZStack,
} from "arktsx.ui"

export { FontStyle } from "arktsx.graphics"

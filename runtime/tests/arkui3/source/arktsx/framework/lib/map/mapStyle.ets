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

import { Style } from '../components/style'
import { Color } from '../graphics/color'
import { LatLng } from './mapState'

/** Label position relative to marker */
export enum LabelPosition {
    /** Label above marker */
    Top,
    /** Label below marker */
    Bottom,
    /** Label left of marker */
    Left,
    /** Label right of marker */
    Right
}

/** A point to display on the map (e.g., restaurant, landmark) */
export interface MapPoint {
    /** Latitude coordinate */
    lat: number
    /** Longitude coordinate */
    lng: number
    /** Optional label text */
    label?: string
    /** Marker color (default: red) */
    color?: Color
    /** Marker diameter in pixels (default: 16) */
    size?: number
    /** Label font size in pixels (default: 12) */
    labelFontSize?: number
    /** Label background color (default: black with 70% alpha) */
    labelBackgroundColor?: Color
    /** Label text color (default: white) */
    labelColor?: Color
    /** Label position relative to marker (default: Bottom) */
    labelPosition?: LabelPosition
}

/** A route/polyline to display on the map connecting intermediate points */
export interface MapRoute {
    /** Array of lat/lng points defining the route */
    points: LatLng[]
    /** Line color (default: blue) */
    color?: Color
    /** Line width in pixels (default: 3) */
    width?: number
    /** Line opacity (0.0 to 1.0, default: 1.0) */
    opacity?: number
}

/** Map component configuration options */
export interface MapOptions {
    /** OSM tile server URL template (default: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png') */
    tileServer?: string
    /** Maximum zoom level (default: 19) */
    maxZoom?: number
    /** Minimum zoom level (default: 0) */
    minZoom?: number
    /** Enable/disable panning (default: true) */
    panEnabled?: boolean
    /** Enable/disable zooming (default: true) */
    zoomEnabled?: boolean
    /** Enable/disable rotation (default: false) */
    rotationEnabled?: boolean
    /** Enable/disable keyboard arrow key navigation (default: true) */
    keyboardNavigation?: boolean
    /** Degrees to pan per arrow key press (default: 0.01) */
    keyboardPanStep?: number
    /** Cache size in MB (default: 50) */
    cacheSizeMB?: number
    /** Disk cache size in MB (default: 200, 0 = disabled) */
    diskCacheMB?: number
    /** Optional custom cache directory path */
    diskCacheDir?: string
    /** Show tile boundaries for debugging (default: false) */
    debugTiles?: boolean
    /** Background color when tiles are loading (default: transparent) */
    backgroundColor?: Color
    /** Points to display on the map */
    points?: MapPoint[]
    /** Routes to display on the map */
    routes?: MapRoute[]
    /** Callback when center changes */
    onCenterChanged?: (centerX: number, centerY: number) => void
    /** Callback when zoom changes */
    onZoomChanged?: (zoom: number) => void
    /** Callback when rotation changes */
    onRotationChanged?: (rotation: number) => void
    /** Callback when tile load error occurs */
    onTileError?: (z: number, x: number, y: number, error: string) => void
}

/** Map component style interface combining base Style with MapOptions */
export interface MapStyle extends Style, MapOptions { }

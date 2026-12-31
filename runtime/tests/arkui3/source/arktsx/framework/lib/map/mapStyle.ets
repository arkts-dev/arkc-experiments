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
    // @SuppressWarnings("optional-interface-property")
    label?: string
    /** Marker color (default: red) */
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    /** Marker diameter in pixels (default: 16) */
    // @SuppressWarnings("optional-interface-property")
    size?: number
    /** Label font size in pixels (default: 12) */
    // @SuppressWarnings("optional-interface-property")
    labelFontSize?: number
    /** Label background color (default: black with 70% alpha) */
    // @SuppressWarnings("optional-interface-property")
    labelBackgroundColor?: Color
    /** Label text color (default: white) */
    // @SuppressWarnings("optional-interface-property")
    labelColor?: Color
    /** Label position relative to marker (default: Bottom) */
    // @SuppressWarnings("optional-interface-property")
    labelPosition?: LabelPosition
}

/** A route/polyline to display on the map connecting intermediate points */
export interface MapRoute {
    /** Array of lat/lng points defining the route */
    points: LatLng[]
    /** Line color (default: blue) */
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    /** Line width in pixels (default: 3) */
    // @SuppressWarnings("optional-interface-property")
    width?: number
    /** Line opacity (0.0 to 1.0, default: 1.0) */
    // @SuppressWarnings("optional-interface-property")
    opacity?: number
}

/** Map component configuration options */
export interface MapOptions {
    /** OSM tile server URL template (default: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png') */
    // @SuppressWarnings("optional-interface-property")
    tileServer?: string
    /** Maximum zoom level (default: 19) */
    // @SuppressWarnings("optional-interface-property")
    maxZoom?: number
    /** Minimum zoom level (default: 0) */
    // @SuppressWarnings("optional-interface-property")
    minZoom?: number
    /** Enable/disable panning (default: true) */
    // @SuppressWarnings("optional-interface-property")
    panEnabled?: boolean
    /** Enable/disable zooming (default: true) */
    // @SuppressWarnings("optional-interface-property")
    zoomEnabled?: boolean
    /** Enable/disable rotation (default: false) */
    // @SuppressWarnings("optional-interface-property")
    rotationEnabled?: boolean
    /** Enable/disable keyboard arrow key navigation (default: true) */
    // @SuppressWarnings("optional-interface-property")
    keyboardNavigation?: boolean
    /** Degrees to pan per arrow key press (default: 0.01) */
    // @SuppressWarnings("optional-interface-property")
    keyboardPanStep?: number
    /** Cache size in MB (default: 50) */
    // @SuppressWarnings("optional-interface-property")
    cacheSizeMB?: number
    /** Disk cache size in MB (default: 200, 0 = disabled) */
    // @SuppressWarnings("optional-interface-property")
    diskCacheMB?: number
    /** Optional custom cache directory path */
    // @SuppressWarnings("optional-interface-property")
    diskCacheDir?: string
    /** Show tile boundaries for debugging (default: false) */
    // @SuppressWarnings("optional-interface-property")
    debugTiles?: boolean
    /** Background color when tiles are loading (default: transparent) */
    // @SuppressWarnings("optional-interface-property")
    backgroundColor?: Color
    /** Points to display on the map */
    // @SuppressWarnings("optional-interface-property")
    points?: MapPoint[]
    /** Routes to display on the map */
    // @SuppressWarnings("optional-interface-property")
    routes?: MapRoute[]
    /** Callback when center changes */
    // @SuppressWarnings("optional-interface-property")
    onCenterChanged?: (centerX: number, centerY: number) => void
    /** Callback when zoom changes */
    // @SuppressWarnings("optional-interface-property")
    onZoomChanged?: (zoom: number) => void
    /** Callback when rotation changes */
    // @SuppressWarnings("optional-interface-property")
    onRotationChanged?: (rotation: number) => void
    /** Callback when tile load error occurs */
    // @SuppressWarnings("optional-interface-property")
    onTileError?: (z: number, x: number, y: number, error: string) => void
}

/** Map options and component style. */
export literal class MapStyle extends Style implements MapOptions {
    tileServer?: string
    maxZoom?: number
    minZoom?: number
    panEnabled?: boolean
    zoomEnabled?: boolean
    rotationEnabled?: boolean
    keyboardNavigation?: boolean
    keyboardPanStep?: number
    cacheSizeMB?: number
    diskCacheMB?: number
    diskCacheDir?: string
    debugTiles?: boolean
    points?: MapPoint[]
    routes?: MapRoute[]
    onCenterChanged?: (centerX: number, centerY: number) => void
    onZoomChanged?: (zoom: number) => void
    onRotationChanged?: (rotation: number) => void
    onTileError?: (z: number, x: number, y: number, error: string) => void
}

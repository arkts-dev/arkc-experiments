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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Column, Row, Text, Slider, rememberSliderState, Container, Color, SizePolicy, Spacer, roundedCorners, indents, stroke, Button, OnAppear, ZStack, Alignment, tr } from "arktsx.ui"
import { ArkUI3Map, MapRoute, rememberMapState, MapState, LabelPosition, rememberRouteLoader, buildMapRoutes } from "arktsx.ui"
import { once } from "arkui.incremental.runtime"
import { Title, Title3 } from "../utils/headers"


@memo
function MapControls(mapState: MapState) {
    Container({
        widthSpec: "80%",
        height: 50,
        backgroundColor: Color.Black.withAlpha(200),
        stroke: stroke(1, Color.White),
        corners: roundedCorners(12),
        padding: indents(8)
    }) {
        Column({ widthPolicy: SizePolicy.Stretched, color: Color.Transparent }) {
            Row({ height: 22, widthPolicy: SizePolicy.Stretched, color: Color.Transparent }) {
                Text(tr("zoom-label", [mapState.zoom.toFixed(2)]), { color: Color.White, fontSize: 14 })
                Slider(rememberSliderState(mapState.zoom), {
                    start: 0,
                    end: 18,
                    onValueChanged: (value) => { mapState.zoom = value }
                })
            }
            Row({ height: 18, widthPolicy: SizePolicy.Stretched, color: Color.Transparent }) {
                Text(tr("center-label", [mapState.centerY.toFixed(6), mapState.centerX.toFixed(6)]),
                    { color: Color.White, fontSize: 14 })
            }
        }
    }
}

@memo
export function TabMap(): void {
    const mapState = rememberMapState(/* Shanghai */31.2350, 121.4737, 15)
    const routeLoader = rememberRouteLoader()
    once(() => {
        routeLoader.sendLoadRequest([
            [121.4800, 31.2304], // lng, lat
            [121.4700, 31.2350],
            [121.4800, 31.2250],
            [121.4650, 31.2320],
            [121.4850, 31.2280]
        ])
    })

    const fallbackRoutes: MapRoute[] = [
        {
            points: [
                { lat: 31.2304, lng: 121.4800 },
                { lat: 31.2350, lng: 121.4700 },
                { lat: 31.2250, lng: 121.4800 },
                { lat: 31.2320, lng: 121.4650 },
                { lat: 31.2280, lng: 121.4850 }
            ],
            color: Color.Red,
            width: 3.0,
            opacity: 1.0
        }
    ] as MapRoute[]

    Column({ color: Color.Transparent, sizePolicy: SizePolicy.Stretched }) {
        Column({ color: Color.Transparent, sizePolicy: SizePolicy.Wrapped }) {
            Title("shanghai-landmarks-map", Color.DarkBlue)
            Title3("map-demo-description")
        }
        // The map fills the available space; the controls float over it at the
        // bottom edge instead of stacking below, the standard map UX.
        ZStack({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.CenterBottom,
        }) {
            // back layer: the clipped map surface
            Container({ stroke: stroke(2, Color.Gray), clippable: true }) {
                ArkUI3Map(mapState, {
                    tileServer: "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
                    maxZoom: 18,
                    minZoom: 0,
                    debugTiles: false,
                    backgroundColor: Color.Blue.withAlpha(25),
                    points: [
                        { lat: 31.2304, lng: 121.4800, label: "Shanghai Tower", color: Color.Red, size: 30, labelFontSize: 16 },
                        { lat: 31.2350, lng: 121.4700, label: "The Bund", color: Color.Cyan, size: 30, labelFontSize: 16 },
                        { lat: 31.2250, lng: 121.4800, label: "Yu Garden", color: Color.Lime, size: 30, labelFontSize: 16 },
                        { lat: 31.2320, lng: 121.4650, label: "Nanjing Road", color: Color.Orange, size: 35, labelFontSize: 16 },
                        { lat: 31.2280, lng: 121.4850, label: "People's Square", color: Color.Magenta, size: 30, labelFontSize: 16, labelPosition: LabelPosition.Top }
                    ],
                    routes: routeLoader.routeResult.length === 0
                        ? fallbackRoutes
                        : buildMapRoutes(routeLoader.routeResult),
                    panEnabled: true,
                    zoomEnabled: true,
                    rotationEnabled: true,
                    keyboardNavigation: true,
                    keyboardPanStep: 0.01,
                    cacheSizeMB: 50
                })
            }

            // front layer: floating controls pinned to the bottom of the map
            MapControls(mapState)
        }

    }
}

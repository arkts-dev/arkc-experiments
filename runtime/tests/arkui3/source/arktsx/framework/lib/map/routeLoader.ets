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
import { Color } from "arktsx.ui"
import { HttpBinaryFetcher } from '../utils/loader'
import { OutI32 } from "arktsx.utils"
import {
    MutableState,
    mutableState,
    remember
} from "arkui.incremental.runtime"
import { LatLng } from './mapState'
import { MapRoute } from "./mapStyle"

const ROUTE_COLORS: Color[] = [
    Color.Red,
    Color.Blue,
    Color.Green,
    Color.Orange,
    Color.Magenta,
    Color.Cyan,
    Color.Purple,
    Color.Lime
]

export function buildMapRoutes(routes: LatLng[][], colors?: Color[]): MapRoute[] {
    const palette = colors ?? ROUTE_COLORS
    return routes.map((path: LatLng[], idx: int) => {
        return {
            points: path,
            color: Color.Red, // palette[idx % palette.length],
            width: 3.0,
            opacity: 1.0
        } as MapRoute
    })
}

function buildRouteData(data: string): LatLng[][] {
    let idx1 = 0
    let idx2 = 0
    let coordinates: LatLng[][] = []
    while (true) {
        idx1 = data.indexOf(`"coordinates":[`, idx2)
        if (idx1 < 0) {
            break
        }
        idx2 = data.indexOf(`],"type":`, idx1)
        if (idx2 < 0) {
            break
        }
        let coordsStr: string[] = data
            .slice(idx1, idx2)
            .replaceAll(`"coordinates":[`, ``)
            .replaceAll('[', '')
            .replaceAll(']', '')
            .split(',')
        let coords: number[] = coordsStr.flatMap((it: string) => {
            return Number.parseFloat(it)
        })
        // @SuppressWarnings("unchecked-cast")
        let latLng: LatLng[] = coords.map((value: number, idx: int) => {
            return ((idx % 2) === 0) ? { lng: coords[idx], lat: coords[idx + 1] } as LatLng : undefined
        }).filter((it) => it !== undefined) as LatLng[]
        coordinates.push(latLng)
    }

    //
    let idx3 = data.lastIndexOf(`"duration`)
    let idx4 = idx3 > 0 ? data.indexOf(`"distance`, idx3) : -1
    let idx5 = idx4 > 0 ? data.indexOf(`}`, idx4) : -1
    if (idx5 > 0) {
        console.log(`[buildRouteData]`, data.slice(idx3, idx4))
        console.log(`[buildRouteData]`, data.slice(idx4, idx5))
    }
    //

    return coordinates
}

export class RouteLoader {
    private routeServer: string
    private routeResultCache: MutableState<LatLng[][]>

    constructor(routeServer: string = "http://router.project-osrm.org/route/v1/driving/") {
        this.routeServer = routeServer
        this.routeResultCache = mutableState<LatLng[][]>([])
    }

    get routeResult(): LatLng[][] {
        return this.routeResultCache.value
    }

    sendLoadRequest(coords: [number, number][]): void {
        this.loadRouteAsync(coords)
            .then((value: string | undefined) => {
                console.log(`[RouteLoader] got result`)
                if (value !== undefined) {
                    this.routeResultCache.value = buildRouteData(value)
                }
            })
            .catch(reason => {
                console.log(`[RouteLoader] failed to GET route: ${reason}`)
                this.routeResultCache.value = []
            })
    }

    private async loadRouteAsync(coords: [number, number][]): Promise<string | undefined> {
        for (let coordinates of coords) {
            if (!this.isValidCoordinates(coordinates)) {
                throw new Error(`[RouteLoader] Invalid coordinates: ${coordinates}`)
            }
        }
        const url = this.buildRouteUrl(coords)
        console.log(`[RouteLoader] url: ${url}`)
        try {
            const buffer = await HttpBinaryFetcher.fetchBinary(url, {
                followRedirects: true,
                maxRedirects: 10
            })

            const usedBytes = new OutI32()
            const bufferString: string = buffer.decodeToString(0, buffer.length(), usedBytes)
            return bufferString
        } catch (error) {
            console.log(`[RouteLoader] failed to load route: ${error}`)
            return undefined
        }
    }

    private buildRouteUrl(coordinates: [number, number][]): string {
        const coordsString: string = coordinates.map((it: [number, number]) => {
            return `${it[0]},${it[1]}`
        }).join(';')
        return this.routeServer.concat(coordsString).concat('?overview=full').concat('&steps=true').concat('&geometries=geojson')
    }

    private isValidCoordinates(coordinates: [number, number]): boolean {
        return true
    }
}

@memo
export function rememberRouteLoader(): RouteLoader {
    return remember(() => { return new RouteLoader() })
}
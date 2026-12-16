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
import { clamp } from '../utils'
import {
    NodeAttach,
    RunEffect,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import {
    Key,
    KeyboardEvent,
    KeyboardModifiers,
    MultiPointerEvent,
    PointerEvent,
} from 'arktsx.graphics'
import {
    OnAppear,
    OnBoundsChange,
    OnKeyDown,
    OnMultiPointerDown,
    OnMultiPointerUp,
    OnPinch,
    OnPointerDown,
    OnPointerDrag,
    OnPointerScroll,
    OnPointerUp,
    OnRotate,
    OnSwipe,
    OnTranslate,
    UseComponentInfo,
    UseStyle,
} from '../components/component'
import { ComponentBoundsChangedEvent } from '../components/style'
import { PointerEventWithGesture } from '../gestures/Gestures'
import { PinchGesture } from '../gestures/PinchGesture'
import { RotateGesture } from '../gestures/RotateGesture'
import { SwipeGesture, SwipeDirection, SwipeRecognitionStatus } from '../gestures/SwipeGesture'
import { TranslateGesture } from '../gestures/TranslateGesture'
import { ThemeStyle } from '../theme'
import { rememberFocusState, focusBy } from '../window'
import { MapCoreNode } from './mapNode'
import { MapState } from './mapState'
import { MapStyle } from './mapStyle'
import { rememberTileLoader } from './tileLoader'

/**
 * Interactive map component with OSM tile backend.
 * Supports pan, zoom, rotation, and tile caching.
 *
 * @param state Map state containing center, zoom, rotation
 * @param style Map styling and configuration options
 * @param content Optional child components (markers, overlays)
 */
@memo
export function ArkUI3Map(
    state: MapState,
    style?: MapStyle,
    @memo
    content?: () => void
): void {
    if (style?.debugTiles === true) console.log(`[MapComponent] called, zoom=${state.zoom}, center=(${state.centerX},${state.centerY})`)
    NodeAttach<MapCoreNode>(() => new MapCoreNode(), (node: MapCoreNode) => {
        // Create tile loader with disk cache support
        const tileLoader = rememberTileLoader(style?.tileServer, style?.cacheSizeMB, style?.diskCacheMB, style?.diskCacheDir)

        if (style?.debugTiles === true) console.log(`[MapComponent] disk cache ${tileLoader.diskCacheEnabled ? 'enabled' : 'disabled'}`)

        // Apply state and options to node
        node.apply(state, style, tileLoader)

        // Trigger re-render when tiles finish loading
        RunEffect(tileLoader.dirtySignal.value + state.changeSignal.value, (signalValue: int) => {
            // Mark node as dirty to trigger redraw
            node.refresh()
        })

        // Track interaction state
        const isDragging = rememberMutableState(false)
        const lastDragX = rememberMutableState(0.0)
        const lastDragY = rememberMutableState(0.0)
        const pinchStartDistance = rememberMutableState(0.0)
        const pinchStartZoom = rememberMutableState(0.0)

        // Get viewport dimensions for coordinate conversion
        const viewportWidth = rememberMutableState(0.0)
        const viewportHeight = rememberMutableState(0.0)
        const viewportChangeSignal = rememberMutableState(0)

        OnBoundsChange((e: ComponentBoundsChangedEvent) => {
            if (style?.debugTiles === true) console.log(`[MapComponent] OnBoundsChange: width=${e.width}, height=${e.height}`)
            viewportWidth.value = e.width
            viewportHeight.value = e.height
            viewportChangeSignal.value++
            node.refresh()
        })

        // Pan interaction
        if (style?.panEnabled === true) {
            OnPointerDown((e: PointerEvent) => {
                e.consume()
                isDragging.value = true
                lastDragX.value = e.x
                lastDragY.value = e.y
            })

            OnPointerUp((e: PointerEvent) => {
                e.consume()
                isDragging.value = false
            })

            OnPointerDrag((e: PointerEvent) => {
                e.consume()
                if (!isDragging.value) return

                const dx = e.x - lastDragX.value
                const dy = e.y - lastDragY.value

                // Convert pixel delta to lat/lng delta
                const centerLatLng = state.screenToLatLng(
                    viewportWidth.value / 2,
                    viewportHeight.value / 2,
                    viewportWidth.value,
                    viewportHeight.value
                )
                const draggedLatLng = state.screenToLatLng(
                    viewportWidth.value / 2 - dx,
                    viewportHeight.value / 2 - dy,
                    viewportWidth.value,
                    viewportHeight.value
                )

                // Update center
                state.centerX += draggedLatLng.lng - centerLatLng.lng
                state.centerY += draggedLatLng.lat - centerLatLng.lat

                lastDragX.value = e.x
                lastDragY.value = e.y

                node.refresh()
                style?.onCenterChanged?.(state.centerX, state.centerY)
            })
        }

        // Zoom interaction (mouse wheel)
        if (style?.zoomEnabled === true) {
            const minZoom = style?.minZoom ?? 0
            const maxZoom = style?.maxZoom ?? 19
            OnPointerScroll((e: PointerEvent) => {
                e.consume()
                node.refresh()
                // Zoom step handling: discrete wheel ticks vs smooth scrolling
                const wheelStep = 0.15 // zoom change per wheel tick
                const smoothFactor = 0.0001 // zoom change per pixel for smooth scrolling
                let zoomDelta = 0.0
                if (Math.abs(e.deltaY) > 10) {
                    // Discrete wheel ticks (typical deltaY = 100 per tick)
                    zoomDelta = Math.sign(e.deltaY) * wheelStep
                } else {
                    // Smooth scrolling (trackpad)
                    zoomDelta = e.deltaY * smoothFactor
                }
                const newZoom = clamp(state.zoom + zoomDelta, minZoom, maxZoom)
                if (newZoom !== state.zoom) {
                    // Convert global pointer coords to local (relative to component)
                    const localX = e.x - e.componentGlobalX
                    const localY = e.y - e.componentGlobalY
                    // Zoom toward pointer position: keep the lat/lng under cursor fixed
                    const pointerLatLng = state.screenToLatLng(
                        localX, localY,
                        viewportWidth.value, viewportHeight.value
                    )
                    state.zoom = newZoom
                    const newPointerLatLng = state.screenToLatLng(
                        localX, localY,
                        viewportWidth.value, viewportHeight.value
                    )
                    state.centerX += pointerLatLng.lng - newPointerLatLng.lng
                    state.centerY += pointerLatLng.lat - newPointerLatLng.lat
                    if (style?.debugTiles === true) console.log(`[MapComponent] zoom ${state.zoom}, center adjusted to (${state.centerX}, ${state.centerY})`)
                    style?.onZoomChanged?.(newZoom)
                }
            })
        }

        // Pinch-to-zoom and rotation (multi-touch) gesture handling
        if (style?.zoomEnabled === true || style?.rotationEnabled === true || style?.panEnabled === true) {
            // Track previous gesture values for delta calculation
            const prevPinchZoom = rememberMutableState(1.0)
            const prevRotationAngle = rememberMutableState(0.0)
            const prevTranslateX = rememberMutableState(0.0)
            const prevTranslateY = rememberMutableState(0.0)
            const rotationStart = rememberMutableState(0.0)

            // Multi-pointer down: reset gesture start values
            OnMultiPointerDown((e: MultiPointerEvent) => {
                e.consume()
                // Cancel any ongoing single-finger drag
                isDragging.value = false
                // Reset gesture start values
                pinchStartDistance.value = 0.0
                pinchStartZoom.value = state.zoom
                prevPinchZoom.value = 1.0
                prevRotationAngle.value = 0.0
                rotationStart.value = state.rotation
                prevTranslateX.value = 0.0
                prevTranslateY.value = 0.0
            })

            // Multi-pointer up: cleanup
            OnMultiPointerUp((e: MultiPointerEvent) => {
                e.consume()
                // Optional cleanup
            })

            // Pinch gesture for zooming
            if (style?.zoomEnabled === true) {
                OnPinch({}, (event: PointerEventWithGesture<PinchGesture>) => {
                    if (style?.debugTiles === true) console.log(`[MapComponent] OnPinch gesture zoomValue=${event.gesture.zoomValue}`)
                    event.consume()
                    const gesture = event.gesture
                    const rawFactor = gesture.zoomValue
                    // Dampen pinch zoom: blend toward 1.0 so each update changes less
                    const zoomFactor = 1.0 + (rawFactor - 1.0) * 0.5
                    // Apply zoom based on start zoom
                    const minZoom = style?.minZoom ?? 0
                    const maxZoom = style?.maxZoom ?? 19
                    const newZoom = clamp(pinchStartZoom.value * zoomFactor, minZoom, maxZoom)
                    if (newZoom !== state.zoom) {
                        state.zoom = newZoom
                        node.refresh()
                        style?.onZoomChanged?.(newZoom)
                    }
                })
            }

            // Rotate gesture for map rotation
            if (style?.rotationEnabled === true) {
                OnRotate({}, (event: PointerEventWithGesture<RotateGesture>) => {
                    if (style?.debugTiles === true) console.log(`[MapComponent] OnRotate gesture angle=${event.gesture.angle}`)
                    event.consume()
                    const gesture = event.gesture
                    // gesture.angle is cumulative angle from start in degrees
                    const newRotationDegrees = rotationStart.value + gesture.angle
                    // Wrap to [0, 360)
                    state.rotation = newRotationDegrees % 360
                    node.refresh()
                    style?.onRotationChanged?.(state.rotation)
                })
            }

            // Translate gesture (two-finger pan)
            if (style?.panEnabled === true) {
                OnTranslate({}, (event: PointerEventWithGesture<TranslateGesture>) => {
                    if (style?.debugTiles === true) console.log(`[MapComponent] OnTranslate gesture xShift=${event.gesture.xShift} yShift=${event.gesture.yShift}`)
                    event.consume()
                    const gesture = event.gesture
                    const dx = gesture.xShift - prevTranslateX.value
                    const dy = gesture.yShift - prevTranslateY.value

                    // Convert pixel delta to lat/lng delta (similar to drag but using viewport dimensions)
                    const centerLatLng = state.screenToLatLng(
                        viewportWidth.value / 2,
                        viewportHeight.value / 2,
                        viewportWidth.value,
                        viewportHeight.value
                    )
                    const shiftedLatLng = state.screenToLatLng(
                        viewportWidth.value / 2 - dx,
                        viewportHeight.value / 2 - dy,
                        viewportWidth.value,
                        viewportHeight.value
                    )

                    state.centerX += shiftedLatLng.lng - centerLatLng.lng
                    state.centerY += shiftedLatLng.lat - centerLatLng.lat

                    node.refresh()
                    style?.onCenterChanged?.(state.centerX, state.centerY)

                    prevTranslateX.value = gesture.xShift
                    prevTranslateY.value = gesture.yShift
                })
            }

            // Swipe gesture for quick navigation
            if (style?.panEnabled === true) {
                OnSwipe({}, (event: PointerEventWithGesture<SwipeGesture>) => {
                    event.consume()
                    const gesture = event.gesture
                    if (gesture.swipeStatus !== SwipeRecognitionStatus.Recognized) return

                    const swipeStep = 0.05 // degrees to pan per swipe
                    // @SuppressWarnings("non-exhaustive-switch")
                    switch (gesture.direction) {
                        case SwipeDirection.UP:
                            state.centerY += swipeStep
                            break
                        case SwipeDirection.DOWN:
                            state.centerY -= swipeStep
                            break
                        case SwipeDirection.LEFT:
                            state.centerX -= swipeStep
                            break
                        case SwipeDirection.RIGHT:
                            state.centerX += swipeStep
                            break
                    }
                    node.refresh()
                    style?.onCenterChanged?.(state.centerX, state.centerY)
                })
            }
        }

        // Keyboard navigation - only if panEnabled and keyboardNavigation not disabled
        if (style?.panEnabled !== false && style?.keyboardNavigation !== false) {
            // Make component focusable to receive keyboard events
            UseStyle({ focusable: true })
            const focusable = rememberFocusState()
            focusBy(focusable)
            OnAppear(() => {
                focusable.focus()
            })

            OnKeyDown((event: KeyboardEvent) => {
                const panStep = style?.keyboardPanStep ?? 0.01
                if (style?.debugTiles === true) console.log(`[MapComponent] keyboard arrow key: ${event.key}`)
                const control = event.modifiers.has(KeyboardModifiers.Control)

                // Ctrl+Up/Down for zoom
                if (control && style?.zoomEnabled !== false) {
                    const minZoom = style?.minZoom ?? 0
                    const maxZoom = style?.maxZoom ?? 19

                    if (event.key === Key.Up) {
                        event.consume()
                        // Ctrl+Up: zoom out
                        const newZoom = clamp(state.zoom - 1, minZoom, maxZoom)
                        if (newZoom !== state.zoom) {
                            state.zoom = newZoom
                            node.refresh()
                            style?.onZoomChanged?.(newZoom)
                        }
                        return
                    } else if (event.key === Key.Down) {
                        event.consume()
                        // Ctrl+Down: zoom in
                        const newZoom = clamp(state.zoom + 1, minZoom, maxZoom)
                        if (newZoom !== state.zoom) {
                            state.zoom = newZoom
                            node.refresh()
                            style?.onZoomChanged?.(newZoom)
                        }
                        return
                    }
                }

                // Arrow keys for panning (if Ctrl not pressed)
                if (!control) {
                    // @SuppressWarnings("non-exhaustive-switch")
                    switch (event.key) {
                        case Key.Up:
                            event.consume()
                            node.refresh()
                            state.centerY += panStep  // North: increase latitude
                            style?.onCenterChanged?.(state.centerX, state.centerY)
                            break
                        case Key.Down:
                            event.consume()
                            node.refresh()
                            state.centerY -= panStep  // South: decrease latitude
                            style?.onCenterChanged?.(state.centerX, state.centerY)
                            break
                        case Key.Left:
                            event.consume()
                            node.refresh()
                            state.centerX -= panStep  // West: decrease longitude
                            style?.onCenterChanged?.(state.centerX, state.centerY)
                            break
                        case Key.Right:
                            event.consume()
                            node.refresh()
                            state.centerX += panStep  // East: increase longitude
                            style?.onCenterChanged?.(state.centerX, state.centerY)
                            break
                    }
                }
            })
        }

        // Apply base component styling and layout
        UseStyle({ clippable: true })
        UseStyle(ThemeStyle('Container'))
        UseStyle(style) // Apply any additional styling
        UseComponentInfo({ name: 'Map' })

        // Render child content (markers, overlays)
        content?.()
    })
}

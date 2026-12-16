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
import {
    RepeatByArray,
    OnChange,
    memoBind,
    memoBind2,
    remember,
    rememberMutableState,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import { Component, UseComponentInfo } from '../component'
import {
    copyTransformRotateOptions,
    copyTransformScaleOptions,
    copyTransformTranslateOptions,
} from '../../graphics'
import { UseBoxLayout } from '../../layout'
import { ProgressListener, joinListeners } from './progress'
import { AnimatedOptions, AnimatedStyle, AnimatedVisibility } from './visibility'

/**
 * Produces new memo function if the given key is changed.
 * Otherwise, existing content will be updated incrementally.
 *
 * @param key - a value controlling whether a new memo function should be produced
 * @param content - a memo function to produce a content according to the given key
 * @return new memo function if the given key is changed
 */
@memo
export function ContentProducer<Key>(
    key: Key,
    @memo @memo_skip content: (key: Key) => void
): @memo()() => void {
    return memoBind(content, key)
}

/**
 * Produces new memo function if the given key is changed.
 * Otherwise, existing content will be updated incrementally.
 *
 * @param key1 - a first value controlling whether a new memo function should be produced
 * @param key2 - a second value controlling whether a new memo function should be produced
 * @param content - a memo function to produce a content according to the given keys
 * @return new memo function if the given keys are changed
 */
@memo
export function ContentProducer2<Key1, Key2>(
    key1: Key1,
    key2: Key2,
    @memo @memo_skip content: (key1: Key1, key2: Key2) => void
): @memo()() => void {
    return memoBind2(content, key1, key2)
}

/**
 * @param style - style for the content wrapper and options for the transition animation
 * @param contentWithBugInPlugin - custom content, which visibility is processed
 */
@memo
export function AnimatedContent(
    style: AnimatedStyle,
    @memo contentWithBugInPlugin?: () => void
): void {
    const pages = rememberMutableState<Array<Page>>(() => {
        const array = new Array<Page>
        if (contentWithBugInPlugin) {
            if (style.visibleOnAppear === false) {
                array.push({ id: 0 })
                array.push({ id: 1, content: contentWithBugInPlugin })
            } else {
                array.push({ id: 0, content: contentWithBugInPlugin })
            }
        }
        return array
    })
    const visiblePage = rememberMutableState<Page>(pages.value[0])
    const visiblePageShown = rememberMutableState(true)
    OnChange(contentWithBugInPlugin, (content?: @memo()() => void) => {
        const array = pages.value
        let last = array[array.length - 1]
        if (last == visiblePage.value) {
            last = { id: last.id + 1, content: content }
            pages.value = [...array, last]
        } else {
            last.content = content
            pages.value = [...array]
        }
    })
    Component(style) {
        UseBoxLayout()
        UseComponentInfo({ name: 'AnimatedContent' })
        RepeatByArray(pages.value, (page: Page) => page.id, (page: Page) => {
            if (visiblePageShown.value && page.id > visiblePage.value.id && page.content !== visiblePage.value.content) {
                scheduleCallback(() => {
                    visiblePage.value = page // select the last page if the current one is fully shown
                    visiblePageShown.value = page.content === undefined // undefined content is not animated
                })
            }
            if (page.content) {
                const onProgress = remember<ProgressListener>(() => (progress: number) => {
                    if (progress == 1 && page == visiblePage.value) {
                        visiblePageShown.value = true // the current page is fully shown
                    } else if (progress == 0 && page.id < visiblePage.value.id) {
                        pages.value = pages.value.filter((it) => it !== page) // remove a page when it is completely hidden
                    }
                })
                const visible = visiblePage.value === page
                AnimatedVisibility(visible, visible
                    ? remember(() => copyAnimatedStyle(style, page.id == 0, onProgress))
                    : remember(() => copyAnimatedStyle(style, page.id == 0, onProgress)), page.content!)
            }
        })
    }
}

/**
 * @param options - a set of options to copy
 * @returns another instance with all copied properties
 */
function copyAnimatedOptions(options?: AnimatedOptions): AnimatedOptions | undefined {
    if (options === undefined) { return undefined }
    return {
        duration: options.duration,
        delay: options.delay,
        easing: options.easing,
        fadeTo: options.fadeTo,
        slide: options.slide,
        translate: copyTransformTranslateOptions(options.translate),
        rotate: copyTransformRotateOptions(options.rotate),
        scale: copyTransformScaleOptions(options.scale),
        onProgress: options.onProgress,
    }
}

/**
 * @param style - a style to copy
 * @param visibleOnAppear - overrides the corresponding value
 * @param onProgress - appends an additional callback
 * @returns another instance with copied fields
 */
function copyAnimatedStyle(style: AnimatedStyle, visibleOnAppear: boolean, onProgress: ProgressListener): AnimatedStyle {
    return {
        duration: style.duration,
        delay: style.delay,
        easing: style.easing,
        fadeTo: style.fadeTo,
        slide: style.slide,
        translate: copyTransformTranslateOptions(style.translate),
        rotate: copyTransformRotateOptions(style.rotate),
        scale: copyTransformScaleOptions(style.scale),
        onProgress: joinListeners(style.onProgress, onProgress),
        onShow: copyAnimatedOptions(style.onShow),
        onHide: copyAnimatedOptions(style.onHide),
        animateWidth: style.animateWidth,
        animateHeight: style.animateHeight,
        visibleOnAppear: visibleOnAppear,
    }
}

interface Page {
    readonly id: int
    @memo
    // @SuppressWarnings("optional-interface-property")
    content?: () => void
}

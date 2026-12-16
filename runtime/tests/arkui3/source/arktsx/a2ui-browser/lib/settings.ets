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
 * Aesthetics judge settings: the vision model (dropdown over the arktsx.llm
 * registry, plus free-text for ids the registry does not know), its API key,
 * an optional endpoint override, the cultural profile the judge scores
 * against, and the skip-deleteSurface replay toggle.
 *
 * Without a key the cascade still runs L0/L1 and reports why L3 was skipped;
 * with one, the pane gains the LLM rubric verdict. Values persist across runs
 * through the framework's ambient PersistentStorage and fall back to the
 * environment (AESTHETICS_VISION_*) when unset — so an exported key keeps
 * working for anyone who never opens this page.
 */

import { memo } from "arkui.incremental.runtime.annotations"
import { MutableState, RepeatByArray, rememberMutableState, toCallsiteID } from "arkui.incremental.runtime"
import { Process } from "arktsx.io"
import { FontStyle, PointerEvent } from "arktsx.graphics"
import {
    Alignment,
    AnimatedVisibility,
    CheckBox,
    Color,
    Column,
    OnDispose,
    Orientation,
    PersistentStorage,
    Row,
    Scrollable,
    ScrollAdapter,
    ScrollBar,
    ScrollBarDisplayMode,
    Settings,
    SizePolicy,
    Text,
    TextField,
    TextFieldState,
    TextStyle,
    indents,
    rememberTextFieldState,
    roundedCorners,
    stroke,
} from "arktsx.ui"
import { getAvailableVisionModels, getDefaultVisionModel, getModelLabel } from "arktsx.llm"
import {
    AestheticProfileId,
    aestheticProfileToString,
    getAestheticProfile,
    parseAestheticProfile,
} from "arktsx.aesthetics"

const KEY_MODEL = "aestheticsVisionModel"
const KEY_API_KEY = "aestheticsVisionApiKey"
const KEY_ENDPOINT = "aestheticsVisionEndpoint"
const KEY_PROFILE = "aestheticsProfile"
const KEY_SKIP_DELETE = "aestheticsSkipDeleteSurface"

// The browser app's storage name — shared with the standalone ui-judge CLI so
// its persisted-settings fallback reads the same file the GUI writes. Keep in
// sync with BrowserApp's appTitle.
const BROWSER_STORAGE_NAME = "A2UI Browser"

/** The browser's persisted settings store, for callers outside the app context. */
export function browserSettingsStorage(): PersistentStorage {
    return new PersistentStorage(BROWSER_STORAGE_NAME)
}

const COLOR_SETTINGS_BG: Color = Color.create(0xF4F6F7)
const COLOR_SETTINGS_TEXT: Color = Color.create(0x2C3E50)
const COLOR_SETTINGS_HINT: Color = Color.create(0x7F8C8D)
const COLOR_SETTINGS_SUB: Color = Color.create(0xBDC3C7)
const COLOR_OPTION_ON: Color = Color.create(0x27AE60)
const COLOR_OPTION_OFF: Color = Color.create(0xE5E8E8)

const PROFILE_IDS: AestheticProfileId[] = [
    AestheticProfileId.US, AestheticProfileId.EU, AestheticProfileId.CN, AestheticProfileId.JP
]

/** Persisted settings as reactive states (auto-saved by PersistentStorage). */
export function settingsModelState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>(KEY_MODEL, getDefaultVisionModel())
}

export function settingsApiKeyState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>(KEY_API_KEY, "")
}

export function settingsEndpointState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>(KEY_ENDPOINT, "")
}

export function settingsProfileState(storage: PersistentStorage): MutableState<string> {
    return storage.getState<string>(KEY_PROFILE, defaultProfileKey())
}

export function settingsSkipDeleteSurfaceState(storage: PersistentStorage): MutableState<boolean> {
    return storage.getState<boolean>(KEY_SKIP_DELETE, true)
}

/** AESTHETICS_PROFILE seeds the default, so an env-configured run needs no page visit. */
function defaultProfileKey(): string {
    const value = Process.current().getEnv("AESTHETICS_PROFILE")
    if (value.length === 0) return aestheticProfileToString(AestheticProfileId.US)
    try {
        return aestheticProfileToString(parseAestheticProfile(value))
    } catch (unknownProfile) {
        // An unparseable AESTHETICS_PROFILE is ignored rather than fatal — the
        // page still shows a valid selection.
        return aestheticProfileToString(AestheticProfileId.US)
    }
}

/** The persisted profile as an enum, defaulting to US on an unknown value. */
export function settingsProfile(storage: PersistentStorage): AestheticProfileId {
    return settingsProfileFromKey(settingsProfileState(storage).value)
}

function settingsProfileFromKey(value: string): AestheticProfileId {
    for (let i = 0; i < PROFILE_IDS.length; i++) {
        if (aestheticProfileToString(PROFILE_IDS[i]) === value) return PROFILE_IDS[i]
    }
    return AestheticProfileId.US
}

/** Chip label: the two-letter code ("US"), not the long persona label. */
function profileCode(id: AestheticProfileId): string {
    return aestheticProfileToString(id).toUpperCase()
}

/** A selectable chip — the app's segmented-selector idiom. */
@memo
function OptionChip(label: string, selected: boolean, onClick: (event: PointerEvent) => void): void {
    Row({
        heightPolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.Center,
        backgroundColor: selected ? COLOR_OPTION_ON : COLOR_OPTION_OFF,
        corners: roundedCorners(6),
        padding: indents(10, 5),
        onClick: onClick,
    }) {
        Text(label, {
            fontSize: 11,
            fontStyle: selected ? FontStyle.BOLD : FontStyle.NORMAL,
            color: selected ? Color.White : COLOR_SETTINGS_TEXT,
        })
    }
}

/** A labelled text input; an empty label/hint renders the field alone. */
@memo
function SettingsField(label: string, hint: string, field: TextFieldState): void {
    Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 4, widthPolicy: SizePolicy.Stretched }) {
        if (label.length > 0) {
            Text(label, { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_SETTINGS_TEXT })
        }
        if (hint.length > 0) {
            Text(hint, { fontSize: 10, color: COLOR_SETTINGS_HINT })
        }
        TextField(field, {
            placeholderTextStyle: { foreground: COLOR_SETTINGS_HINT } as TextStyle,
            corners: roundedCorners(8),
            height: 36,
            color: Color.White,
            stroke: stroke(1, COLOR_OPTION_OFF),
        })
    }
}

/**
 * Model dropdown — the chat app's ModelPopdown pattern: a closed row that
 * expands a check list. The options enumerate the arktsx.llm vision registry
 * (getAvailableVisionModels), never a list hardcoded here; a model typed into
 * the free-text field is kept as-is.
 */
@memo
function ModelDropdown(selected: MutableState<string>): void {
    const expanded = rememberMutableState(false)
    Column({
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        color: Color.White,
        corners: roundedCorners(8),
        padding: indents(12, 8),
    }) {
        Row({
            contentGap: 8,
            heightPolicy: SizePolicy.Wrapped,
            color: Color.Transparent,
            onClick: () => { expanded.value = !expanded.value },
        }) {
            Text(modelLabel(selected.value) + " ▼", { fontSize: 11, color: COLOR_SETTINGS_TEXT })
        }
        AnimatedVisibility(expanded.value, {
            clippable: true,
            animateHeight: true,
            disposeOnHide: true,
        }) {
            Column({
                contentGap: 0,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
            }) {
                RepeatByArray<string>(
                    getAvailableVisionModels(),
                    (model: string, index: int): int => index,
                    (model: string) => {
                        Row({
                            contentGap: 12,
                            heightPolicy: SizePolicy.Wrapped,
                            color: Color.Transparent,
                            padding: indents(4, 8),
                            onClick: () => {
                                selected.value = model
                                expanded.value = false
                            },
                        }) {
                            CheckBox(selected.value === model)
                            Text(getModelLabel(model), { fontSize: 11, color: COLOR_SETTINGS_TEXT })
                        }
                    }
                )
            }
        }
    }
}

function modelLabel(model: string): string {
    if (model.length === 0) return getModelLabel(getDefaultVisionModel())
    const label = getModelLabel(model)
    return label.length > 0 ? label : model
}

/**
 * The settings page. Text edits are written to the persisted states when the
 * page closes (OnDispose), matching the chat app's settings precedent; the
 * toggles (dropdown, profile, skip-deleteSurface) persist on click.
 */
@memo
export function AestheticsSettingsPage(scrollAdapter: ScrollAdapter, onClose: () => void): void {
    const storage = Settings()
    const modelRef = settingsModelState(storage)
    const apiKeyRef = settingsApiKeyState(storage)
    const endpointRef = settingsEndpointState(storage)
    const profileRef = settingsProfileState(storage)
    const skipDeleteRef = settingsSkipDeleteSurfaceState(storage)
    const model = rememberTextFieldState(modelRef.value)
    const apiKey = rememberTextFieldState(apiKeyRef.value)
    const endpoint = rememberTextFieldState(endpointRef.value)

    Column({
        heightPolicy: SizePolicy.Stretched,
        widthPolicy: SizePolicy.Stretched,
        backgroundColor: COLOR_SETTINGS_BG,
    }) {
        Row({
            contentAlignment: Alignment.StartCenter,
            contentGap: 12,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(12, 8),
            backgroundColor: COLOR_SETTINGS_TEXT,
        }) {
            Text("Settings", { fontSize: 14, fontStyle: FontStyle.BOLD, color: Color.White })
            Text("aesthetics judge", { fontSize: 11, color: COLOR_SETTINGS_SUB })
            Row({
                heightPolicy: SizePolicy.Wrapped,
                contentAlignment: Alignment.Center,
                backgroundColor: COLOR_OPTION_ON,
                corners: roundedCorners(6),
                padding: indents(12, 5),
                onClick: () => { onClose() },
            }) {
                Text("Done", { fontSize: 11, fontStyle: FontStyle.BOLD, color: Color.White })
            }
        }
        Scrollable(scrollAdapter, { orientation: Orientation.Vertical, sizePolicy: SizePolicy.Stretched, contentAlignment: Alignment.StartTop }) {
            Column({
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.StartTop,
                padding: indents(16, 12),
                contentGap: 16,
            }) {
                SettingsField("API key",
                    "Vision-model key for the L3 judge. Empty falls back to the environment (AESTHETICS_VISION_API_KEY, LITELLM_API_KEY, GLM_API_KEY, OPENROUTER_API_KEY, API_KEY).",
                    apiKey)
                Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 4, widthPolicy: SizePolicy.Stretched }) {
                    Text("Vision model", { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_SETTINGS_TEXT })
                    Text("Vision registry of arktsx.llm; type below for any id the endpoint serves.",
                        { fontSize: 10, color: COLOR_SETTINGS_HINT })
                    ModelDropdown(modelRef)
                    SettingsField("", "", model)
                }
                SettingsField("Endpoint override",
                    "Optional. Empty derives it from the model's provider; a bare proxy base URL is completed automatically.",
                    endpoint)
                Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 4, widthPolicy: SizePolicy.Stretched }) {
                    Text("Aesthetic profile", { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_SETTINGS_TEXT })
                    Text("The design language the judge's rubric and thresholds are anchored to.",
                        { fontSize: 10, color: COLOR_SETTINGS_HINT })
                    Row({ contentGap: 6, heightPolicy: SizePolicy.Wrapped }) {
                        RepeatByArray(PROFILE_IDS,
                            (id: AestheticProfileId, _i: int) => toCallsiteID("profile:" + id.toString()),
                            (id: AestheticProfileId, _i: int) => {
                                OptionChip(profileCode(id), profileRef.value === aestheticProfileToString(id), () => {
                                    profileRef.value = aestheticProfileToString(id)
                                })
                            })
                    }
                    Text(getAestheticProfile(settingsProfileFromKey(profileRef.value)).label,
                        { fontSize: 10, color: COLOR_SETTINGS_HINT })
                }
                Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 4, widthPolicy: SizePolicy.Stretched }) {
                    Text("Replay", { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_SETTINGS_TEXT })
                    Row({
                        contentGap: 10,
                        heightPolicy: SizePolicy.Wrapped,
                        color: Color.Transparent,
                        onClick: () => { skipDeleteRef.value = !skipDeleteRef.value },
                    }) {
                        CheckBox(skipDeleteRef.value)
                        Text("Skip trailing deleteSurface (keep the case's surface mounted)", {
                            fontSize: 11,
                            color: COLOR_SETTINGS_TEXT,
                        })
                    }
                }
            }
        }
        ScrollBar(scrollAdapter, Orientation.Vertical, { displayMode: ScrollBarDisplayMode.On })
        OnDispose(() => {
            const committedModel = model.text.trim()
            if (committedModel.length > 0) modelRef.value = committedModel
            apiKeyRef.value = apiKey.text.trim()
            endpointRef.value = endpoint.text.trim()
        })
    }
}

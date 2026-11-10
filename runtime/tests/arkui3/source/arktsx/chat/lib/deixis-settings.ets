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
import { rememberMutableState } from 'arkui.incremental.runtime'
import { FontStyle } from "arktsx.graphics"
import {
    Alignment,
    AmbientTheme,
    CheckBox,
    Color,
    Column,
    OnDispose,
    PersistentStorage,
    Row,
    ScrollableColumn,
    Settings,
    SizePolicy,
    Slider,
    SliderState,
    Text,
    TextField,
    TextStyle,
    VerticalSpace,
    indents,
    rememberSliderState,
    rememberTextFieldState,
    roundedCorners,
    stroke,
} from 'arktsx.ui'
import {
    deixisNameState,
    deixisLocationState,
    deixisCountryState,
    deixisGenderState,
    deixisAgeRangeState,
    deixisOccupationState,
    deixisLanguageState,
    deixisInterestsState,
    deixisEmailState,
    deixisWechatState,
    deixisPhoneState,
    deixisVisionState,
} from './config'

// Human-readable label for a vision quality value (1..10; 10 = normal).
function visionDescriptor(value: number): string {
    if (value >= 10) return 'Normal vision'
    if (value >= 7) return 'Slightly impaired'
    if (value >= 4) return 'Moderately impaired'
    return 'Severely impaired / near-blind'
}

@memo
export function DeixisSettingsView(storage: PersistentStorage): void {
    const s = Settings()
    const nameRef = deixisNameState(s)
    const locationRef = deixisLocationState(s)
    const countryRef = deixisCountryState(s)
    const genderRef = deixisGenderState(s)
    const ageRangeRef = deixisAgeRangeState(s)
    const occupationRef = deixisOccupationState(s)
    const languageRef = deixisLanguageState(s)
    const interestsRef = deixisInterestsState(s)
    const emailRef = deixisEmailState(s)
    const wechatRef = deixisWechatState(s)
    const phoneRef = deixisPhoneState(s)
    const visionRef = deixisVisionState(s)

    const name = rememberTextFieldState(nameRef.value)
    const location = rememberTextFieldState(locationRef.value)
    const country = rememberMutableState(countryRef.value)
    const gender = rememberMutableState(genderRef.value)
    const ageRange = rememberMutableState(ageRangeRef.value)
    const occupation = rememberTextFieldState(occupationRef.value)
    const language = rememberTextFieldState(languageRef.value)
    const interests = rememberTextFieldState(interestsRef.value)
    const email = rememberTextFieldState(emailRef.value)
    const wechat = rememberTextFieldState(wechatRef.value)
    const phone = rememberTextFieldState(phoneRef.value)
    const vision = rememberSliderState(parseInt(visionRef.value))

    ScrollableColumn({
        contentGap: 8,
        padding: indents(22, 14, 22, 14),
        color: AmbientTheme().colors.background.primary,
    }) {
        Text('Personalization', {
            alignment: Alignment.StartCenter,
            fontSize: 16,
            fontStyle: FontStyle.BOLD,
            padding: indents(4, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        Text('Tell the AI about yourself for a personalized experience.', {
            alignment: Alignment.StartCenter,
            fontSize: 11,
            padding: indents(2, 0, 8, 0),
            color: AmbientTheme().colors.foreground.level2
        })

        // --- Name ---
        Text('Name', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(name, {
            placeholderText: 'Your name or nickname',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })
        VerticalSpace(12)

        // --- Location ---
        Text('Location', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(location, {
            placeholderText: 'City name or lat,lon (e.g. Moscow or 55.75,37.62)',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })
        VerticalSpace(12)

        // --- Country ---
        Text('Country', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        Column({
            contentGap: 12,
            heightPolicy: SizePolicy.Wrapped,
            color: AmbientTheme().colors.background.surface,
            corners: roundedCorners(18),
            padding: indents(12, 14),
        }) {
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { country.value = 'Russia' },
            }) {
                CheckBox(country.value === 'Russia')
                Text('Russia', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
            Row({
                height: 1,
                color: AmbientTheme().colors.base.disable,
            }) {}
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { country.value = 'China' },
            }) {
                CheckBox(country.value === 'China')
                Text('China', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
            Row({
                height: 1,
                color: AmbientTheme().colors.base.disable,
            }) {}
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { country.value = 'USA' },
            }) {
                CheckBox(country.value === 'USA')
                Text('USA', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
        }
        VerticalSpace(12)

        // --- Gender ---
        Text('Gender', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        Column({
            contentGap: 12,
            heightPolicy: SizePolicy.Wrapped,
            color: AmbientTheme().colors.background.surface,
            corners: roundedCorners(18),
            padding: indents(12, 14),
        }) {
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { gender.value = 'male' },
            }) {
                CheckBox(gender.value === 'male')
                Text('Male', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
            Row({
                height: 1,
                color: AmbientTheme().colors.base.disable,
            }) {}
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { gender.value = 'female' },
            }) {
                CheckBox(gender.value === 'female')
                Text('Female', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
            Row({
                height: 1,
                color: AmbientTheme().colors.base.disable,
            }) {}
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { gender.value = 'other' },
            }) {
                CheckBox(gender.value === 'other')
                Text('Other', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
        }
        VerticalSpace(12)

        // --- Age Range ---
        Text('Age Range', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        Column({
            contentGap: 12,
            heightPolicy: SizePolicy.Wrapped,
            color: AmbientTheme().colors.background.surface,
            corners: roundedCorners(18),
            padding: indents(12, 14),
        }) {
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { ageRange.value = '18-25' },
            }) {
                CheckBox(ageRange.value === '18-25')
                Text('18–25', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
            Row({
                height: 1,
                color: AmbientTheme().colors.base.disable,
            }) {}
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { ageRange.value = '25-35' },
            }) {
                CheckBox(ageRange.value === '25-35')
                Text('25–35', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
            Row({
                height: 1,
                color: AmbientTheme().colors.base.disable,
            }) {}
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { ageRange.value = '35-50' },
            }) {
                CheckBox(ageRange.value === '35-50')
                Text('35–50', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
            Row({
                height: 1,
                color: AmbientTheme().colors.base.disable,
            }) {}
            Row({
                contentGap: 20,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => { ageRange.value = '50+' },
            }) {
                CheckBox(ageRange.value === '50+')
                Text('50+', {
                    color: AmbientTheme().colors.foreground.level1
                })
            }
        }
        VerticalSpace(12)

        // --- Vision quality ---
        Text('Vision quality', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        Column({
            contentGap: 10,
            heightPolicy: SizePolicy.Wrapped,
            color: AmbientTheme().colors.background.surface,
            corners: roundedCorners(18),
            padding: indents(14, 14),
        }) {
            Text(`${vision.value.toString()}/10 — ${visionDescriptor(vision.value)}`, {
                alignment: Alignment.StartCenter,
                fontSize: 11,
                color: AmbientTheme().colors.foreground.level2
            })
            Slider(vision, {
                start: 1,
                end: 10,
                step: 1,
                showTips: true,
                scrollEnabled: false,
                trackColor: AmbientTheme().colors.base.disable,
                progressColor: AmbientTheme().colors.base.primary,
                thumbColor: AmbientTheme().colors.base.primary,
                trackThickness: 6,
                thumbRadius: 12,
            })
        }
        VerticalSpace(12)

        // --- Occupation ---
        Text('Occupation', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(occupation, {
            placeholderText: 'Your profession or occupation',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })
        VerticalSpace(12)

        // --- Language ---
        Text('Preferred Language', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(language, {
            placeholderText: 'e.g. Russian, English, Chinese',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })
        VerticalSpace(12)

        // --- Interests ---
        Text('Interests', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(interests, {
            placeholderText: 'e.g. technology, cooking, travel',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })
        VerticalSpace(12)

        // --- Email ---
        Text('Email', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(email, {
            placeholderText: 'your@email.com',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })
        VerticalSpace(12)

        // --- WeChat ---
        Text('WeChat ID', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(wechat, {
            placeholderText: 'Your WeChat ID',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })
        VerticalSpace(12)

        // --- Phone ---
        Text('Phone', {
            alignment: Alignment.StartCenter,
            fontSize: 12,
            padding: indents(14, 0),
            color: AmbientTheme().colors.foreground.level1
        })
        TextField(phone, {
            placeholderText: '+1 555 123 4567',
            placeholderTextStyle: {
                foreground: AmbientTheme().colors.foreground.level3,
            } as TextStyle,
            corners: roundedCorners(18),
            height: 44,
            color: AmbientTheme().colors.background.surface,
            stroke: stroke(0, Color.Transparent),
        })

        OnDispose(() => {
            const trimmedName = name.text.trim()
            if (trimmedName.length > 0) nameRef.value = trimmedName
            const trimmedLocation = location.text.trim()
            if (trimmedLocation.length > 0) locationRef.value = trimmedLocation
            countryRef.value = country.value
            genderRef.value = gender.value
            ageRangeRef.value = ageRange.value
            const trimmedOccupation = occupation.text.trim()
            if (trimmedOccupation.length > 0) occupationRef.value = trimmedOccupation
            const trimmedLanguage = language.text.trim()
            if (trimmedLanguage.length > 0) languageRef.value = trimmedLanguage
            const trimmedInterests = interests.text.trim()
            if (trimmedInterests.length > 0) interestsRef.value = trimmedInterests
            const trimmedEmail = email.text.trim()
            if (trimmedEmail.length > 0) emailRef.value = trimmedEmail
            const trimmedWechat = wechat.text.trim()
            if (trimmedWechat.length > 0) wechatRef.value = trimmedWechat
            const trimmedPhone = phone.text.trim()
            if (trimmedPhone.length > 0) phoneRef.value = trimmedPhone
            const visionClamped = Math.min(10, Math.max(1, vision.value))
            visionRef.value = visionClamped.toString()
        })
    }
}

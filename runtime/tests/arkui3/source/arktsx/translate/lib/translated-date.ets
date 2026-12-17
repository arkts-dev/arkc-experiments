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
 * Month names for languages with translatable month words. Russian uses the
 * genitive case ("6 сентября"), which is how dates are written. CJK languages
 * (zh/ja/ko) use a numeric template instead and are handled in [TranslatedDate.format].
 */
const MONTH_NAMES: Map<string, string[]> = {
    "en": ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
    "fr": ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"],
    "de": ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"],
    "es": ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"],
    "it": ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre"],
    "pt": ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"],
    "ru": ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"],
}

function pad2(value: int): string {
    if (value < 10) {
        return `0${value}`
    }
    return `${value}`
}

/**
 * A calendar date rendered in a language-specific way. Deterministic and
 * offline — month names come from a local table, not the LLM. Languages without
 * month-name data (including unknown codes) fall back to ISO-8601 (`YYYY-MM-DD`).
 *
 * Overlaps the framework i18n `formatDate` (arktsx.ui), which only localizes
 * zh/ja/ko month names and otherwise emits English. This package is UI-free and
 * cannot import the framework, so the broader month-name tables (incl. Russian
 * genitive) live here instead.
 */
export class TranslatedDate {
    year: int
    month: int
    day: int

    constructor(year: int, month: int, day: int) {
        this.year = year
        this.month = month
        this.day = day
    }

    static fromDate(date: Date): TranslatedDate {
        return new TranslatedDate(date.getFullYear().toInt(), date.getMonth().toInt() + 1, date.getDate().toInt())
    }

    format(language: string): string {
        const code = language.toLowerCase()
        if (code === "zh" || code === "ja") {
            return `${this.year}年${this.month}月${this.day}日`
        }
        if (code === "ko") {
            return `${this.year}년 ${this.month}월 ${this.day}일`
        }
        const months = MONTH_NAMES.get(code)
        if (months !== undefined) {
            const name = months[this.month - 1]
            if (code === "en") {
                return `${name} ${this.day}, ${this.year}`
            }
            if (code === "de") {
                return `${this.day}. ${name} ${this.year}`
            }
            if (code === "es" || code === "pt") {
                return `${this.day} de ${name} de ${this.year}`
            }
            return `${this.day} ${name} ${this.year}`
        }
        return `${this.year}-${pad2(this.month)}-${pad2(this.day)}`
    }
}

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

import { DeckConfig, runDataDeck } from "../lib/index"

const deck: DeckConfig = {
    title: "Почему небо голубое?",
    theme: "light",
    transition: "fade",
    footer: { brand: "Физика атмосферы", label: "Оптика" },
    slides: [
        {
            kind: "cover",
            title: "Почему небо голубое?",
            subtitle: "Физика рассеяния света",
            kicker: "Презентация",
        },
        {
            kind: "bullets",
            title: "Наблюдение",
            kicker: "01",
            items: [
                "Днём небо голубое",
                "На закате и рассвете — красное",
                "В космосе небо чёрное",
                "Воздух прозрачен, но рассеивает свет",
            ],
        },
        {
            kind: "steps",
            title: "Механизм рассеяния",
            kicker: "02",
            steps: [
                { label: "Солнечный свет", detail: "Белый свет — смесь всех цветов спектра" },
                { label: "Рассеяние", detail: "Молекулы воздуха рассеивают свет в стороны" },
                { label: "Синий сильнее", detail: "Короткие волны рассеиваются сильнее длинных" },
            ],
        },
        {
            kind: "table",
            title: "Цвет и длина волны",
            kicker: "03",
            headers: ["Цвет", "Длина волны, нм", "Рассеяние"],
            rows: [
                ["Фиолетовый", "380–450", "сильное"],
                ["Синий", "450–495", "сильное"],
                ["Зелёный", "495–570", "среднее"],
                ["Красный", "620–750", "слабое"],
            ],
        },
        {
            kind: "matrix",
            title: "Почему именно синий?",
            subtitle: "Четыре фактора",
            kicker: "04",
            quadrants: [
                { label: "Атмосфера", title: "Молекулы", body: "Азот и кислород рассеивают свет" },
                { label: "Солнце", title: "Белый свет", body: "Спектр содержит все цвета" },
                { label: "Волна", title: "Закон Рэлея", body: "Рассеяние растёт для коротких волн" },
                { label: "Глаз", title: "Чувствительность", body: "Синий виден лучше фиолетового" },
            ],
        },
        {
            kind: "bullets",
            title: "Итог",
            kicker: "05",
            items: [
                "Причина — рэлеевское рассеяние света",
                "Короткие волны рассеиваются сильнее",
                "На закате прямой свет теряет синюю часть",
                "Вне атмосферы небо всегда чёрное",
            ],
        },
    ],
}

export function main(): void {
    runDataDeck(deck)
}

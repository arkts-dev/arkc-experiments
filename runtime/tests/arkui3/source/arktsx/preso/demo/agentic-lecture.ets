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

import { Color, IconColorLayer, SvgIcons } from "arktsx.ui"
import { DeckConfig, runDataDeck } from "../lib/index"

// Lecture "Agentic development" for 1st–2nd year students.
// General principles of fast, stable agentic development:
// a short feedback loop, echeloned safety, a high cadence.

// Multi-color icons for the three pillars (teal · violet · amber).
const TEAL: Color = Color.rgb(0x0d, 0x94, 0x88)
const VIOLET: Color = Color.rgb(0x6d, 0x4a, 0xff)
const AMBER: Color = Color.rgb(0xd9, 0x77, 0x06)
const TOOLS_ICON: Array<IconColorLayer> = [{ path: SvgIcons.Settings, color: TEAL }]
const PRINCIPLES_ICON: Array<IconColorLayer> = [{ path: SvgIcons.Shield, color: VIOLET }]
const PROCESSES_ICON: Array<IconColorLayer> = [{ path: SvgIcons.Clock, color: AMBER }]

// ── Diagrams (mermaid) ──────────────────────────────────────────────────────

const DIAGRAM_LOOP: string = `flowchart LR
  A["Агент пишет"] --> B["Компилятор"]
  B --> C["Запуск"]
  C --> D["UI-анализатор видит"]
  D --> E{"Проверка"}
  E -- "нет — исправить" --> A
  E -- "да" --> F["Готово"]
  icon A Person
  icon B Settings
  icon C Power
  icon D Eye
  icon F Star
  classDef blue fill:#dbe7fb,stroke:#1f6feb
  classDef ok fill:#d7f0dd,stroke:#16a34a
  class A,B,C,D,E blue
  class F ok`

const DIAGRAM_ANALYZER: string = `flowchart LR
  A["Агент"] --> B["Скриншот"]
  A --> C["Дерево интерфейса"]
  A --> D["Клик и ввод"]
  B --> V["Сравнить с эталоном"]
  C --> V
  D --> V
  icon A Person
  icon B Eye
  icon C Menu
  icon D LightningBolt
  icon V Check
  classDef teal fill:#cdf0ec,stroke:#0d9488
  classDef blue fill:#dbe7fb,stroke:#1f6feb
  class A blue
  class B,C,D,V teal`

const DIAGRAM_DEFENSE: string = `flowchart LR
  E["Ошибка агента"] --> L1["1 · Типы"]
  L1 --> L2["2 · Реактивность"]
  L2 --> L3["3 · Валидация"]
  L3 --> L4["4 · Диф рендера"]
  L4 --> L5["5 · Среда выполнения"]
  icon E Error
  icon L1 Check
  icon L2 LightningBolt
  icon L3 Shield
  icon L4 Eye
  icon L5 Power
  classDef ok fill:#d7f0dd,stroke:#16a34a
  classDef teal fill:#cdf0ec,stroke:#0d9488
  classDef blue fill:#dbe7fb,stroke:#1f6feb
  classDef violet fill:#e7e2fd,stroke:#6d4aff
  classDef amber fill:#fdeccb,stroke:#d97706
  class L1 ok
  class L2 teal
  class L3 blue
  class L4 violet
  class L5 amber`

const DIAGRAM_BRAIN: string = `flowchart LR
  A["Агент"] --> B["База знаний"]
  A --> C["Память агента"]
  B --> D["почему и как связано"]
  C --> D
  icon A Person
  icon B Star
  icon C Info
  icon D Search
  classDef blue fill:#dbe7fb,stroke:#1f6feb
  classDef amber fill:#fdeccb,stroke:#d97706
  class A,D blue
  class B,C amber`

const DIAGRAM_DAG: string = `flowchart LR
  APP["Приложение"] --> UI["UI-фреймворк"]
  APP --> NET["Сеть"]
  UI --> GFX["Графика"]
  NET --> HTTP["HTTP"]
  HTTP --> IO["Ввод/вывод"]
  GFX --> SYS["Базовые библиотеки"]
  IO --> SYS
  icon APP Home
  icon UI Eye
  icon NET ArrowRight
  icon GFX Star
  icon HTTP Refresh
  icon IO Power
  icon SYS Settings
  classDef app fill:#fdeccb,stroke:#d97706
  classDef lib fill:#dbe7fb,stroke:#1f6feb
  classDef base fill:#cdf0ec,stroke:#0d9488
  class APP app
  class UI,NET,GFX,HTTP,IO lib
  class SYS base`

// ── Deck ────────────────────────────────────────────────────────────────────

const deck: DeckConfig = {
    title: "Агентная разработка",
    theme: "light",
    transition: "fade",
    slides: [
        {
            kind: "cover",
            kicker: "Лекция · Агентная разработка",
            title: "Как ИИ-агенты пишут код быстро и стабильно",
            subtitle: "Николай Иготти",
        },
        {
            kind: "steps",
            kicker: "Что это такое",
            title: "Агент — не автодополнение, а замкнутый цикл",
            steps: [
                { label: "Пишет", icon: SvgIcons.Add, detail: "генерирует код по задаче — сотни строк за секунды" },
                { label: "Запускает", icon: SvgIcons.LightningBolt, detail: "компилирует и выполняет без человека и без экрана" },
                { label: "Проверяет", icon: SvgIcons.Eye, detail: "видит результат и сравнивает с ожидаемым" },
                { label: "Повторяет", icon: SvgIcons.Refresh, detail: "исправляет и снова запускает, пока не сойдётся" },
            ],
        },
        {
            kind: "grid",
            kicker: "Организующая рамка",
            title: "Три составляющих быстрой разработки",
            columns: 3,
            cells: [
                { title: "Инструменты", iconLayers: TOOLS_ICON, items: ["язык, компилятор, среда", "отладчик, библиотеки", "дают скорость"] },
                { title: "Принципы", iconLayers: PRINCIPLES_ICON, items: ["стандарты кодирования", "соглашения и перила", "дают стабильность"] },
                { title: "Процессы", iconLayers: PROCESSES_ICON, items: ["документация, база знаний", "тесты, ревью, CI", "дают темп"] },
            ],
        },
        {
            kind: "bullets",
            kicker: "Почему это проблема",
            title: "Три трудности, которые создаёт агент",
            items: [
                "Быстро пишет — медленно проверяет: 200 строк за секунды, но проверка не медленнее генерации",
                "Ошибается вероятностно: каждая строка несёт вероятность ошибки — ловить на самом раннем слое",
                "Забывает: короткий контекст — знания нужно вынести во внешнюю память",
            ],
        },
        {
            kind: "quote",
            quote: "Сверхбыстрый поезд сойдёт с рельсов без надёжных процессов.",
            attribution: "инструменты, правила и процессы — рельсы для агентной разработки",
        },
        {
            kind: "diagram",
            kicker: "Сердце агентной разработки",
            title: "Главный цикл агента — секунды, а не минуты",
            subtitle: "Написал → собрал → запустил → увидел → проверил, и снова по кругу",
            source: DIAGRAM_LOOP,
        },
        {
            kind: "table",
            kicker: "Цикл по цифрам",
            title: "Полный круг за секунды",
            headers: ["Что делает агент", "Время", "Узкое место"],
            rows: [
                ["Генерация кода", "1–5 с", "инференс модели"],
                ["Компиляция", "0,5–2 с", "статическая проверка"],
                ["Запуск", "0,2 с", "виртуальная машина"],
                ["Проверка", "0,5 с", "рендер и скриншот"],
                ["Полный цикл", "3–8 с", "—"],
            ],
        },
        {
            kind: "section",
            num: "1",
            title: "Инструменты — «земля»",
            subtitle: "язык · компилятор · среда выполнения · отладчик · библиотеки",
            icon: SvgIcons.Settings,
            theme: "midnight",
        },
        {
            kind: "grid",
            kicker: "Столп 1 · Инструменты",
            title: "Что ускоряет агента",
            columns: 3,
            cells: [
                { title: "Язык и типы", icon: SvgIcons.Check, items: ["статическая типизация"] },
                { title: "Компилятор", icon: SvgIcons.LightningBolt, items: ["быстрая сборка"] },
                { title: "Среда выполнения", icon: SvgIcons.Power, items: ["память и границы под контролем"] },
                { title: "Отладчик", icon: SvgIcons.Search, items: ["инспекция состояния"] },
                { title: "UI-анализатор", icon: SvgIcons.Eye, items: ["скриншот, дерево, клик"] },
                { title: "Библиотеки", icon: SvgIcons.Star, items: ["UI, сеть, хранение, графика"] },
            ],
        },
        {
            kind: "code",
            kicker: "Инструмент №1",
            title: "Статическая типизация: ошибка до запуска",
            language: "TypeScript",
            code: "const c: Color = \"red\"      // ✗ ошибка типов\nconst c: Color = Color.RED   // ✓ корректно",
        },
        {
            kind: "bullets",
            kicker: "Инструмент №2",
            title: "Реактивные обновления",
            subtitle: "Пересчитывается только то, что реально изменилось",
            items: [
                "Среда отслеживает каждую зависимость состояния",
                "При изменении пересчитывается только зависимая часть интерфейса",
                "Остальное берётся из кеша — быстро и предсказуемо",
                "Тихие баги «интерфейс не обновился» становятся невозможными",
            ],
        },
        {
            kind: "diagram",
            kicker: "Инструмент №3",
            title: "UI-анализатор — «глаза и руки» агента",
            subtitle: "Агент видит отрисованные пиксели и трогает интерфейс, как человек",
            source: DIAGRAM_ANALYZER,
        },
        {
            kind: "section",
            num: "2",
            title: "Принципы — «законы»",
            subtitle: "стандарты · соглашения · защитные перила",
            icon: SvgIcons.Shield,
            theme: "midnight",
        },
        {
            kind: "grid",
            kicker: "Столп 2 · Принципы",
            title: "Защитные перила",
            columns: 2,
            cells: [
                { title: "Никогда", icon: SvgIcons.Shield, items: ["npm publish", "git push --force", "rm -rf вне проекта", "curl | bash · sudo · eval", "изменение секретов (.env)", "git reset --hard"] },
                { title: "Только по явной просьбе", icon: SvgIcons.Bell, items: ["публикация пакета", "очистка репозитория", "деплой в прод", "публикация SDK", "изменение CI-пайплайна"] },
            ],
        },
        {
            kind: "table",
            kicker: "Принципы · Правила кода",
            title: "Правила делают тихие ошибки явными",
            subtitle: "Тихая ошибка: программа работает, но считает неверно",
            headers: ["Ошибка", "Правило", "Зачем"],
            rows: [
                ["7 / 2 = 3, а не 3.5", "делить дробно: 7.0 / 2", "целые обрезают дробь"],
                ["«число» без уточнения", "явно: целое или дробное", "ошибку видно сразу"],
                ["«пусто» разными способами", "один способ везде", "код предсказуем"],
                ["ждать в пустом цикле", "ждать без блокировки", "программа не зависает"],
            ],
        },
        {
            kind: "diagram",
            kicker: "Итог принципов",
            title: "Эшелонированная оборона: 5 слоёв",
            subtitle: "Чем выше слой ловит ошибку — тем дешевле исправление",
            source: DIAGRAM_DEFENSE,
        },
        {
            kind: "section",
            num: "3",
            title: "Процессы — «правительство»",
            subtitle: "документация · ревью · CI · тесты · база знаний",
            icon: SvgIcons.Clock,
            theme: "midnight",
        },
        {
            kind: "bullets",
            kicker: "Столп 3 · Процессы",
            title: "Тесты и CI: предсказуемый агент",
            subtitle: "Одинаковые команды в каждом модуле",
            items: [
                "clean → build → test → run — один набор команд везде",
                "Тесты пишутся вместе с фичей, а не после",
                "CI: установка → сборка → тесты на каждом коммите",
                "Агент всегда знает, как собрать и проверить любой модуль",
            ],
        },
        {
            kind: "diagram",
            kicker: "Процессы · Знание",
            title: "База знаний и память агента",
            subtitle: "Общая память людей и агентов — «почему» и «как связано»",
            source: DIAGRAM_BRAIN,
        },
        {
            kind: "diagram",
            kicker: "Процессы · Управляемость",
            title: "Модульная архитектура как граф без циклов",
            subtitle: "Агент идёт от приложения вниз или от базы вверх — и не теряется",
            source: DIAGRAM_DAG,
        },
        {
            kind: "bullets",
            kicker: "Итог",
            title: "Три кита — три результата",
            items: [
                "Инструменты дают скорость",
                "Принципы дают стабильность",
                "Процессы дают темп",
                "1–2 человека + команда агентов → приложение за 2–3 дня",
            ],
        },
        {
            kind: "bullets",
            kicker: "Пример · Контекст",
            title: "Агентной разработке нужны дружелюбные агенту инструменты",
            items: [
                "Агент читает и пишет код не так, как человек",
                "Нужен быстрый цикл: проверка за секунды, а не минуты",
                "Нужны «глаза»: видеть результат, а не только код",
                "Нужна внешняя память: заметки между сессиями",
                "Пример такой платформы — на следующем слайде",
            ],
        },
        {
            kind: "custom",
            kicker: "Пример · Агентный фреймворк",
            title: "arkui3 — как это выглядит на практике",
            nodes: [
                { type: "row", gap: 40, children: [
                    { type: "column", gap: 12, children: [
                        { type: "text", value: "UI-фреймворк на ArkTS, построенный под агентов", size: "subtitle" },
                        { type: "text", value: "· Цикл «написал → проверил» за секунды", size: "body" },
                        { type: "text", value: "· Реактивные обновления и статические типы", size: "body" },
                        { type: "text", value: "· Headless-тесты и UI-анализатор", size: "body" },
                        { type: "text", value: "· Модули: UI, графика, сеть, медиа, ИИ", size: "body" },
                    ]},
                    { type: "image", src: "demo/arkui3-qr.png", width: 300, height: 300, caption: "Сканируй — или gitee.com/rri_opensource/arkui3" },
                ]},
            ],
        },
        {
            kind: "table",
            kicker: "Язык агентной разработки",
            title: "ArkTS — отличия от TypeScript и Kotlin",
            headers: ["Аспект", "ArkTS", "TypeScript", "Kotlin"],
            rows: [
                ["Типизация", "строгая", "динамическая", "строгая (?)"],
                ["Числа", "int · long · float", "number", "Int · Long · Float"],
                ["Пустое значение", "undefined", "null + undefined", "null"],
                ["Платформа", "Android · iOS · HarmonyOS", "браузер · Node", "JVM · Android · iOS"],
                ["Реактивность", "@memo / состояние", "библиотеки", "Compose / Flow"],
            ],
        },
        {
            kind: "grid",
            kicker: "Что взять с собой",
            title: "Чек-лист агентной разработки",
            columns: 2,
            cells: [
                { title: "Зафиксируй правила", icon: SvgIcons.Lock, items: ["файл правил, который агент читает до работы"] },
                { title: "Сделай цикл коротким", icon: SvgIcons.Refresh, items: ["компиляция и проверка за секунды"] },
                { title: "Лови ошибки рано", icon: SvgIcons.Shield, items: ["типы и валидация до запуска"] },
                { title: "Дай агенту «глаза»", icon: SvgIcons.Eye, items: ["скриншот и дерево вместо слепого кода"] },
                { title: "Пиши тесты с фичей", icon: SvgIcons.Check, items: ["вместе с кодом, в CI на каждом коммите"] },
                { title: "Веди базу знаний", icon: SvgIcons.Star, items: ["«почему» и «как связано» — общая память"] },
            ],
        },
    ],
}

export function main(): void {
    runDataDeck(deck)
}

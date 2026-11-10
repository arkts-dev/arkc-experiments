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

import { memo } from "arkui.incremental.runtime.annotations"
import { remember, rememberMutableState, RepeatByArray, MutableState } from "arkui.incremental.runtime"
import {
    RunApplication,
    ApplicationContext,
    Text,
    VBox,
    Row,
    Column,
    ScrollableColumn,
    SizePolicy,
    size,
    Button,
    TextField,
    TextStyle,
    rememberTextFieldState,
    TextCommitReason,
    Card,
    AmbientTheme,
    indents,
    Alignment,
    CheckBox,
    Color,
    roundedCorners,
    stroke,
    VerticalSpace,
    getGraspProxyEnv,
    Markdown,
} from "arktsx.ui"
import { Process } from "arktsx.io"
import { AICapability, getVendorsForCapability, LlmVendor, llmVendorToString, getAIConfig, parseLlmVendor } from "arktsx.llm"
import {
    AIController,
    WithAI,
    AIText,
    AIMarkdown,
    AIList,
    AICode,
    AIImage,
    AISVGImage,
    AISpeech,
    AITranslate,
    AILayout,
    A2UI,
} from "arktsx.ai-components"

const DEFAULT_PROMPT = "Julia Dream"

// Capability→vendors is a static mapping, so resolve it once at module load
// rather than re-running it on every settings-panel re-render.
const TEXT_VENDORS = getVendorsForCapability(AICapability.Text)
const VISION_VENDORS = getVendorsForCapability(AICapability.Vision)
const IMAGE_VENDORS = getVendorsForCapability(AICapability.ImageGeneration)
const TTS_VENDORS = getVendorsForCapability(AICapability.TextToSpeech)

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") == "1"
}

function folderIdFromEnv(): string {
    return Process.current().getEnv("YANDEX_FOLDER_ID")
}

@memo
function DemoApplication(context: ApplicationContext): void {
    const storage = context.getPersistentStorage()
    const textVendorState = storage.getState<string>("aiTextVendor", "glm")
    const visionVendorState = storage.getState<string>("aiVisionVendor", "glm")
    const imageVendorState = storage.getState<string>("aiImageVendor", "glm")
    const ttsVendorState = storage.getState<string>("aiTtsVendor", "glm")
    const textKeyState = storage.getState<string>("aiTextKey", "")
    const visionKeyState = storage.getState<string>("aiVisionKey", "")
    const imageKeyState = storage.getState<string>("aiImageKey", "")
    const ttsKeyState = storage.getState<string>("aiTtsKey", "")
    const folderIdState = storage.getState<string>("aiFolderId", folderIdFromEnv())
    const showSettings = rememberMutableState(false)
    const promptField = rememberTextFieldState(DEFAULT_PROMPT)
    const submittedPrompt = rememberMutableState<string>(DEFAULT_PROMPT)
    const controllerState = rememberMutableState<AIController | undefined>(undefined)
    const runId = rememberMutableState(0)

    const generate = (): void => {
        const config = getAIConfig(parseLlmVendor(textVendorState.value), textKeyState.value)
        const visionConfig = getAIConfig(parseLlmVendor(visionVendorState.value), visionKeyState.value)
        const imageConfig = getAIConfig(parseLlmVendor(imageVendorState.value), imageKeyState.value)
        const ttsConfig = getAIConfig(parseLlmVendor(ttsVendorState.value), ttsKeyState.value)
        config.vision = visionConfig.vision
        config.imageGeneration = imageConfig.imageGeneration
        config.textToSpeech = ttsConfig.textToSpeech
        config.ttsDefaults = ttsConfig.ttsDefaults
        config.folderId = folderIdState.value
        controllerState.value = new AIController(context.getHttpClient(), config)
        submittedPrompt.value = promptField.text
        runId.value++
    }

    ScrollableColumn({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: AmbientTheme().colors.background.primary,
    }) {
        VBox({
            direction: "vertical",
            gap: 16,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(24),
        }) {
            VBox({ direction: "vertical", gap: 4, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                Text("AI Components", { fontSize: 28, textColor: AmbientTheme().colors.foreground.level1 })
                Text("One prompt, a whole UI — streamed live.", { fontSize: 15, textColor: AmbientTheme().colors.foreground.level2 })
            }

            Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentAlignment: Alignment.EndCenter }) {
                Button({ text: showSettings.value ? "Close settings" : "Settings", onClick: () => { showSettings.value = !showSettings.value } })
            }

            if (showSettings.value) {
                SettingsPanel(
                    textVendorState, visionVendorState, imageVendorState, ttsVendorState,
                    textKeyState, visionKeyState, imageKeyState, ttsKeyState, folderIdState,
                )
            }

            Card({ widthPolicy: SizePolicy.Stretched, alignment: Alignment.StartTop }) {
                VBox({ direction: "vertical", gap: 10, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
                    Text("Prompt", { fontSize: 13, textColor: AmbientTheme().colors.foreground.level2 })
                    TextField(promptField, {
                        placeholderText: "What should I build?",
                        widthPolicy: SizePolicy.Stretched,
                        onValueCommitted: (value: string, reason: TextCommitReason) => {
                            if (reason === TextCommitReason.OnEnter) {
                                generate()
                            }
                        },
                    })
                    Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentAlignment: Alignment.EndCenter }) {
                        Button({
                            text: "Generate",
                            onClick: () => { generate() },
                        })
                    }
                }
            }

            // Keyed remount so each Generate re-runs generation with a fresh controller.
            if (runId.value > 0 && controllerState.value !== undefined) {
                RepeatByArray([runId.value], (id: int) => id, (id: int) => {
                    DemoCanvas(controllerState.value!, submittedPrompt.value)
                })
            }
        }
    }
}

@memo
function SettingsPanel(
    textVendorState: MutableState<string>,
    visionVendorState: MutableState<string>,
    imageVendorState: MutableState<string>,
    ttsVendorState: MutableState<string>,
    textKeyState: MutableState<string>,
    visionKeyState: MutableState<string>,
    imageKeyState: MutableState<string>,
    ttsKeyState: MutableState<string>,
    folderIdState: MutableState<string>,
): void {
    Card({ widthPolicy: SizePolicy.Stretched, alignment: Alignment.StartTop }) {
        Column({ contentGap: 4, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            CapabilitySettings("Text", textVendorState, TEXT_VENDORS, textKeyState)
            CapabilitySettings("Vision", visionVendorState, VISION_VENDORS, visionKeyState)
            CapabilitySettings("Image generation", imageVendorState, IMAGE_VENDORS, imageKeyState)
            CapabilitySettings("Text-to-speech", ttsVendorState, TTS_VENDORS, ttsKeyState)
            SettingLabel("Yandex folder ID (for YandexART)")
            KeyField(folderIdState, "b1g…")
            VerticalSpace(6)
        }
    }
}

@memo
function CapabilitySettings(
    label: string,
    vendorState: MutableState<string>,
    vendors: LlmVendor[],
    keyState: MutableState<string>,
): void {
    SettingLabel(label)
    VendorPopdown(vendorState, vendors)
    KeyField(keyState, "Enter API key")
    VerticalSpace(6)
}

@memo
function SettingLabel(text: string): void {
    Text(text, {
        alignment: Alignment.StartCenter,
        fontSize: 12,
        padding: indents(6, 0),
        textColor: AmbientTheme().colors.foreground.level1,
    })
}

@memo
function KeyField(keyState: MutableState<string>, placeholder: string): void {
    // Capture the persisted value once (non-reactively) — reading keyState.value
    // directly in the @memo body subscribes and re-renders in a loop.
    const field = rememberTextFieldState(remember((): string => keyState.value))
    TextField(field, {
        placeholderText: placeholder,
        placeholderTextStyle: { foreground: AmbientTheme().colors.foreground.level3 } as TextStyle,
        corners: roundedCorners(18),
        height: 44,
        color: AmbientTheme().colors.background.surface,
        stroke: stroke(0, Color.Transparent),
    })
    Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentAlignment: Alignment.EndCenter }) {
        Button({ text: "Save", onClick: () => { keyState.value = field.text.trim() } })
    }
}

@memo
function VendorPopdown(selected: MutableState<string>, vendors: LlmVendor[]): void {
    const expanded = rememberMutableState(false)
    Column({
        heightPolicy: SizePolicy.Wrapped,
        color: AmbientTheme().colors.background.surface,
        corners: roundedCorners(18),
        padding: indents(12, 14),
    }) {
        Row({
            contentGap: 8,
            heightPolicy: SizePolicy.Wrapped,
            color: Color.Transparent,
            onClick: () => { expanded.value = !expanded.value },
        }) {
            Text(`${selected.value} ▼`, { textColor: AmbientTheme().colors.foreground.level1 })
        }
        if (expanded.value) {
            Column({ contentGap: 0, heightPolicy: SizePolicy.Wrapped, color: Color.Transparent }) {
                RepeatByArray(vendors, (_vendor: LlmVendor, index: int) => index, (vendor: LlmVendor) => {
                    Row({
                        contentGap: 20,
                        heightPolicy: SizePolicy.Wrapped,
                        color: Color.Transparent,
                        padding: indents(4, 10),
                        onClick: () => { selected.value = llmVendorToString(vendor); expanded.value = false },
                    }) {
                        CheckBox(selected.value === llmVendorToString(vendor))
                        Text(llmVendorToString(vendor), { textColor: AmbientTheme().colors.foreground.level1 })
                    }
                })
            }
        }
    }
}

@memo
function DemoCanvas(controller: AIController, prompt: string): void {
    WithAI(controller) {
        VBox({ direction: "vertical", gap: 12, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            AiCard("Hero layout (LLM-chosen)", "AILayout(prompt) {\n    AIText(prompt, \"English\", 36)\n    AIImage(prompt, size(512, 512))\n}") {
                AILayout(prompt) {
                    AIText(prompt, "English", 36)
                    AIImage(prompt, size(512, 512))
                }
            }
            AiCard("Brief", "AIMarkdown(prompt, 140, \"English\")") {
                AIMarkdown(prompt, 140, "English")
            }
            AiCard("Takeaways", "AIList(prompt, \"English\", 5)") {
                AIList(prompt, "English", 5)
            }
            AiCard("Code", "AICode(\"a helper to pick a weekend destination\", \"typescript\")") {
                AICode("a helper to pick a weekend destination", "typescript")
            }
            AiCard("Translate", "AITranslate(\"Hello! …\", \"auto\", \"ru\")") {
                AITranslate("Hello! Where would you like to travel this weekend?", "auto", "ru")
            }
            AiCard("Speech", "AISpeech(\"Welcome to the AI components demo.\")") {
                AISpeech("Welcome to the AI components demo. This is speech synthesis.")
            }
            AiCard("SVG image", "AISVGImage(\"a colorful sun\", size(48, 48))") {
                AISVGImage("a colorful sun", size(48, 48))
            }
            AiCard("Generated UI", "A2UI(prompt)") {
                A2UI(prompt)
            }
        }
    }
}

@memo
function AiCard(title: string, source: string, @memo content: () => void): void {
    Card({ widthPolicy: SizePolicy.Stretched, alignment: Alignment.StartTop }) {
        VBox({ direction: "vertical", gap: 8, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            Text(title, { fontSize: 13, textColor: AmbientTheme().colors.foreground.level2 })
            Markdown("```typescript\n" + source + "\n```")
            content()
        }
    }
}

export function main(): void {
    RunApplication(DemoApplication, {
        appTitle: "AI Components Demo",
        frameWidth: 720,
        frameHeight: 960,
        headless: isHeadless(),
        graspUrl: getGraspProxyEnv(),
    })
    // RunApplication returns once the window closes; force the process out so the
    // demo does not linger after deinit.
    new StdProcess.ProcessManager().exit(0)
}

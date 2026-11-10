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

#include <cstring>

#include "xlog.h"
#include "keyboard.h"
#include "arktsxcomponent.h"
#include "kbd-utils.h"

#include <inputmethod/inputmethod_controller_capi.h>
#include <inputmethod/inputmethod_text_editor_proxy_capi.h>
#include <inputmethod/inputmethod_attach_options_capi.h>
#include <inputmethod/inputmethod_text_config_capi.h>
#include <inputmethod/inputmethod_text_avoid_info_capi.h>
#include <inputmethod/inputmethod_types_capi.h>
#include <info/application_target_sdk_version.h>

namespace KeyboardProvider {
    
// see in arktsx/graphics/src/ets/platform.ets
inline const int KEY_BACKSPACE = 259;

static InputMethod_InputMethodProxy *inputMethodProxy = nullptr;
static InputMethod_TextEditorProxy *textEditorProxy = nullptr;
static bool attached = false;
static ArkUI_ContextHandle uiContext = nullptr;
static int32_t windowId = -1;

// Converts UTF-16 (OHOS IME text encoding) to UTF-8 (interop layer encoding).
// Replaces unpaired surrogates with U+FFFD (replacement character).
static std::string utf16ToUtf8(const char16_t *text, size_t length) {
    std::string result;
    result.reserve(length * 3);
    for (size_t i = 0; i < length; i++) {
        uint32_t codepoint = static_cast<uint16_t>(text[i]);

        // Handle surrogate pairs for codepoints above U+FFFF
        if (codepoint >= 0xD800 && codepoint <= 0xDBFF) {
            // High surrogate — must be followed by a low surrogate
            if (i + 1 < length) {
                uint32_t low = static_cast<uint16_t>(text[i + 1]);
                if (low >= 0xDC00 && low <= 0xDFFF) {
                    codepoint = 0x10000 + ((codepoint - 0xD800) << 10) + (low - 0xDC00);
                    i++;
                } else {
                    codepoint = 0xFFFD; // unpaired high surrogate
                }
            } else {
                codepoint = 0xFFFD; // high surrogate at end of string
            }
        } else if (codepoint >= 0xDC00 && codepoint <= 0xDFFF) {
            codepoint = 0xFFFD; // unpaired low surrogate
        }

        // Encode codepoint as UTF-8
        if (codepoint < 0x80) {
            // 1-byte: 0xxxxxxx
            result += static_cast<char>(codepoint);
        } else if (codepoint < 0x800) {
            // 2-byte: 110xxxxx 10xxxxxx
            result += static_cast<char>(0xC0 | (codepoint >> 6));
            result += static_cast<char>(0x80 | (codepoint & 0x3F));
        } else if (codepoint < 0x10000) {
            // 3-byte: 1110xxxx 10xxxxxx 10xxxxxx
            result += static_cast<char>(0xE0 | (codepoint >> 12));
            result += static_cast<char>(0x80 | ((codepoint >> 6) & 0x3F));
            result += static_cast<char>(0x80 | (codepoint & 0x3F));
        } else {
            // 4-byte: 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx
            result += static_cast<char>(0xF0 | (codepoint >> 18));
            result += static_cast<char>(0x80 | ((codepoint >> 12) & 0x3F));
            result += static_cast<char>(0x80 | ((codepoint >> 6) & 0x3F));
            result += static_cast<char>(0x80 | (codepoint & 0x3F));
        }
    }
    return result;
}

static void onInsertText(InputMethod_TextEditorProxy *proxy, const char16_t *text, size_t length) {
    if (!text || length == 0) return;
    auto utf8Text = utf16ToUtf8(text, length);
    XComponent::engine.pushEvent(Engine::TextEvent{utf8Text, -1, -1, true});
}

static void onDeleteForward(InputMethod_TextEditorProxy *proxy, int32_t length) {
}

static void onDeleteBackward(InputMethod_TextEditorProxy *proxy, int32_t length) {
    XComponent::engine.pushEvent(Engine::KeyEvent{KEY_BACKSPACE, 0, 0, true});
}

static void onKeyboardStatus(InputMethod_TextEditorProxy *proxy, InputMethod_KeyboardStatus status) {
    if (status == IME_KEYBOARD_STATUS_HIDE) {
        XComponent::engine.setKeyboardBottomInset(0);
        // IME service deactivates clients on keyboard hide. Reset attached state
        // so the next showKeyboard() triggers a fresh attach.
        // Do NOT destroy textEditorProxy here — the IME may still reference it
        // during the hide/show transition when switching between TextFields.
        if (attached) {
            inputMethodProxy = nullptr;
            attached = false;
        }
        return;
    }

    if (status != IME_KEYBOARD_STATUS_SHOW || windowId < 0) return;

    XComponent::engine.setKeyboardBottomInset(getKeyboardHeight(windowId, XComponent::engine.height));
}

static void onSendEnterKey(InputMethod_TextEditorProxy *proxy, InputMethod_EnterKeyType enterKeyType) {
}

static void onGetTextConfig(InputMethod_TextEditorProxy *proxy, InputMethod_TextConfig *config) {
    OH_TextConfig_SetInputType(config, IME_TEXT_INPUT_TYPE_TEXT);
    OH_TextConfig_SetEnterKeyType(config, IME_ENTER_KEY_DONE);

    int32_t wid = 0;
    if (OH_TextConfig_GetWindowId(config, &wid) == IME_ERR_OK && wid > 0) {
        windowId = wid;
    }
}

static void onMoveCursor(InputMethod_TextEditorProxy *proxy, InputMethod_Direction direction) {
}

static void onHandleSetSelection(InputMethod_TextEditorProxy *proxy, int32_t start, int32_t end) {
}

static void onHandleExtendAction(InputMethod_TextEditorProxy *proxy, InputMethod_ExtendAction action) {
}

static void onGetLeftTextOfCursor(InputMethod_TextEditorProxy *proxy, int32_t number, char16_t text[], size_t *length) {
    if (length) *length = 0;
}

static void onGetRightTextOfCursor(InputMethod_TextEditorProxy *proxy, int32_t number, char16_t text[], size_t *length) {
    if (length) *length = 0;
}

static int32_t onGetTextIndexAtCursor(InputMethod_TextEditorProxy *proxy) {
    return 0;
}

static int32_t onReceivePrivateCommand(InputMethod_TextEditorProxy *proxy, InputMethod_PrivateCommand *privateCommand[], size_t size) {
    return 0;
}

static int32_t onSetPreviewText(InputMethod_TextEditorProxy *proxy, const char16_t text[], size_t length, int32_t start, int32_t end) {
    return 0;
}

static void onFinishTextPreview(InputMethod_TextEditorProxy *proxy) {
}

void setUIContext(ArkUI_ContextHandle ctx) {
    uiContext = ctx;
}

void setWindowId(int32_t wid) {
    windowId = wid;
}

static void ensureAttached() {
    if (attached) return;

    // Clean up stale proxy from a previous attach cycle.
    // The IME may briefly reference the old proxy after keyboard hide,
    // but by the time we re-attach it should have finished with it.
    if (textEditorProxy) {
        OH_TextEditorProxy_Destroy(textEditorProxy);
        textEditorProxy = nullptr;
    }

    // Set target SDK version if not already set (framework may not set it for native-only apps)
    int currentVersion = get_application_target_sdk_version();
    if (currentVersion == SDK_VERSION_FUTURE) {
#ifdef OH_API_VERSION_26
        set_application_target_sdk_version(OH_API_VERSION_26);
#else
        set_application_target_sdk_version(20);
#endif
    }

    textEditorProxy = OH_TextEditorProxy_Create();
    if (!textEditorProxy) {
        XLOGE("[KeyboardProvider] failed to create text editor proxy");
        return;
    }

    OH_TextEditorProxy_SetInsertTextFunc(textEditorProxy, onInsertText);
    OH_TextEditorProxy_SetDeleteForwardFunc(textEditorProxy, onDeleteForward);
    OH_TextEditorProxy_SetDeleteBackwardFunc(textEditorProxy, onDeleteBackward);
    OH_TextEditorProxy_SetSendKeyboardStatusFunc(textEditorProxy, onKeyboardStatus);
    OH_TextEditorProxy_SetSendEnterKeyFunc(textEditorProxy, onSendEnterKey);
    OH_TextEditorProxy_SetGetTextConfigFunc(textEditorProxy, onGetTextConfig);
    OH_TextEditorProxy_SetMoveCursorFunc(textEditorProxy, onMoveCursor);
    OH_TextEditorProxy_SetHandleSetSelectionFunc(textEditorProxy, onHandleSetSelection);
    OH_TextEditorProxy_SetHandleExtendActionFunc(textEditorProxy, onHandleExtendAction);
    OH_TextEditorProxy_SetGetLeftTextOfCursorFunc(textEditorProxy, onGetLeftTextOfCursor);
    OH_TextEditorProxy_SetGetRightTextOfCursorFunc(textEditorProxy, onGetRightTextOfCursor);
    OH_TextEditorProxy_SetGetTextIndexAtCursorFunc(textEditorProxy, onGetTextIndexAtCursor);
    OH_TextEditorProxy_SetReceivePrivateCommandFunc(textEditorProxy, onReceivePrivateCommand);
    OH_TextEditorProxy_SetSetPreviewTextFunc(textEditorProxy, onSetPreviewText);
    OH_TextEditorProxy_SetFinishTextPreviewFunc(textEditorProxy, onFinishTextPreview);

    // Ensure callbacks run on main thread (API 26+)
#ifdef OH_API_VERSION_26
    OH_TextEditorProxy_SetCallbackInMainThread(textEditorProxy, true);
#endif

    InputMethod_AttachOptions *options = OH_AttachOptions_Create(false);
    if (!options) {
        XLOGE("[KeyboardProvider] failed to create attach options");
        OH_TextEditorProxy_Destroy(textEditorProxy);
        textEditorProxy = nullptr;
        return;
    }

    // Try basic Attach first (API 12+), then AttachWithUIContext (API 23+) if available
    InputMethod_ErrorCode err = OH_InputMethodController_Attach(textEditorProxy, options, &inputMethodProxy);
#ifdef OH_API_VERSION_26
    if (err != IME_ERR_OK && uiContext) {
        XLOGE("[KeyboardProvider] basic Attach failed, trying AttachWithUIContext");
        err = OH_InputMethodController_AttachWithUIContext(uiContext, textEditorProxy, options, &inputMethodProxy);
    }
#endif
    OH_AttachOptions_Destroy(options);

    if (err != IME_ERR_OK) {
        XLOGE("[KeyboardProvider] attach failed: %{public}d", err);
        OH_TextEditorProxy_Destroy(textEditorProxy);
        textEditorProxy = nullptr;
        return;
    }

    attached = true;
    XLOGI("[KeyboardProvider] attached successfully");
}

void detach() {
    if (inputMethodProxy) {
        OH_InputMethodController_Detach(inputMethodProxy);
        inputMethodProxy = nullptr;
    }
    if (textEditorProxy) {
        OH_TextEditorProxy_Destroy(textEditorProxy);
        textEditorProxy = nullptr;
    }
    attached = false;
    XLOGI("[KeyboardProvider] detached");
}

static void showKeyboard() {
    ensureAttached();
    if (inputMethodProxy) {
        OH_InputMethodProxy_ShowKeyboard(inputMethodProxy);
    }
}

static void hideKeyboard() {
    if (!attached || !inputMethodProxy) return;
    OH_InputMethodProxy_HideKeyboard(inputMethodProxy);
}

void setKeyboardVisible(bool show) {
    if (show) showKeyboard();
    else hideKeyboard();
}

} // namespace KeyboardProvider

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
package com.arkui3.core

import android.text.Editable
import android.text.SpannableStringBuilder
import android.view.KeyEvent
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.CompletionInfo
import android.view.inputmethod.CorrectionInfo
import android.view.inputmethod.InputConnection
import android.widget.EditText

internal class NativeInputConnection(private val view: EditText) : BaseInputConnection(view, true) {
    private val Commit = 1

    private val proxy = InputProxy()
    private val editable = SpannableStringBuilder()

    override fun getEditable(): Editable = editable

    private var isComposing = false
    // Tracks what text has already been sent to the engine as delta,
    // so we only send new characters (not the full composing text each time).
    private var sentToEngine = ""

    override fun setComposingText(text: CharSequence, newCursorPosition: Int): Boolean {
        isComposing = true
        val current = text.toString()
        super.setComposingText(current, newCursorPosition)

        when {
            current.length > sentToEngine.length && current.startsWith(sentToEngine) -> {
                // Text grew — send new characters as delta
                val delta = current.substring(sentToEngine.length)
                proxy.sendType(Commit, 1, delta)
                sentToEngine = current
            }
            current.length < sentToEngine.length && sentToEngine.startsWith(current) -> {
                // Text shrank (backspace during composing) — send DEL for removed characters
                val removedCodePoints = countCodePoints(sentToEngine, current.length, sentToEngine.length)
                repeat(removedCodePoints) {
                    proxy.sendKey(KeyEvent.KEYCODE_DEL, 0, KeyEvent.ACTION_DOWN)
                }
                sentToEngine = current
            }
            current != sentToEngine -> {
                // Text changed completely (auto-correct, language switch) — delete old, insert new
                val oldCodePoints = countCodePoints(sentToEngine, 0, sentToEngine.length)
                repeat(oldCodePoints) {
                    proxy.sendKey(KeyEvent.KEYCODE_DEL, 0, KeyEvent.ACTION_DOWN)
                }
                if (current.isNotEmpty()) {
                    proxy.sendType(Commit, 1, current)
                }
                sentToEngine = current
            }
        }
        return true
    }

    override fun finishComposingText(): Boolean {
        isComposing = false
        sentToEngine = ""
        return super.finishComposingText()
    }

    override fun commitText(text: CharSequence, newCursorPosition: Int): Boolean {
        val current = text.toString()
        super.commitText(current, newCursorPosition)

        if (isComposing) {
            when {
                current.length > sentToEngine.length && current.startsWith(sentToEngine) -> {
                    // Text grew — send new characters as delta
                    val delta = current.substring(sentToEngine.length)
                    proxy.sendType(Commit, 1, delta)
                }
                current != sentToEngine -> {
                    // Text changed (e.g., suggestion with different case, different word) —
                    // delete old composed text and send the new text in full
                    val oldCodePoints = countCodePoints(sentToEngine, 0, sentToEngine.length)
                    repeat(oldCodePoints) {
                        proxy.sendKey(KeyEvent.KEYCODE_DEL, 0, KeyEvent.ACTION_DOWN)
                    }
                    if (current.isNotEmpty()) {
                        proxy.sendType(Commit, newCursorPosition, current)
                    }
                }
                // else: text is same as sentToEngine — nothing to do
            }
        } else {
            // Direct commit (no composing) — send full text
            proxy.sendType(Commit, newCursorPosition, current)
        }

        // Reset delta tracking for next input.
        isComposing = false
        sentToEngine = ""
        return true
    }

    override fun sendKeyEvent(event: KeyEvent): Boolean {
        val keyCode = event.keyCode
        val action = event.action

        // Convert space key to text commit — some IMEs send space via sendKeyEvent
        // instead of commitText, and the engine may not handle KEYCODE_SPACE as text.
        if (keyCode == KeyEvent.KEYCODE_SPACE && action == KeyEvent.ACTION_DOWN) {
            proxy.sendType(Commit, 1, " ")
            return true
        }

        proxy.sendKey(keyCode, event.metaState, action)
        return true
    }

    override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean {
        val backspace = KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DEL)
        proxy.sendKey(backspace.keyCode, backspace.metaState, backspace.action)
        // reset all text states
        view?.setText("")
        editable.clear()
        sentToEngine = ""
        isComposing = false
        return super.deleteSurroundingText(beforeLength, afterLength)
    }

    override fun commitCorrection(correctionInfo: CorrectionInfo): Boolean {
        return super.commitCorrection(correctionInfo)
    }

    override fun commitCompletion(text: CompletionInfo): Boolean {
        return super.commitCompletion(text)
    }

    /** Count Unicode code points in a string between start and end. */
    private companion object {
        private fun countCodePoints(s: String, start: Int, end: Int): Int {
            var count = 0
            var i = start
            while (i < end) {
                val codePoint = s.codePointAt(i)
                i += Character.charCount(codePoint)
                count++
            }
            return count
        }
    }
}

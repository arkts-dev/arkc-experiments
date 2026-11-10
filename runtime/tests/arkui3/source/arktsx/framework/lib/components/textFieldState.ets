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
import {
    Rect,
    RectExt,
} from "arktsx.graphics"
import {
    rememberMutableState,
    MutableState,
    remember,
} from "arkui.incremental.runtime"
import {
    Span,
    Position,
} from "../layout"
import { endsWith, split } from "../utils/tools"
import {
    systemClipboard,
    Focusable,
    rememberFocusState
} from "../window"
import {
    CursorIndex
} from "./cursorIndex"

/**
 * Convenient method for creation TextFieldState in memo context.
 */
@memo
export function rememberTextFieldState(text?: string): TextFieldState {
    const textState = rememberMutableState(text)
    const focusable = rememberFocusState()
    const selection = rememberMutableState(Span.empty)
    const cursorIndex = rememberMutableState(new CursorIndex(0, false))
    return remember(() => new TextFieldState(textState, focusable, selection, cursorIndex))
}

/**
 * TextFieldState
 * Keeps state of a text field.
 * It contains an instance of Focusable for interaction with context menu.
 */
export class TextFieldState {
    private placeholders: int[] = []
    private glyphCount = 0
    private _internalTextChange = false
    private _text: MutableState<string | undefined>
    private readonly _focusable: Focusable
    private _selection: MutableState<Span>
    private _cursorIndex: MutableState<CursorIndex>

    constructor(
        _text: MutableState<string | undefined>,
        _focusable: Focusable,
        _selection: MutableState<Span>,
        _cursorIndex: MutableState<CursorIndex>
    ) {
        this._cursorIndex = _cursorIndex
        this._selection = _selection
        this._focusable = _focusable
        this._text = _text
        this.updatePlaceHolders()
    }

    private updatePlaceHolders() {
        this.placeholders = []
        this.glyphCount = 0

        if (this.text.length == 0) return

        const lines = split(this.text, "\n")
        let textLength = 0
        if (lines.length > 0) {
            for (let i = 0; i < lines.length; i++) {
                const lineLength = lines[i].length
                if (lineLength > 0) {
                    textLength += lineLength
                } else {
                    this.placeholders.push(textLength + this.placeholders.length)
                }
                if (i < lines.length - 1) {
                    textLength++
                }
            }
        }
        this.glyphCount = textLength + this.placeholders.length
        if (endsWith(this.text, "\n")) {
            this.glyphCount++
        }
    }

    public get text(): string {
        return this._text.value ?? ""
    }

    public set text(value: string) {
        this.setText(value, false)
    }

    private setText(value: string, internal: boolean = true) {
        this._internalTextChange = internal
        this._text.value = value
        this.updatePlaceHolders()
        this.checkAndSetCursorIndex(this.cursorIndex)
    }

    public get internalTextChange(): boolean {
        return this._internalTextChange
    }

    public get focusable(): Focusable {
        return this._focusable
    }

    public get cursorIndex(): CursorIndex {
        return this._cursorIndex.value
    }

    public get selection(): Span {
        return this._selection.value
    }

    public set selection(value: Span) {
        this._selection.value = value
    }

    /**
     * Cursor manipulation methods.
     * If lineStop argument is present and true, then stop cursor on the beginning or on the end of the current line.
     * If select is true then enable selection mode.
     */
    public moveToPreviousSymbol(lineStop: boolean, select: boolean): void { this.updateCursorIndex(this.previousSymbol(lineStop), select) }
    public moveToNextSymbol(lineStop: boolean, select: boolean): void { this.updateCursorIndex(this.nextSymbol(lineStop), select) }

    public moveToPreviousWord(lineStop: boolean, select: boolean): void { this.updateCursorIndex(this.previousWord(lineStop), select) }
    public moveToNextWord(lineStop: boolean, select: boolean): void { this.updateCursorIndex(this.nextWord(lineStop), select) }

    public moveToPreviousLine(select: boolean): void { this.updateCursorIndex(this.previousLine(), select) }
    public moveToNextLine(select: boolean): void { this.updateCursorIndex(this.nextLine(), select) }

    public moveToLineStart(select: boolean): void { this.updateCursorIndex(this.lineStart(), select) }
    public moveToLineEnd(select: boolean): void { this.updateCursorIndex(this.lineEnd(), select) }
    public moveToBeginning(select: boolean): void { this.updateCursorIndex(new CursorIndex(0, false), select) }
    public moveToLastLine(select: boolean): void { this.updateCursorIndex(this.lastLine(), select) }

    public moveToPosition(position: int): void { this.updateCursorIndex(new CursorIndex(this.toGlyphIndex(position), false), false) }

    // Implementations.
    private previousWord(lineStop: boolean): CursorIndex {
        let textIndex: int = this.textIndex
        const backward: boolean = !this.cursorIndex.forward
        if (backward && (textIndex > 0)) {
            textIndex--
        }

        // Skip spaces backward
        while (textIndex >= 0 && textIndex < this.text.length) {
            if (this.text[textIndex] != ' ' && this.text[textIndex] != '\t') break
            if (lineStop && textIndex >= 1 && this.text[textIndex - 1] == '\n') {
                return new CursorIndex(this.toGlyphIndex(textIndex), false)
            }
            textIndex--
        }

        // Skip word characters backward
        while (textIndex >= 0 && textIndex < this.text.length) {
            if (this.text[textIndex] == ' ' || this.text[textIndex] == '\t') break
            if (lineStop && textIndex >= 1 && this.text[textIndex - 1] == '\n') {
                return new CursorIndex(this.toGlyphIndex(textIndex), false)
            }
            textIndex--
        }

        return textIndex < this.text.length - 1 ? new CursorIndex(this.toGlyphIndex(textIndex + 1), false) :
            new CursorIndex(0, false)
    }

    /**
     * Find the start of the previous word without skipping preceding whitespace.
     * Used by Ctrl+Backspace to delete only the word, not the whitespace before it.
     */
    private previousWordStart(): CursorIndex {
        let textIndex: int = this.textIndex
        const backward: boolean = !this.cursorIndex.forward
        if (backward && (textIndex > 0)) {
            textIndex--
        }

        // Skip spaces/tabs right before cursor
        while (textIndex >= 0 && textIndex < this.text.length) {
            if (this.text[textIndex] != ' ' && this.text[textIndex] != '\t') break
            textIndex--
        }

        // Skip word characters
        while (textIndex >= 0 && textIndex < this.text.length) {
            if (this.text[textIndex] == ' ' || this.text[textIndex] == '\t' || this.text[textIndex] == '\n') break
            textIndex--
        }

        return textIndex < this.text.length - 1 ? new CursorIndex(this.toGlyphIndex(textIndex + 1), false) :
            new CursorIndex(0, false)
    }

    /**
     * Find the end of the next word without skipping trailing whitespace.
     * Used by Ctrl+Delete to delete only the word, not the whitespace after it.
     */
    private nextWordEnd(): CursorIndex {
        let textIndex = this.textIndex

        if (this.cursorIndex.forward && textIndex < this.text.length - 1) textIndex++

        // Skip spaces/tabs right after cursor
        while (textIndex < this.text.length) {
            if (this.text[textIndex] != ' ' && this.text[textIndex] != '\t') break
            textIndex++
        }

        // Skip word characters
        while (textIndex < this.text.length) {
            if (this.text[textIndex] == ' ' || this.text[textIndex] == '\t' || this.text[textIndex] == '\n') break
            textIndex++
        }

        return textIndex > 0 ? new CursorIndex(this.toGlyphIndex(textIndex - 1), true) :
            new CursorIndex(0, false)
    }

    private previousSymbol(lineStop: boolean): CursorIndex {
        let glyphIndex = this.cursorIndex.glyphIndex
        let forward = this.cursorIndex.forward
        if (forward) {
            return new CursorIndex(glyphIndex, false)
        } else {
            const textIndex = this.textIndex
            if (lineStop && textIndex > 0 && this.text[textIndex - 1] == '\n') {
                return new CursorIndex(glyphIndex, false)
            } else {
                return new CursorIndex(this.toGlyphIndex(Math.max(textIndex - 1, 0).toInt()), false)
            }
        }
    }

    private previousLine(): CursorIndex {
        let textIndex = Math.min(this.textIndex, Math.max(0, this.text.length - 1).toInt()).toInt()

        if (textIndex < this.text.length && this.text[textIndex] != '\n') {
            while (textIndex > 0 && this.text[textIndex - 1] != '\n') {
                textIndex--
            }
        }

        if (textIndex > 0 && textIndex < this.text.length) {
            textIndex--
            while (textIndex > 0 && this.text[textIndex - 1] != '\n') {
                textIndex--
            }

            return new CursorIndex(this.toGlyphIndex(textIndex), false)
        } else {
            return new CursorIndex(0, false)
        }
    }

    private lineStart(): CursorIndex {
        let textIndex = this.textIndex
        if (textIndex < this.text.length && this.text[textIndex] == '\n') {
            return this.cursorIndex
        } else {
            while (textIndex > 0 && this.text[textIndex - 1] != '\n') {
                textIndex--
            }
            return new CursorIndex(this.toGlyphIndex(textIndex), false)
        }
    }

    private nextWord(lineStop: boolean): CursorIndex {
        let textIndex = this.textIndex

        if (this.cursorIndex.forward && textIndex < this.text.length - 1) textIndex++

        if (lineStop && textIndex < this.text.length && this.text[textIndex] == '\n') {
            return new CursorIndex(this.toGlyphIndex(textIndex - 1), true)
        }

        // Skip spaces forward
        while (textIndex < this.text.length) {
            if (lineStop && this.text[textIndex] == '\n') {
                return new CursorIndex(this.toGlyphIndex(textIndex - 1), true)
            }
            if (this.text[textIndex] != ' ' && this.text[textIndex] != '\t') break
            textIndex++
        }

        // Skip word characters forward
        while (textIndex < this.text.length) {
            if (lineStop && this.text[textIndex] == '\n') {
                return new CursorIndex(this.toGlyphIndex(textIndex - 1), true)
            }
            if (this.text[textIndex] == ' ' || this.text[textIndex] == '\t') break
            textIndex++
        }

        return textIndex > 0 ? new CursorIndex(this.toGlyphIndex(textIndex - 1), true) :
            new CursorIndex(0, false)
    }

    private nextSymbol(lineStop: boolean): CursorIndex {
        let glyphIndex = this.cursorIndex.glyphIndex
        let forward = this.cursorIndex.forward
        if (forward) {
            const textIndex = this.textIndex
            if (lineStop && textIndex + 1 < this.text.length && this.text[textIndex + 1] == '\n') {
                return new CursorIndex(glyphIndex, true)
            } else {
                return new CursorIndex(this.toGlyphIndex(Math.min(textIndex + 1, this.text.length - 1).toInt()), true)
            }
        } else {
            return new CursorIndex(glyphIndex, !this.isPlaceholder(glyphIndex))
        }
    }

    private nextLine(): CursorIndex {
        let textIndex = this.textIndex
        if (textIndex < this.text.length && this.text[textIndex] != '\n') {
            while (textIndex + 1 < this.text.length && this.text[textIndex + 1] != '\n') {
                textIndex++
            }
        }

        if (textIndex + 1 < this.text.length && this.text[textIndex] == '\n') {
            return new CursorIndex(this.toGlyphIndex(textIndex + 1), false)
        } else if (textIndex + 1 < this.text.length && this.text[textIndex + 1] == '\n') {
            return new CursorIndex(this.toGlyphIndex(textIndex + 1) + 1, false)
        } else if (textIndex + 1 == this.text.length && this.text[textIndex] == '\n') { // Last new line
            return new CursorIndex(this.glyphCount - 2, false)
        } else if (textIndex + 2 < this.text.length) {
            return new CursorIndex(this.toGlyphIndex(textIndex + 2), false)
        } else {
            return this.cursorIndex
        }
    }

    private lineEnd(): CursorIndex {
        let textIndex = this.textIndex
        if (textIndex < this.text.length && this.text[textIndex] == '\n') {
            return this.cursorIndex
        } else {
            while (textIndex + 1 < this.text.length && this.text[textIndex + 1] != '\n') {
                textIndex++
            }
            const glyphIndex = this.toGlyphIndex(Math.min(textIndex, this.text.length).toInt())
            return new CursorIndex(glyphIndex, !this.isPlaceholder(glyphIndex))
        }
    }

    private lastLine(): CursorIndex {
        let textIndex = this.toTextIndex(this.glyphCount - 1)
        while (textIndex >= 0 && textIndex < this.text.length && this.text[textIndex - 1] != '\n') {
            textIndex--
        }

        return new CursorIndex(this.toGlyphIndex(textIndex), false)
    }

    resetSelection(): void {
        if (!this.selection.isEmpty()) {
            this.selection = Span.empty()
        }
    }

    selectAll(): void {
        if (this.text.length > 0 && (this.selection.from != 0 || this.selection.to != this.glyphCount)) {
            this.selection = Span.createWithLength(0, this.glyphCount)
        }
    }

    /**
     * Insert given symbols at current cursor position
     */
    insert(symbols: string, onValueChanged?: (value: string) => void): void {
        this.removeSelected(onValueChanged)

        if (symbols.length > 0) {
            const forward = this.cursorIndex.forward
            const textIndex = this.textIndex

            let newText = this.text
            const aboveNewLine = textIndex < this.text.length && this.text[textIndex] == "\n"
            const insertAtEnd = this.text.length == 0 || textIndex == this.text.length - 1

            if (textIndex == 0 && !forward) {
                newText = symbols + newText // Add to the beginning
            } else if (insertAtEnd && forward) {
                newText = newText + symbols // Add to the end
            } else {
                newText = forward ? // Insert in the middle
                    newText.substring(0, textIndex + 1) + symbols + newText.substring(textIndex + 1, newText.length) :
                    newText.substring(0, textIndex) + symbols + newText.substring(textIndex, newText.length)
            }

            if (newText != this.text) {
                this.setText(newText)
                onValueChanged?.(newText)
            }

            if (endsWith(symbols, '\n')) {
                let newIndex = this.toGlyphIndex(textIndex)
                newIndex += forward || this.isPlaceholder(newIndex) ? 2 : newIndex > 0 ? 1 : 0
                this.updateCursorIndex(new CursorIndex(newIndex, false), false)
            } else if (aboveNewLine && symbols.length == 1 && !forward) { // Insert to empty line
                this.updateCursorIndex(new CursorIndex(this.toGlyphIndex(textIndex), true), false)
            } else {
                const newIndex = this.toGlyphIndex(textIndex + symbols.length)
                const newForward = newIndex < this.glyphCount - 1 ? forward : true
                this.updateCursorIndex(new CursorIndex(Math.min(newIndex, this.glyphCount - 1).toInt(), newForward), false)
            }
        }
    }

    /**
     * Remove one symbol at cursor position.
     * If backspace is true - use backspace behavior otherwise use delete behavior
     */
    remove(backspace: boolean, onValueChanged?: (value: string) => void): void {
        const forward = this.cursorIndex.forward
        const textIndex = this.textIndex

        if (backspace && !this.removeSelected(onValueChanged) && textIndex >= 0) {
            let newText = forward ?
                this.text.substring(0, textIndex) + this.text.substring(textIndex + 1, this.text.length) :
                textIndex > 0 ? this.text.substring(0, textIndex - 1) + this.text.substring(textIndex, this.text.length) : this.text

            if (newText != this.text) {
                this.setText(newText)
                onValueChanged?.(newText)
                const newPosition = textIndex >= newText.length && newText.length > 0 && newText[newText.length - 1] == '\n'
                    ? new CursorIndex(this.glyphCount - 2, false)
                    : forward && textIndex < newText.length && newText[textIndex] == '\n'
                        ? new CursorIndex(this.toGlyphIndex(textIndex), false)
                        : new CursorIndex(this.toGlyphIndex(textIndex - 1), forward)

                this.updateCursorIndex(newPosition, false)
            }
        } else if (!backspace) {
            if (!this.removeSelected(onValueChanged) && textIndex < this.text.length) {
                let newText = forward ?
                    this.text.substring(0, textIndex + 1) + this.text.substring(textIndex + 2, this.text.length) :
                    this.text.substring(0, textIndex) + this.text.substring(textIndex + 1, this.text.length)

                if (newText != this.text) {
                    this.setText(newText)
                    onValueChanged?.(newText)
                    if (!forward && textIndex > 0 && newText[textIndex - 1] != '\n') {
                        this.updateCursorIndex(new CursorIndex(this.toGlyphIndex(textIndex - 1), true), false)
                    } else {
                        this.updateCursorIndex(new CursorIndex(this.toGlyphIndex(textIndex), forward), false)
                    }
                }
            }
        }
    }

    /**
     * Remove word before cursor (Ctrl+Backspace behavior).
     */
    removeWord(backspace: boolean, onValueChanged?: (value: string) => void): void {
        if (this.removeSelected(onValueChanged)) return
        const currentTextIndex = this.textIndex
        const target = backspace ? this.previousWordStart() : this.nextWordEnd()
        const targetTextIndex = this.toTextIndex(target.glyphIndex)
        const currentGlyphForward = this.cursorIndex.forward
        const currentGlyphIndex = this.cursorIndex.glyphIndex

        // Compute the actual text range to delete
        let from: int
        let to: int
        if (backspace) {
            const currentPos = currentGlyphForward ? currentGlyphIndex + 1 : currentGlyphIndex
            const targetPos = target.forward ? target.glyphIndex + 1 : target.glyphIndex
            from = this.toTextIndex(Math.min(currentPos, targetPos).toInt())
            to = this.toTextIndex(Math.max(currentPos, targetPos).toInt())
        } else {
            const currentPos = currentGlyphForward ? currentGlyphIndex + 1 : currentGlyphIndex
            const targetPos = target.forward ? target.glyphIndex + 1 : target.glyphIndex
            from = this.toTextIndex(Math.min(currentPos, targetPos).toInt())
            to = this.toTextIndex(Math.max(currentPos, targetPos).toInt())
        }

        if (from == to) return
        const newText = this.text.substring(0, from) + this.text.substring(to, this.text.length)
        if (newText != this.text) {
            this.setText(newText)
            onValueChanged?.(newText)
            this.updateCursorIndex(new CursorIndex(this.toGlyphIndex(from), false), false)
        }
    }

    /**
     * Remove selected text if any.
     */
    removeSelected(onValueChanged?: (value: string) => void): boolean {
        if (!this.selection.isEmpty()) {
            const from = this.toTextIndex(this.selection.from)
            const to = this.toTextIndex(this.selection.to)

            this.setText(this.text.substring(0, from) + this.text.substring(to, this.text.length))
            onValueChanged?.(this.text)

            this.updateCursorIndex(new CursorIndex(this.toGlyphIndex(Math.max(0, from - 1).toInt()), from > 0 && this.text.length > 0), false)
            this.resetSelection()
            return true
        } else {
            return false
        }
    }

    /**
     * @internal
     * Used in mobile implementation.
     */
    removeAtCursor(removedText: string, onValueChanged?: (value: string) => void): void {
        const removedLength = removedText.length
        if (removedLength > 0) {
            const forward = this.cursorIndex.forward
            const textIndex = this.textIndex
            if (removedLength > this.text.length) throw new Error("Composing text is longer than TextField text")

            const basePos = textIndex - removedLength
            const newText = forward ? this.text.substring(0, basePos + 1) + this.text.substring(textIndex + 1) :
                this.text.substring(0, basePos) + this.text.substring(textIndex, this.text.length)
            this.setText(newText)

            onValueChanged?.(this.text)
            this.updateCursorIndex(new CursorIndex(this.toGlyphIndex(basePos), forward), false)
        }
    }

    /**
     * Copy selected text to system Clipboard.
     */
    copySelected(onCopy?: (value: string) => void): void {
        if (!this.selection.isEmpty()) {
            const glyphIndex = this.cursorIndex.glyphIndex
            const forward = this.cursorIndex.forward

            const from = this.toTextIndex(this.selection.from)
            let to = this.toTextIndex(this.selection.to)
            if (glyphIndex == this.selection.to && forward) {
                to++
            }

            const selectedText = this.text.substring(from, to)
            systemClipboard().setText(selectedText)

            onCopy?.(selectedText)
        }
    }

    /**
     * Paste text from system clipboard to current cursor position.
     */
    pasteAtCursor(multiline: boolean, onValueChanged?: (value: string) => void, onPaste?: (value: string) => void): void {
        if (!this.selection.isEmpty()) {
            this.removeSelected(onValueChanged)
        }
        systemClipboard().getText()
            .then(newText => {
                if (!multiline) newText = newText.replaceAll("\n", " ")
                onPaste?.(newText)
                this.insert(newText, onValueChanged)
            })
            .catch((reason: Error) => { console.error(`TextFieldState: paste failed — ${reason}`) })
    }

    /**
     * @internal
     */
    handleClick(clickPosition: CursorIndex, selectionMode: boolean): void {
        let symbolIndex = clickPosition.glyphIndex
        let forward = clickPosition.forward
        let doSetPosition = false

        if (selectionMode) {
            if (!this.selection.isEmpty()) {
                if (forward && symbolIndex >= this.selection.from) {
                    doSetPosition = true
                } else if (!forward && (symbolIndex < this.selection.from || this.selection.length == 1)) {
                    doSetPosition = true
                }
            } else {
                doSetPosition = true
            }
        } else {
            doSetPosition = true
        }

        if (doSetPosition) {
            const textIndex = this.toTextIndex(symbolIndex)
            if (textIndex >= this.text.length || this.text[textIndex] == "\n") { // Clicked on empty line.
                forward = false
                if (textIndex >= this.text.length) {
                    symbolIndex = this.toGlyphIndex(Math.max(0, this.text.length - 1).toInt())
                }
            }
            this.updateCursorIndex(new CursorIndex(symbolIndex, forward), selectionMode)
        }
    }

    selectWordAtCursor(): boolean {
        return this.selectWordAtGlyph(this.cursorIndex.glyphIndex)
    }

    selectWordAtGlyph(glyphIndex: int): boolean {
        if (glyphIndex >= 0 && glyphIndex < this.glyphCount) {
            const textIndex = this.toTextIndex(glyphIndex)

            if (this.isWhitespace(textIndex)) return false

            let startIndex = textIndex, endIndex = textIndex
            while (startIndex > 0 && !this.isWhitespace(startIndex - 1)) startIndex--
            while (endIndex < this.text.length && !this.isWhitespace(endIndex)) endIndex++

            this.selection = Span.createWithSpan(this.toGlyphIndex(startIndex), this.toGlyphIndex(endIndex))
            this.checkAndSetCursorIndex(new CursorIndex(glyphIndex, false))
            return true
        } else {
            return false
        }
    }

    private isWhitespace(index: int): boolean {
        const symbol = this.text[index]
        return symbol == ' ' || symbol == '\n' || symbol == '\t'
    }

    private updateCursorIndex(newIndex: CursorIndex, select: boolean): void {
        let modifyPosition = false
        if (!this.cursorIndex.equals(newIndex) && this.text.length > 0) {
            if (select) {
                const glyphIndex = this.cursorIndex.glyphIndex
                const forward = this.cursorIndex.forward
                const newGlyphIndex = newIndex.glyphIndex
                const newForward = newIndex.forward

                if (this.selection.isEmpty()) { // Start selection
                    const from = forward ? glyphIndex + 1 : glyphIndex
                    const to = newForward ? newGlyphIndex + 1 : newGlyphIndex
                    this.selection = Span.createWithSpan(Math.min(from, to).toInt(), Math.max(from, to).toInt())
                } else { // update selection
                    if (newGlyphIndex == glyphIndex && newForward != forward) {
                        if (forward && !newForward && glyphIndex >= this.selection.from) {
                            this.selection = Span.createWithSpan(this.selection.from, glyphIndex)
                            if (!this.selection.isEmpty()) {
                                newIndex = new CursorIndex(Math.max(glyphIndex - 1, 0).toInt(), true)
                            }
                        } else if (!forward && newForward) {
                            if (glyphIndex == this.selection.from && glyphIndex < this.selection.to) {
                                this.selection = Span.createWithSpan(glyphIndex + 1, this.selection.to)
                                if (!this.selection.isEmpty()) {
                                    newIndex = new CursorIndex(glyphIndex + 1, false)
                                }
                            } else if (glyphIndex > this.selection.from && glyphIndex == this.selection.to) {
                                this.selection = Span.createWithSpan(this.selection.from, glyphIndex + 1)
                            }
                        }
                    } else if (newGlyphIndex > glyphIndex) {
                        if (newGlyphIndex >= this.selection.to) {
                            this.selection = glyphIndex == this.selection.to - (forward ? 1 : 0) ?
                                Span.createWithSpan(this.selection.from, newGlyphIndex + (newForward ? 1 : 0)) :
                                Span.createWithSpan(this.selection.to, newGlyphIndex + (newForward ? 1 : 0))
                        } else {
                            this.selection = newGlyphIndex == this.selection.to - 1 && newForward ?
                                Span.empty() :
                                Span.createWithSpan(newGlyphIndex + (newForward ? 1 : 0), this.selection.to)
                        }
                    } else if (newGlyphIndex < glyphIndex) {
                        if (newGlyphIndex >= this.selection.from) {
                            this.selection = Span.createWithSpan(this.selection.from, newGlyphIndex + (newForward ? 1 : 0))
                        } else {
                            this.selection = glyphIndex == this.selection.from && forward == newForward ?
                                Span.createWithSpan(newGlyphIndex, this.selection.to) :
                                Span.createWithSpan(newGlyphIndex, this.selection.from)
                        }
                    }
                }
            } else {
                this.resetSelection()
            }

            modifyPosition = true
        }
        else if (!select && !this.selection.isEmpty()) {
            this.resetSelection()
            modifyPosition = true
        }

        // Check and modify cursor position if needed
        if (modifyPosition) {
            this.checkAndSetCursorIndex(newIndex)
        }
    }

    public checkAndSetCursorIndex(cursorIndex: CursorIndex): void {
        let glyphIndex = cursorIndex.glyphIndex
        let forward = cursorIndex.forward
        if (glyphIndex >= 0) {
            if (glyphIndex >= this.glyphCount) {
                cursorIndex = new CursorIndex(Math.max(0, this.glyphCount - 1).toInt(), this.glyphCount - 1 > 0)
            } else if (forward && this.isPlaceholder(glyphIndex) && glyphIndex + 2 < this.glyphCount) {
                cursorIndex = new CursorIndex(glyphIndex + 2, false)
            }
        } else {
            cursorIndex = new CursorIndex(0, false) // Old: cursorIndex = new CursorIndex(glyphIndex, true)
        }

        if (!this.cursorIndex.equals(cursorIndex)) {
            this._cursorIndex.value = cursorIndex
        }
    }

    private toGlyphIndex(textIndex: int): int {
        for (const phi of this.placeholders) {
            if (textIndex <= phi) break
            textIndex++
        }
        return textIndex
    }

    private get textIndex(): int {
        return this.toTextIndex(this.cursorIndex.glyphIndex)
    }

    private toTextIndex(glyphIndex: int): int {
        let offset = 0
        while (offset < this.placeholders.length) {
            if (glyphIndex < this.placeholders[offset]) {
                return glyphIndex - offset
            } else if (glyphIndex == this.placeholders[offset] || glyphIndex - 1 == this.placeholders[offset]) {
                return this.placeholders[offset] - offset
            }
            offset++
        }
        return glyphIndex - offset
    }

    private isPlaceholder(glyphIndex: int): boolean {
        return this.placeholders.find(v => v == glyphIndex) !== undefined
    }
}

export class DragDelta {
    static readonly Zero: DragDelta = new DragDelta(0, 0)
    public readonly dx: number
    public readonly dy: number

    constructor(dx: number, dy: number) {
        this.dx = dx
        this.dy = dy
    }

    equals(other: DragDelta): boolean {
        return this.dx == other.dx && this.dy == other.dy
    }

    toString(): string {
        return "DragOffset: [dx = " + this.dx + ", dy = " + this.dy + " ]"
    }
}

export class GeometryController {
    public cursorBounds: Rect = Rect.empty()
    private _wrapperBounds: Rect = Rect.empty()
    public pagination: boolean = false
    public textPosition: Position = Position.Zero

    private doUpdateTextPosition: boolean = false
    private _cursorIndex: CursorIndex = new CursorIndex(0, false)

    private doApplyDragDelta: boolean = false
    private _dragDelta: DragDelta = DragDelta.Zero
    private lastDragPosition: Position = Position.Zero
    private currentDragPosition: Position = Position.Zero

    get cursorIndex(): CursorIndex {
        return this._cursorIndex
    }

    set cursorIndex(value: CursorIndex) {
        this._cursorIndex = value
        this.doUpdateTextPosition = true
    }

    get wrapperBounds(): Rect {
        return this._wrapperBounds
    }

    set wrapperBounds(value: Rect) {
        if (!RectExt.equals(this._wrapperBounds, value)) {
            this._wrapperBounds = value
            this.doUpdateTextPosition = true
        }
    }

    get dragDelta(): DragDelta {
        return this._dragDelta
    }

    set dragDelta(value: DragDelta) {
        this._dragDelta = value
        this.doApplyDragDelta = true
    }

    setDragPosition(dragStart: Position, dragCurrent: Position): void {
        this.lastDragPosition = dragStart.equals(dragCurrent) ? dragStart : this.currentDragPosition
        this.currentDragPosition = dragCurrent
        this.dragDelta = new DragDelta(dragCurrent.x - this.lastDragPosition.x, dragCurrent.y - this.lastDragPosition.y)
    }

    applyDragDelta(pos: Position, width: float, height: float): Position {
        if (this.doApplyDragDelta) {
            this.doApplyDragDelta = false
            const x: float = Math.max(Math.min(pos.x + this.dragDelta.dx, 0), -width).toFloat()
            const y: float = Math.max(Math.min(pos.y + this.dragDelta.dy, 0), -height).toFloat()
            return new Position(x, y)
        } else {
            return pos
        }
    }

    updateCursorPosition(x: float, y: float): void {
        this.cursorBounds = RectExt.makeXYWH(x, y, this.cursorWidth, this.cursorHeight)
    }

    get cursorWidth(): float {
        return this.cursorBounds.right - this.cursorBounds.left
    }
    set cursorWidth(value: float) {
        this.cursorBounds = RectExt.makeXYWH(this.cursorBounds.left, this.cursorBounds.top, value, this.cursorHeight)
    }

    get cursorHeight(): float {
        return this.cursorBounds.bottom - this.cursorBounds.top
    }
    set cursorHeight(value: float) {
        this.cursorBounds = RectExt.makeXYWH(this.cursorBounds.left, this.cursorBounds.top, this.cursorWidth, value)
    }

    updateTextPosition(textWidth: float, keepPosition: boolean = false): void {
        if (this.doUpdateTextPosition) {
            this.doUpdateTextPosition = false

            // Update X
            const cursorX: float = this.cursorBounds.left
            const width: float = this.wrapperBounds.right - this.wrapperBounds.left
            let x: float = this.textPosition.x

            let deltaX: float = Math.min(0, width - (cursorX + this.cursorWidth)).toFloat()
            if (deltaX < x) {
                if (this.pagination) {
                    let newOffset: float = (Math.max(width - textWidth, x - width).toFloat()) - this.cursorWidth
                    x = newOffset
                } else {
                    x = deltaX
                }
            } else if (keepPosition && deltaX > x) {
                x = deltaX
            } else if (x < 0 && -x > cursorX) {
                if (this.pagination) {
                    let newOffset: float = Math.min(0, x + width).toFloat()
                    x = newOffset
                } else {
                    x = -cursorX
                }
            }

            // Clamp to valid scroll range so stale offsets from old text don't persist
            if (width > 0) {
                const maxScrollX: float = Math.max(0, textWidth - width).toFloat()
                x = Math.max(-maxScrollX, Math.min(0, x)).toFloat()
            }

            // Update Y
            const cursorY: float = this.cursorBounds.top
            const height: float = this.wrapperBounds.bottom - this.wrapperBounds.top
            let y: float = this.textPosition.y

            if (height > 0) {
                const cursorBottom: float = cursorY + this.cursorHeight
                let deltaY: float = Math.min(0, height - cursorBottom).toFloat()
                if (deltaY < y || keepPosition && deltaY > y) {
                    y = deltaY
                } else if (y < 0 && -y > cursorY) {
                    y = -cursorY
                }
            }

            this.textPosition = new Position(x, y)
        }
    }
}


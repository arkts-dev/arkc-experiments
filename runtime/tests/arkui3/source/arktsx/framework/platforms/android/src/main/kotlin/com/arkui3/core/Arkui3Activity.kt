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

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.ActionMode
import android.view.Menu
import android.view.MenuItem
import android.view.MotionEvent
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeProvider
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import com.google.androidgamesdk.GameActivity

open class Arkui3Activity : GameActivity() {
    companion object {
        init {
            System.loadLibrary("Arkui3Activity")
        }

        private const val META_APP_PERMISSIONS = "arkui3.app.permissions"

        /**
         * Map an arkui3.app.permissions token to the runtime permissions it
         * needs. Tokens: "camera", "microphone", "location" (NFC is an
         * install-time permission and needs no runtime request).
         */
        private fun permissionsForToken(token: String): List<String> = when (token) {
            "camera" -> listOf(Manifest.permission.CAMERA)
            "microphone", "mic" -> listOf(Manifest.permission.RECORD_AUDIO)
            // Both grades must be requested together to obtain
            // ACCESS_FINE_LOCATION on Android 12+.
            "location" -> listOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            )
            else -> emptyList() // unknown token: ignore, never demand
        }
    }

    protected lateinit var inputView: InputView
    private var canvasView: SurfaceView? = null
    // No longer wrap SurfaceView in FrameLayout — that breaks touch delivery.
    // Instead, we set the a11y delegate directly on the SurfaceView but
    // mark it as IMPORTANT_FOR_ACCESSIBILITY so TalkBack uses the provider.
    private var surfaceCanvas: Canvas? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestMissingPermissions()
        DeviceBridge.onActivityCreated(this)
        WebViewBridge.onActivityCreated(this)

        // Edge-to-edge: allow content to render behind display cutouts (camera
        // punch-hole, notch). The ArkTS layer provides its own safe-area padding.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }

        // Create the SurfaceView for native rendering (touch, surfaces).
        // JNI accesses this field by name+type, so it must stay as SurfaceView.
        canvasView = SurfaceView(this).also {
            it.holder.setType(SurfaceHolder.SURFACE_TYPE_HARDWARE)
            it.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
            // Set accessibility delegate directly on SurfaceView.
            it.accessibilityDelegate = object : View.AccessibilityDelegate() {
                override fun getAccessibilityNodeProvider(host: View): AccessibilityNodeProvider {
                    return Arkui3AccessibilityProvider(host)
                }
            }
        }
        addContentView(canvasView, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT
        ))

        // Create minimal-height EditText overlay for IME communication.
        // 1px height prevents it from intercepting touch events on the game surface.
        inputView = InputView(this)
        val layout = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, 1
        )
        addContentView(inputView, layout)

        @Suppress("DEPRECATION")
        window.setSoftInputMode(
            WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN
                    or WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
        )
    }

    /**
     * Runtime permissions this app asked for, from the activity's merged
     * manifest meta-data:
     *
     *   <meta-data android:name="arkui3.app.permissions"
     *              android:value="camera,microphone,location" />
     *
     * The framework never demands a permission the app did not declare — an
     * app that uses no device feature gets no prompt at all. The manifest
     * still needs the matching <uses-permission> entries; this only drives
     * the runtime request.
     */
    private fun requiredPermissions(): List<String> {
        val declared = try {
            val info = packageManager.getActivityInfo(componentName, PackageManager.GET_META_DATA)
            info.metaData?.getString(META_APP_PERMISSIONS) ?: ""
        } catch (e: PackageManager.NameNotFoundException) {
            ""
        }
        return declared.split(',')
            .map { it.trim().lowercase() }
            .flatMap { permissionsForToken(it) }
    }

    private fun requestMissingPermissions() {
        val required = requiredPermissions()
        if (required.isEmpty()) return
        val needRequest = required.any { perm ->
            checkSelfPermission(perm) != PackageManager.PERMISSION_GRANTED
        }
        if (needRequest) {
            requestPermissions(required.toTypedArray(), 0)
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)

        if (hasFocus) {
            hideSystemUi()
        }
    }

    private fun hideSystemUi() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.let { controller ->
                controller.hide(WindowInsets.Type.systemBars())
                controller.systemBarsBehavior =
                    WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility =
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                View.SYSTEM_UI_FLAG_FULLSCREEN
        }
    }

    // --- Keyboard ---

    fun keyboard(show: Boolean) {
        // Must run on UI thread — called from native render thread via JNI
        runOnUiThread {
            val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
            if (show) {
                inputView.requestFocus()
                imm.showSoftInput(inputView, 0)
            } else {
                imm.hideSoftInputFromWindow(inputView.windowToken, 0)
            }
        }
    }

    fun commitInput() {
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
        imm.restartInput(inputView)
    }

    fun resetInput() {
        inputView.setText("")
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
        imm.restartInput(inputView)
    }

    fun lockOrientation(lock: Boolean) {
        runOnUiThread {
            requestedOrientation = if (lock) {
                ActivityInfo.SCREEN_ORIENTATION_LOCKED
            } else {
                ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            }
        }
    }

    // --- Clipboard ---

    fun readClipboard(): String {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        return if (cm != null && cm.hasPrimaryClip()) {
            val clip = cm.primaryClip
            if (clip != null && clip.itemCount > 0) {
                clip.getItemAt(0).text?.toString() ?: ""
            } else ""
        } else ""
    }

    fun writeClipboard(text: String) {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        if (cm != null) {
            val clip = ClipData.newPlainText("text", text)
            cm.setPrimaryClip(clip)
        }
    }

    // --- Accessibility ---

    /**
     * Send an accessibility event to the Android accessibility framework (TalkBack).
     *
     * Called from native code (JNI) via the Engine's AccessibilityEventCallback.
     * Events are dispatched on the SurfaceView (canvasView) which hosts the
     * rendered content.
     *
     * Common event types:
     *   TYPE_WINDOW_CONTENT_CHANGED (0x800) — triggers TalkBack to re-query the tree
     *   TYPE_VIEW_CLICKED             (0x1)   — confirms a click action
     *   TYPE_VIEW_FOCUSED             (0x8)   — notifies focus change
     *   TYPE_ANNOUNCEMENT           (0x4000) — speaks a message without moving focus
     */
    fun sendAccessibilityEvent(eventType: Int) {
        val host = canvasView
        android.util.Log.i("KOALA", "Java sendAccessibilityEvent: eventType=$eventType (0x${eventType.toString(16)})")
        host?.post {
            host.sendAccessibilityEvent(eventType)
        }
    }

    // --- Canvas ---

    fun begin(): Canvas? {
        val view = canvasView ?: return null
        surfaceCanvas = view.holder.lockHardwareCanvas()
        return surfaceCanvas
    }

    fun end() {
        val view = canvasView
        val canvas = surfaceCanvas
        if (view != null && canvas != null) {
            view.holder.unlockCanvasAndPost(canvas)
            surfaceCanvas = null
        }
    }

    // --- InputView ---

    /**
     * Invisible EditText overlay for IME (soft keyboard) communication.
     * Acts as a bridge between Android's InputConnection system and
     * the native InputProxy JNI layer.
     */
    class InputView(context: Context) : EditText(context) {
        init {
            customSelectionActionModeCallback = object : ActionMode.Callback {
                override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean = false
                override fun onPrepareActionMode(mode: ActionMode, menu: Menu): Boolean = false
                override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean = false
                override fun onDestroyActionMode(mode: ActionMode) {}
            }
            showSoftInputOnFocus = false
            movementMethod = null
            isCursorVisible = false
            setBackgroundColor(Color.TRANSPARENT)
            setTextColor(Color.TRANSPARENT)
            isClickable = false
            isFocusable = true
            isFocusableInTouchMode = true
        }

        override fun onTouchEvent(event: MotionEvent): Boolean = false

        override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection {
            // Call super to populate outAttrs with IME options (input type, hints, etc.)
            super.onCreateInputConnection(outAttrs)
            return NativeInputConnection(this)
        }

        override fun onCheckIsTextEditor(): Boolean = true
    }
}

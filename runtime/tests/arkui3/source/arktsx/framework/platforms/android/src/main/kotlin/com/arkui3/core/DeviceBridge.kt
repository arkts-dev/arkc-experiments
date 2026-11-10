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
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.Ndef
import android.os.Bundle
import android.os.Handler
import android.os.Looper

/**
 * Java-side bridge for the @arktsx/device native module (location + NFC
 * reader mode + sensors).
 *
 * The native module drives everything through the @JvmStatic entry points,
 * passing the Activity (a Context) it received via ForeignContext. Events
 * flow back through [nativeOnLocation]/[nativeOnTag]/[nativeOnSensor], which
 * the native side binds with RegisterNatives before starting any stream — so
 * this class must not load the native library itself.
 *
 * Permission notes: ACCESS_FINE/COARSE_LOCATION are runtime permissions the
 * embedding app must request (the shell does not prompt on its behalf);
 * android.permission.NFC is install-time only. Motion and environment
 * sensors need no permission at all.
 */
object DeviceBridge {

    @Volatile
    var currentActivity: Activity? = null
        private set

    /** Called from [Arkui3Activity.onCreate]; purely a field update, no native code. */
    fun onActivityCreated(activity: Activity) {
        currentActivity = activity
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    // ---- Device info --------------------------------------------------------

    /**
     * Canonical foldable indicator: the hinge-angle sensor feature
     * (PackageManager.FEATURE_SENSOR_HINGE_ANGLE, API 30+). Advertising it
     * means the device has a physical hinge — exactly what isFoldable asks.
     */
    @JvmStatic
    fun isFoldable(context: Context): Boolean =
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_HINGE_ANGLE)

    // ---- Location ---------------------------------------------------------

    private var locationManager: LocationManager? = null
    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            nativeOnLocation(
                location.latitude, location.longitude, location.altitude,
                location.accuracy.toDouble(), location.speed.toDouble(),
                location.bearing.toDouble(), location.time,
            )
        }
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    }

    @JvmStatic
    fun isLocationEnabled(context: Context): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            ?: return false
        return lm.isLocationEnabled
    }

    @JvmStatic
    fun checkLocationPermission(context: Context): Int {
        if (context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        ) return 2
        if (context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        ) return 1
        return 0
    }

    @JvmStatic
    fun startLocationUpdates(context: Context, intervalSec: Int, useScene: Int): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            ?: return false.also { android.util.Log.w("DeviceBridge", "startLocationUpdates: no LocationManager service") }
        if (checkLocationPermission(context) == 0) return false.also { android.util.Log.w("DeviceBridge", "startLocationUpdates: permission not granted") }
        stopLocationUpdates()
        var registered = false
        val minTimeMs = intervalSec * 1000L
        // Scene → provider set: the power/accuracy hint from the facade.
        // Daily-life and transport want coarse, low-power positions (network
        // + passive — no GNSS radio wake); navigation and sport want full
        // accuracy (GNSS, plus network for a fast first fix while GNSS warms
        // up). Registering all three for every scene would pin full-rate GNSS
        // polling even for daily-life requests.
        val providers = when (useScene) {
            1 -> listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER) // navigation
            2 -> listOf(LocationManager.GPS_PROVIDER) // sport
            3 -> listOf(LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER) // transport
            else -> listOf(LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER) // daily life
        }
        try {
            for (provider in providers) {
                if (!lm.allProviders.contains(provider)) continue
                lm.requestLocationUpdates(
                    provider, minTimeMs, 0f, locationListener, mainHandler.looper,
                )
                registered = true
                // Seed the stream with the last known fix (the pattern the
                // Android docs recommend for a fast first position): on a
                // GPS-only device without a network provider, a cold start
                // can take minutes indoors. Real fixes replace the seed as
                // soon as they arrive.
                try {
                    lm.getLastKnownLocation(provider)?.let { locationListener.onLocationChanged(it) }
                } catch (_: SecurityException) {
                }
            }
        } catch (e: SecurityException) {
            android.util.Log.w("DeviceBridge", "startLocationUpdates: SecurityException", e)
            return false
        } catch (e: IllegalArgumentException) {
            android.util.Log.w("DeviceBridge", "startLocationUpdates: bad argument for a provider", e)
            return registered
        }
        if (!registered) {
            android.util.Log.w("DeviceBridge", "startLocationUpdates: no usable provider, allProviders=${lm.allProviders}")
        }
        if (registered) locationManager = lm
        return registered
    }

    @JvmStatic
    fun stopLocationUpdates() {
        val lm = locationManager ?: return
        try {
            lm.removeUpdates(locationListener)
        } catch (_: Exception) {
        }
        locationManager = null
    }

    // ---- NFC reader mode --------------------------------------------------

    private var nfcAdapter: NfcAdapter? = null

    @JvmStatic
    fun isNfcSupported(context: Context): Boolean =
        try {
            NfcAdapter.getDefaultAdapter(context) != null
        } catch (_: Exception) {
            false
        }

    @JvmStatic
    fun isNfcEnabled(context: Context): Boolean =
        try {
            NfcAdapter.getDefaultAdapter(context)?.isEnabled == true
        } catch (_: Exception) {
            false
        }

    private val readerCallback = object : NfcAdapter.ReaderCallback {
        override fun onTagDiscovered(tag: Tag) {
            val technologies = tag.techList.joinToString(",")
            val id = tag.id.joinToString("") { String.format("%02X", it) }
            var ndefText = ""
            val hasNdef = try {
                val ndef = Ndef.get(tag)
                if (ndef != null) {
                    ndef.connect()
                    val message: NdefMessage? = ndef.cachedNdefMessage
                    ndef.close()
                    ndefText = message?.records?.firstNotNullOfOrNull(::textFromRecord) ?: ""
                    true
                } else {
                    false
                }
            } catch (_: Exception) {
                false
            }
            nativeOnTag(technologies, id, if (hasNdef) 1 else 0, ndefText)
        }
    }

    /** Best-effort plain-text extraction from an NDEF record (RTD_TEXT or URI). */
    private fun textFromRecord(record: NdefRecord): String? = try {
        if (record.tnf == NdefRecord.TNF_WELL_KNOWN &&
            record.type contentEquals NdefRecord.RTD_TEXT
        ) {
            val payload = record.payload
            if (payload.isEmpty()) null
            else {
                // Status byte: bit 7 = UTF-16, bits 5..0 = language code length.
                val langLength = payload[0].toInt() and 0x3F
                if (payload.size > 1 + langLength) {
                    String(payload, 1 + langLength, payload.size - 1 - langLength, Charsets.UTF_8)
                } else null
            }
        } else if (record.tnf == NdefRecord.TNF_WELL_KNOWN &&
            record.type contentEquals NdefRecord.RTD_URI
        ) {
            val payload = record.payload
            if (payload.size < 2) null
            else {
            // Prefix table per NDEF URI Record Type Definition.
            val prefixes = arrayOf(
                "", "http://www.", "https://www.", "http://", "https://",
                "tel:", "mailto:", "ftp://anonymous:anonymous@", "ftp://ftp.",
                "ftps://", "sftp://", "smb://", "nfs://", "ftp://",
                "dav://", "news:", "telnet://", "imap:", "rtsp://", "urn:",
                "sip:", "sips:", "tftp:", "btspp://", "btl2cap://", "btgoep://",
                "tcpobex://", "irdaobex://", "file://", "urn:epc:id:",
                "urn:epc:tag:", "urn:epc:pat:", "urn:epc:raw:", "urn:epc:",
                "urn:nfc:",
            )
            val idx = payload[0].toInt() and 0xFF
            val prefix = if (idx < prefixes.size) prefixes[idx] else ""
            prefix + String(payload, 1, payload.size - 1, Charsets.UTF_8)
            }
        } else {
            null
        }
    } catch (_: Exception) {
        null
    }

    @JvmStatic
    fun startTagReading(context: Context): Boolean {
        val activity = currentActivity ?: return false
        val adapter = try {
            NfcAdapter.getDefaultAdapter(context)
        } catch (_: Exception) {
            null
        } ?: return false
        if (!adapter.isEnabled) return false
        return try {
            adapter.enableReaderMode(
                activity, readerCallback,
                NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or
                    NfcAdapter.FLAG_READER_NFC_F or NfcAdapter.FLAG_READER_NFC_V or
                    NfcAdapter.FLAG_READER_NFC_BARCODE,
                null,
            )
            nfcAdapter = adapter
            true
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun stopTagReading() {
        val adapter = nfcAdapter ?: return
        val activity = currentActivity
        if (activity != null) {
            try {
                adapter.disableReaderMode(activity)
            } catch (_: Exception) {
            }
        }
        nfcAdapter = null
    }

    // ---- Sensors ------------------------------------------------------------
    // Type codes crossing this boundary are OURS (SensorType in the module's
    // lib/sensors.ets / SensorTypeId in Sensor.cc); Android TYPE_* codes only
    // surface informationally through getSensorPlatformType. The mapping is
    // declared here, next to the SensorManager calls that need it.

    private const val SENSOR_TYPE_ACCELEROMETER = 1
    private const val SENSOR_TYPE_GYROSCOPE = 2
    private const val SENSOR_TYPE_MAGNETIC_FIELD = 3
    private const val SENSOR_TYPE_ORIENTATION = 4
    private const val SENSOR_TYPE_AMBIENT_LIGHT = 5
    private const val SENSOR_TYPE_PROXIMITY = 6
    private const val SENSOR_TYPE_PRESSURE = 7
    private const val SENSOR_TYPE_GRAVITY = 8
    private const val SENSOR_TYPE_LINEAR_ACCELERATION = 9
    private const val SENSOR_TYPE_ROTATION_VECTOR = 10
    private const val SENSOR_TYPE_GAME_ROTATION_VECTOR = 11
    private const val SENSOR_TYPE_PEDOMETER = 12

    @Suppress("DEPRECATION") // TYPE_ORIENTATION: still the platform's code
    private val oursToAndroid = mapOf(
        SENSOR_TYPE_ACCELEROMETER to Sensor.TYPE_ACCELEROMETER,
        SENSOR_TYPE_GYROSCOPE to Sensor.TYPE_GYROSCOPE,
        SENSOR_TYPE_MAGNETIC_FIELD to Sensor.TYPE_MAGNETIC_FIELD,
        SENSOR_TYPE_ORIENTATION to Sensor.TYPE_ORIENTATION,
        SENSOR_TYPE_AMBIENT_LIGHT to Sensor.TYPE_LIGHT,
        SENSOR_TYPE_PROXIMITY to Sensor.TYPE_PROXIMITY,
        SENSOR_TYPE_PRESSURE to Sensor.TYPE_PRESSURE,
        SENSOR_TYPE_GRAVITY to Sensor.TYPE_GRAVITY,
        SENSOR_TYPE_LINEAR_ACCELERATION to Sensor.TYPE_LINEAR_ACCELERATION,
        SENSOR_TYPE_ROTATION_VECTOR to Sensor.TYPE_ROTATION_VECTOR,
        SENSOR_TYPE_GAME_ROTATION_VECTOR to Sensor.TYPE_GAME_ROTATION_VECTOR,
        SENSOR_TYPE_PEDOMETER to Sensor.TYPE_STEP_COUNTER,
    )
    private val androidToOurs = oursToAndroid.entries.associate { (ours, android) -> android to ours }

    private var sensorManager: SensorManager? = null

    /** Discovery snapshot: sensors are not hot-pluggable, so cache the list. */
    private var sensorList: List<Sensor>? = null

    /** ourType -> the exact Sensor object currently registered. */
    private val activeSensors = mutableMapOf<Int, Sensor>()

    private fun sensors(context: Context): List<Sensor> {
        sensorList?.let { return it }
        val sm = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            ?: return emptyList()
        val list = try {
            sm.getSensorList(Sensor.TYPE_ALL)
        } catch (_: Exception) {
            emptyList()
        }
        sensorManager = sm
        sensorList = list
        return list
    }

    private fun sensorByOurType(context: Context, ourType: Int): Sensor? {
        val androidType = oursToAndroid[ourType] ?: return null
        return sensors(context).firstOrNull { it.type == androidType }
    }

    @JvmStatic
    fun getSensorCount(context: Context): Int = sensors(context).size

    @JvmStatic
    fun getSensorName(context: Context, index: Int): String =
        sensors(context).getOrNull(index)?.name ?: ""

    /** Our type code; 255 = present but not subscribable (OTHER). */
    @JvmStatic
    fun getSensorType(context: Context, index: Int): Int =
        sensors(context).getOrNull(index)?.let { androidToOurs[it.type] ?: 255 } ?: 255

    /** Raw Android TYPE_* code, informational. */
    @JvmStatic
    fun getSensorPlatformType(context: Context, index: Int): Int =
        sensors(context).getOrNull(index)?.type ?: 0

    @JvmStatic
    fun getSensorVendor(context: Context, index: Int): String =
        sensors(context).getOrNull(index)?.vendor ?: ""

    @JvmStatic
    fun getSensorResolution(context: Context, index: Int): Double =
        sensors(context).getOrNull(index)?.resolution?.toDouble() ?: 0.0

    /** Slowest supported rate in Hz; 0 when unknown (sensor.maxDelay == 0). */
    @JvmStatic
    fun getSensorMinRateHz(context: Context, index: Int): Double {
        val sensor = sensors(context).getOrNull(index) ?: return 0.0
        return if (sensor.maxDelay > 0) 1e6 / sensor.maxDelay else 0.0
    }

    /** Fastest supported rate in Hz; 0 when unknown (sensor.minDelay == 0). */
    @JvmStatic
    fun getSensorMaxRateHz(context: Context, index: Int): Double {
        val sensor = sensors(context).getOrNull(index) ?: return 0.0
        return if (sensor.minDelay > 0) 1e6 / sensor.minDelay else 0.0
    }

    @JvmStatic
    fun isSensorAvailable(context: Context, ourType: Int): Boolean =
        sensorByOurType(context, ourType) != null

    private val sensorListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            val ourType = androidToOurs[event.sensor.type] ?: return
            val values = DoubleArray(event.values.size) { event.values[it].toDouble() }
            nativeOnSensor(ourType, values, event.timestamp, event.accuracy)
        }

        override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {}
    }

    @JvmStatic
    fun startSensor(context: Context, ourType: Int, rateHz: Int): Boolean {
        val sm = sensorManager
            ?: context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            ?: return false
        val sensor = sensorByOurType(context, ourType) ?: return false
        val intervalUs = (1_000_000.0 / rateHz).toInt().coerceAtLeast(0)
        return try {
            val ok = sm.registerListener(sensorListener, sensor, intervalUs, mainHandler)
            if (ok) activeSensors[ourType] = sensor
            ok
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun stopSensor(ourType: Int) {
        val sm = sensorManager ?: return
        val sensor = activeSensors.remove(ourType) ?: return
        try {
            sm.unregisterListener(sensorListener, sensor)
        } catch (_: Exception) {
        }
    }

    // ---- Events into native -------------------------------------------------
    // Bound by RegisterNatives from libDeviceNativeModule.so before any
    // stream starts; never resolved through a classloader.

    private external fun nativeOnLocation(
        latitude: Double, longitude: Double, altitude: Double,
        accuracy: Double, speed: Double, bearing: Double, timeMs: Long,
    )

    private external fun nativeOnTag(
        technologies: String, tagId: String, hasNdef: Int, ndefText: String,
    )

    private external fun nativeOnSensor(
        type: Int, values: DoubleArray, timestamp: Long, accuracy: Int,
    )

    private external fun nativeOnConnectivityChanged()
    private external fun nativeOnBatteryChanged()

    // ---- Device-level commands (DeviceInfo.idl) -----------------------------

    @JvmStatic
    fun getClipboardText(): String {
        val context = currentActivity ?: return ""
        return try {
            (context.getSystemService(Context.CLIPBOARD_SERVICE) as? android.content.ClipboardManager)
                ?.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString() ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    @JvmStatic
    fun setClipboardText(context: Context, text: String): Boolean {
        return try {
            val manager = context.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
            manager.setPrimaryClip(android.content.ClipData.newPlainText("arkui3", text))
            true
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun keepScreenOn(context: Context, enabled: Boolean): Boolean {
        val window = (context as? Activity)?.window ?: return false
        return try {
            if (enabled) {
                window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun setTorch(enabled: Boolean): Boolean {
        val context = currentActivity ?: return false
        return try {
            val manager = context.getSystemService(android.content.Context.CAMERA_SERVICE) as android.hardware.camera2.CameraManager
            val id = manager.cameraIdList.firstOrNull { cameraId ->
                manager.getCameraCharacteristics(cameraId)
                    .get(android.hardware.camera2.CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            } ?: return false
            manager.setTorchMode(id, enabled)
            true
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun openPermissionSettings(): Boolean {
        val activity = currentActivity ?: return false
        return try {
            val intent = android.content.Intent(
                android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                android.net.Uri.fromParts("package", activity.packageName, null),
            )
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    // ---- Connectivity ---------------------------------------------------------

    private var networkCallback: android.net.ConnectivityManager.NetworkCallback? = null

    private fun connectivityManager(context: Context): android.net.ConnectivityManager? =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? android.net.ConnectivityManager

    @JvmStatic
    fun getConnectivityType(): Int {
        val context = currentActivity ?: return 4
        val manager = connectivityManager(context) ?: return 4
        return try {
            val network = manager.activeNetwork ?: return 0
            val caps = manager.getNetworkCapabilities(network) ?: return 4
            when {
                caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) -> 1
                caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) -> 2
                caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) -> 3
                else -> 4
            }
        } catch (_: Exception) {
            4
        }
    }

    @JvmStatic
    fun isConnectivityMetered(): Int {
        val context = currentActivity ?: return -1
        val manager = connectivityManager(context) ?: return -1
        return try {
            if (manager.isActiveNetworkMetered) 1 else 0
        } catch (_: Exception) {
            -1
        }
    }

    @JvmStatic
    fun startConnectivityWatch(): Boolean {
        val context = currentActivity ?: return false
        val manager = connectivityManager(context) ?: return false
        if (networkCallback != null) return true
        return try {
            val callback = object : android.net.ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: android.net.Network) {
                    nativeOnConnectivityChanged()
                }

                override fun onLost(network: android.net.Network) {
                    nativeOnConnectivityChanged()
                }

                override fun onCapabilitiesChanged(
                    network: android.net.Network,
                    capabilities: android.net.NetworkCapabilities,
                ) {
                    nativeOnConnectivityChanged()
                }
            }
            manager.registerNetworkCallback(
                android.net.NetworkRequest.Builder().build(), callback,
            )
            networkCallback = callback
            true
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun stopConnectivityWatch() {
        val context = currentActivity ?: return
        val callback = networkCallback ?: return
        networkCallback = null
        try {
            connectivityManager(context)?.unregisterNetworkCallback(callback)
        } catch (_: Exception) {
        }
    }

    // ---- Battery ----------------------------------------------------------------

    private var batteryReceiver: android.content.BroadcastReceiver? = null

    private fun stickyBattery(context: Context): android.content.Intent? = try {
        context.registerReceiver(null, android.content.IntentFilter(android.content.Intent.ACTION_BATTERY_CHANGED))
    } catch (_: Exception) {
        null
    }

    @JvmStatic
    fun getBatteryLevel(): Int {
        val context = currentActivity ?: return -1
        val intent = stickyBattery(context) ?: return -1
        val level = intent.getIntExtra(android.os.BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(android.os.BatteryManager.EXTRA_SCALE, -1)
        if (level < 0 || scale <= 0) return -1
        return level * 100 / scale
    }

    @JvmStatic
    fun isBatteryCharging(): Int {
        val context = currentActivity ?: return -1
        val intent = stickyBattery(context) ?: return -1
        val status = intent.getIntExtra(android.os.BatteryManager.EXTRA_STATUS, -1)
        if (status < 0) return -1
        return if (status == android.os.BatteryManager.BATTERY_STATUS_CHARGING ||
            status == android.os.BatteryManager.BATTERY_STATUS_FULL
        ) 1 else 0
    }

    @JvmStatic
    fun getBatteryChargingType(): Int {
        val context = currentActivity ?: return 3
        val intent = stickyBattery(context) ?: return 3
        return when (intent.getIntExtra(android.os.BatteryManager.EXTRA_PLUGGED, 0)) {
            android.os.BatteryManager.BATTERY_PLUGGED_AC,
            android.os.BatteryManager.BATTERY_PLUGGED_USB,
            -> 1
            android.os.BatteryManager.BATTERY_PLUGGED_WIRELESS -> 2
            else -> 0
        }
    }

    @JvmStatic
    fun isPowerSaver(): Int {
        val context = currentActivity ?: return -1
        return try {
            val manager = context.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
            if (manager.isPowerSaveMode) 1 else 0
        } catch (_: Exception) {
            -1
        }
    }

    @JvmStatic
    fun startBatteryWatch(): Boolean {
        val context = currentActivity ?: return false
        if (batteryReceiver != null) return true
        return try {
            val receiver = object : android.content.BroadcastReceiver() {
                override fun onReceive(receiverContext: Context, intent: android.content.Intent) {
                    nativeOnBatteryChanged()
                }
            }
            android.os.Build.VERSION_CODES.TIRAMISU.toInt() // keeps the guard below honest
            if (android.os.Build.VERSION.SDK_INT >= 33) {
                context.registerReceiver(
                    receiver,
                    android.content.IntentFilter(android.content.Intent.ACTION_BATTERY_CHANGED),
                    android.content.Context.RECEIVER_NOT_EXPORTED,
                )
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                context.registerReceiver(receiver, android.content.IntentFilter(android.content.Intent.ACTION_BATTERY_CHANGED))
            }
            batteryReceiver = receiver
            true
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun stopBatteryWatch() {
        val context = currentActivity ?: return
        val receiver = batteryReceiver ?: return
        batteryReceiver = null
        try {
            context.unregisterReceiver(receiver)
        } catch (_: Exception) {
        }
    }

    // ---- SecureStore (AndroidKeyStore AES-256-GCM; hex(nonce[12] || body)) ----

    private fun keyStore(): java.security.KeyStore? = try {
        java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    } catch (_: Exception) {
        null
    }

    @JvmStatic
    fun secureStoreGenerate(alias: String): Boolean {
        return try {
            val generator = javax.crypto.KeyGenerator.getInstance("AES", "AndroidKeyStore")
            generator.init(
                android.security.keystore.KeyGenParameterSpec.Builder(
                    alias,
                    android.security.keystore.KeyProperties.PURPOSE_ENCRYPT or
                        android.security.keystore.KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(android.security.keystore.KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(android.security.keystore.KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            generator.generateKey()
            true
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun secureStoreHas(alias: String): Boolean {
        return try {
            keyStore()?.containsAlias(alias) ?: false
        } catch (_: Exception) {
            false
        }
    }

    @JvmStatic
    fun secureStoreDelete(alias: String) {
        try {
            keyStore()?.deleteEntry(alias)
        } catch (_: Exception) {
        }
    }

    private fun hex(bytes: ByteArray): String =
        bytes.joinToString("") { "%02x".format(it) }

    private fun unhex(text: String): ByteArray? {
        if (text.length % 2 != 0) return null
        return ByteArray(text.length / 2) { i ->
            ((Character.digit(text[i * 2], 16) shl 4) + Character.digit(text[i * 2 + 1], 16)).toByte()
        }
    }

    @JvmStatic
    fun secureStoreEncrypt(alias: String, plain: String): String? {
        return try {
            val key = keyStore()?.getKey(alias, null) ?: return null
            val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(javax.crypto.Cipher.ENCRYPT_MODE, key)
            val body = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
            hex(cipher.iv) + hex(body) // iv is the 12-byte GCM nonce
        } catch (_: Exception) {
            null
        }
    }

    @JvmStatic
    fun secureStoreDecrypt(alias: String, cipherHex: String): String? {
        return try {
            if (cipherHex.length < 24) return null // nonce alone is 24 hex chars
            val nonce = unhex(cipherHex.substring(0, 24)) ?: return null
            val body = unhex(cipherHex.substring(24)) ?: return null
            val key = keyStore()?.getKey(alias, null) ?: return null
            val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(javax.crypto.Cipher.DECRYPT_MODE, key, javax.crypto.spec.GCMParameterSpec(128, nonce))
            String(cipher.doFinal(body), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }
}

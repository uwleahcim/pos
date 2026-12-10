package org.chinasky.pos_app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorManager
import android.net.Uri
import android.provider.Settings
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// The screen as the app holds it (lib/screen_light.dart, docs/screen-light.md).
///
/// Kept on: the window's FLAG_KEEP_SCREEN_ON, which holds off the idle dim and the screen turning off while
/// the app is in front, and lets go by itself when the app is not.
///
/// Following the room: Android's own adaptive brightness (SCREEN_BRIGHTNESS_MODE_AUTOMATIC), switched on
/// once the person allowed the app to modify system settings. The app never sets a brightness of its own,
/// on the window or the system: either would take the screen off adaptive brightness. Off switches it back
/// to manual only when this app was the one that switched it on (remembered across starts), so a device that
/// had it on before is left as it was.
class ScreenChannel(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "org.chinasky.pos/screen")
    private val kept = activity.getSharedPreferences("pos_screen", Context.MODE_PRIVATE)

    init {
        channel.setMethodCallHandler(this)
    }

    fun close() = channel.setMethodCallHandler(null)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "keepOn" -> {
                val on = call.argument<Boolean>("on") ?: false
                activity.runOnUiThread {
                    if (on) {
                        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
                result.success(null)
            }
            "room" -> result.success(room())
            "adjustToRoom" -> {
                adjust(call.argument<Boolean>("on") ?: false)
                result.success(room())
            }
            "allow" -> {
                open(Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:${activity.packageName}")))
                result.success(null)
            }
            "openDisplaySettings" -> {
                open(Intent(Settings.ACTION_DISPLAY_SETTINGS))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun automatic(): Boolean? = try {
        Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE) ==
            Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC
    } catch (_: Settings.SettingNotFoundException) {
        null
    }

    private fun room(): Map<String, Any?> {
        val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager?
        return mapOf(
            "way" to "android",
            "sensor" to (sensors?.getDefaultSensor(Sensor.TYPE_LIGHT) != null),
            "automatic" to automatic(),
            "allowed" to Settings.System.canWrite(activity),
        )
    }

    private fun adjust(on: Boolean) {
        if (!Settings.System.canWrite(activity)) return
        val resolver = activity.contentResolver
        try {
            if (on) {
                if (automatic() == false) {
                    Settings.System.putInt(
                        resolver, Settings.System.SCREEN_BRIGHTNESS_MODE, Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC
                    )
                    kept.edit().putBoolean("turned_on", true).apply()
                }
            } else if (kept.getBoolean("turned_on", false)) {
                Settings.System.putInt(
                    resolver, Settings.System.SCREEN_BRIGHTNESS_MODE, Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL
                )
                kept.edit().remove("turned_on").apply()
            }
        } catch (err: SecurityException) {
            android.util.Log.w("pos", "screen: brightness mode not changed: ${err.message}")
        }
    }

    private fun open(intent: Intent) {
        try {
            activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (err: Exception) {
            android.util.Log.w("pos", "screen: could not open ${intent.action}: ${err.message}")
        }
    }
}

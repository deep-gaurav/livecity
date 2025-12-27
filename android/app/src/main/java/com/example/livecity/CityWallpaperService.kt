package com.example.livecity

import android.service.wallpaper.WallpaperService
import android.view.Surface
import android.view.SurfaceHolder
import android.os.Handler
import android.os.Looper
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import java.util.Calendar

class CityWallpaperService : WallpaperService() {

    companion object {
        init {
            System.loadLibrary("livecity")
        }
    }

    override fun onCreateEngine(): Engine {
        return CityEngine()
    }

    private inner class CityEngine : Engine(), android.content.SharedPreferences.OnSharedPreferenceChangeListener, SensorEventListener {
        private var rustStatePtr: Long = 0
        private val handler = Handler(Looper.getMainLooper())
        private var isVisible = false
        private val native = LiveCityNative()
        private val prefs by lazy { androidx.preference.PreferenceManager.getDefaultSharedPreferences(applicationContext) }
        private val sensorManager by lazy { getSystemService(SENSOR_SERVICE) as SensorManager }
        private val gyroSensor by lazy { sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE) }
        
        private val drawRunnable = object : Runnable {
            override fun run() {
                if (rustStatePtr != 0L) {
                    val isAutoTime = prefs.getBoolean("pref_auto_time", true)
                    val timeVal: Float = if (isAutoTime) {
                        val calendar = Calendar.getInstance()
                        val h = calendar.get(Calendar.HOUR_OF_DAY)
                        val m = calendar.get(Calendar.MINUTE)
                        val s = calendar.get(Calendar.SECOND)
                         h + (m / 60.0f) + (s / 3600.0f)
                    } else {
                        prefs.getFloat("pref_manual_time", 12.0f)
                    }

                    native.updateTime(rustStatePtr, timeVal)
                    native.renderRust(rustStatePtr)
                }
                if (isVisible) {
                    handler.postDelayed(this, 16) // ~60 FPS
                }
            }
        }

        override fun onSurfaceCreated(holder: SurfaceHolder) {
            super.onSurfaceCreated(holder)
            rustStatePtr = native.initRust(holder.surface, holder.surfaceFrame.width(), holder.surfaceFrame.height())
            prefs.registerOnSharedPreferenceChangeListener(this)
            updateSettings()
        }

        override fun onSurfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
            super.onSurfaceChanged(holder, format, width, height)
            if (rustStatePtr != 0L) {
                native.resizeRust(rustStatePtr, width, height)
            }
        }

        override fun onSurfaceDestroyed(holder: SurfaceHolder) {
            super.onSurfaceDestroyed(holder)
            if (rustStatePtr != 0L) {
                native.destroyRust(rustStatePtr)
                rustStatePtr = 0
            }
            handler.removeCallbacks(drawRunnable)
            prefs.unregisterOnSharedPreferenceChangeListener(this)
        }

        override fun onVisibilityChanged(visible: Boolean) {
            isVisible = visible
            if (visible) {
                updateSettings()
                sensorManager.registerListener(this, gyroSensor, SensorManager.SENSOR_DELAY_GAME)
                handler.post(drawRunnable)
            } else {
                sensorManager.unregisterListener(this)
                handler.removeCallbacks(drawRunnable)
            }
        }
        
        override fun onSensorChanged(event: SensorEvent?) {
            if (event?.sensor?.type == Sensor.TYPE_GYROSCOPE && rustStatePtr != 0L) {
                // Pass Rotation speeds to Rust.
                // Depending on orientation we might need to swap axes, but let's pass X/Y raw first.
                // Parallax usually driven by rotation accumulation or just rate?
                // User said "move it with gyro". Usually means tilt (Gravity/Rotation Vector) or Gyro rate.
                // "move slightly" suggests rate or small tilt.
                // Using Gyroscope gives angular velocity. 
                // Let's integrate it in Rust or pass Rate? Rust shader adds to UV.
                // If we pass Rate, it will just drift if we sum it, or jitter if we use it as offset.
                // For simplified Parallax w/o complex integration, using Accelerometer/Gravity is closer to "Tilt".
                // But user specifically said "Gyro".
                // I'll pass the values and let Rust render loop integrate or use directly.
                // Actually, for "Parallax" usually people mean looking around.
                // Let's try passing the values directly.
                // We'll scale them in Kotlin to send reasonable -1..1 range if possible, or just raw radians/s.
                // Let's pass raw values.
                native.updateGyro(rustStatePtr, event.values[0], event.values[1])
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        }
        
        override fun onSharedPreferenceChanged(sharedPreferences: android.content.SharedPreferences?, key: String?) {
             updateSettings()
        }
        
        private fun updateSettings() {
            if (rustStatePtr == 0L) return
            
            val alignX = prefs.getInt("pref_align_x", 50) / 100.0f
            val weatherType = prefs.getInt("pref_weather_type", 0)
            val weatherIntensity = prefs.getInt("pref_weather_intensity", 50) / 100.0f
            val windSpeed = prefs.getInt("pref_wind_speed", 20) / 10.0f // 0-100 -> 0-10.0
            val fogDensity = prefs.getInt("pref_fog_density", 0) / 100.0f
            val frameX = prefs.getInt("pref_frame_x", 0) / 100.0f
            
            native.updateSettings(rustStatePtr, alignX, weatherType, weatherIntensity, windSpeed, fogDensity, frameX)
        }
    }
}

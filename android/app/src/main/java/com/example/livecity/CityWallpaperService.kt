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
        // Use Accelerometer for tilt-based parallax
        private val accSensor by lazy { sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) }
        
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
                sensorManager.registerListener(this, accSensor, SensorManager.SENSOR_DELAY_GAME)
                handler.post(drawRunnable)
            } else {
                sensorManager.unregisterListener(this)
                handler.removeCallbacks(drawRunnable)
            }
        }
        
        override fun onSensorChanged(event: SensorEvent?) {
            if (event?.sensor?.type == Sensor.TYPE_ACCELEROMETER && rustStatePtr != 0L) {
                // Accelerometer returns m/s^2. Gravity is ~9.8.
                // Tilt X (landscape) / Y (portrait).
                // Normalize to approx -1.0..1.0 range.
                // We limit to max 1.0 to avoid extreme skew if shaken.
                val x = (event.values[0] / 9.8f).coerceIn(-1f, 1f)
                val y = (event.values[1] / 9.8f).coerceIn(-1f, 1f)
                
                // Pass to Rust
                native.updateGyro(rustStatePtr, x, y)
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        }
        
        override fun onSharedPreferenceChanged(sharedPreferences: android.content.SharedPreferences?, key: String?) {
             updateSettings()
        }

        override fun onOffsetsChanged(xOffset: Float, yOffset: Float, xOffsetStep: Float, yOffsetStep: Float, xPixelOffset: Int, yPixelOffset: Int) {
            super.onOffsetsChanged(xOffset, yOffset, xOffsetStep, yOffsetStep, xPixelOffset, yPixelOffset)
            if (rustStatePtr != 0L) {
                // Use xOffset directly for alignment (0.0 to 1.0)
                // We update prefs so settings UI matches, or just update native directly?
                // Updating native directly is smoother. 0..1 matches our alignX expectation.
                // However, our updateSettings() reads from prefs. 
                // Let's update native directly and also update prefs nicely if needed, 
                // but for performance, direct update is best.
                // We'll re-read other existing settings to pass full struct?
                // Or we can just call updateSettings with the new alignX and current other vals.
                // Better yet, update the pref so it persists if we go to settings?
                // Updating prefs might trigger onSharedPreferenceChanged loop. Avoid that.
                
                // Let's just do a direct update with known current values from prefs
                val weatherType = prefs.getInt("pref_weather_type", 0)
                val weatherIntensity = prefs.getInt("pref_weather_intensity", 50) / 100.0f
                val windSpeed = prefs.getInt("pref_wind_speed", 20) / 10.0f
                val fogDensity = prefs.getInt("pref_fog_density", 0) / 100.0f
                val frameX = prefs.getInt("pref_frame_x", 0) / 100.0f
                val cityX = prefs.getInt("pref_city_x", 0) / 100.0f

                val dropScaleNear = prefs.getFloat("pref_drop_scale_near", 2.0f)
                val dropScaleFar = prefs.getFloat("pref_drop_scale_far", 30.0f)
                val dropDensity = prefs.getFloat("pref_drop_density", 3.0f)
                
                val splashScaleNear = prefs.getFloat("pref_splash_scale_near", 10.0f)
                val splashScaleFar = prefs.getFloat("pref_splash_scale_far", 100.0f)
                val splashProb = prefs.getFloat("pref_splash_prob", 0.05f)
                
                native.updateSettings(rustStatePtr, xOffset, weatherType, weatherIntensity, windSpeed, fogDensity, frameX, cityX, dropScaleNear, dropScaleFar, dropDensity, splashScaleNear, splashScaleFar, splashProb)
            }
        }
        
        private fun updateSettings() {
            if (rustStatePtr == 0L) return
            
            val alignX = prefs.getInt("pref_align_x", 50) / 100.0f
            val weatherType = prefs.getInt("pref_weather_type", 0)
            val weatherIntensity = prefs.getInt("pref_weather_intensity", 50) / 100.0f
            val windSpeed = prefs.getInt("pref_wind_speed", 20) / 10.0f // 0-100 -> 0-10.0
            val fogDensity = prefs.getInt("pref_fog_density", 0) / 100.0f
            val frameX = prefs.getInt("pref_frame_x", 0) / 100.0f
            val cityX = prefs.getInt("pref_city_x", 0) / 100.0f

            val dropScaleNear = prefs.getFloat("pref_drop_scale_near", 2.0f)
            val dropScaleFar = prefs.getFloat("pref_drop_scale_far", 30.0f)
            val dropDensity = prefs.getFloat("pref_drop_density", 3.0f)
            
            val splashScaleNear = prefs.getFloat("pref_splash_scale_near", 2.0f)
            val splashScaleFar = prefs.getFloat("pref_splash_scale_far", 30.0f)
            val splashProb = prefs.getFloat("pref_splash_prob", 0.25f)
            
            native.updateSettings(rustStatePtr, alignX, weatherType, weatherIntensity, windSpeed, fogDensity, frameX, cityX, dropScaleNear, dropScaleFar, dropDensity, splashScaleNear, splashScaleFar, splashProb)
        }
    }
}

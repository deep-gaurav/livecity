package com.example.livecity

import android.service.wallpaper.WallpaperService
import android.view.Surface
import android.view.SurfaceHolder
import android.os.Handler
import android.os.Looper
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

    private inner class CityEngine : Engine(), android.content.SharedPreferences.OnSharedPreferenceChangeListener {
        private var rustStatePtr: Long = 0
        private val handler = Handler(Looper.getMainLooper())
        private var isVisible = false
        private val native = LiveCityNative()
        private val prefs by lazy { androidx.preference.PreferenceManager.getDefaultSharedPreferences(applicationContext) }
        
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
                handler.post(drawRunnable)
            } else {
                handler.removeCallbacks(drawRunnable)
            }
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
            
            native.updateSettings(rustStatePtr, alignX, weatherType, weatherIntensity, windSpeed, fogDensity)
        }
    }
}

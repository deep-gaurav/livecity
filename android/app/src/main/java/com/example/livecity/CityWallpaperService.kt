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

    private inner class CityEngine : Engine() {
        private var rustStatePtr: Long = 0
        private val handler = Handler(Looper.getMainLooper())
        private var isVisible = false
        
        private val drawRunnable = object : Runnable {
            override fun run() {
                if (rustStatePtr != 0L) {
                    val calendar = Calendar.getInstance()
                    val h = calendar.get(Calendar.HOUR_OF_DAY)
                    val m = calendar.get(Calendar.MINUTE)
                    val s = calendar.get(Calendar.SECOND)
                    val timeVal = h + (m / 60.0f) + (s / 3600.0f)

                    updateTime(rustStatePtr, timeVal)
                    renderRust(rustStatePtr)
                }
                if (isVisible) {
                    handler.postDelayed(this, 16) // ~60 FPS
                }
            }
        }

        override fun onSurfaceCreated(holder: SurfaceHolder) {
            super.onSurfaceCreated(holder)
            // Initial size might be 0 here, onSurfaceChanged will update it.
            // But we need to init Rust with a surface.
            rustStatePtr = initRust(holder.surface, holder.surfaceFrame.width(), holder.surfaceFrame.height())
        }

        override fun onSurfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
            super.onSurfaceChanged(holder, format, width, height)
            if (rustStatePtr != 0L) {
                resizeRust(rustStatePtr, width, height)
            }
        }

        override fun onSurfaceDestroyed(holder: SurfaceHolder) {
            super.onSurfaceDestroyed(holder)
            if (rustStatePtr != 0L) {
                destroyRust(rustStatePtr)
                rustStatePtr = 0
            }
            handler.removeCallbacks(drawRunnable)
        }

        override fun onVisibilityChanged(visible: Boolean) {
            isVisible = visible
            if (visible) {
                handler.post(drawRunnable)
            } else {
                handler.removeCallbacks(drawRunnable)
            }
        }
        
        // Optional: onOffsetsChanged for parallax
        override fun onOffsetsChanged(
            xOffset: Float,
            yOffset: Float,
            xOffsetStep: Float,
            yOffsetStep: Float,
            xPixelOffset: Int,
            yPixelOffset: Int
        ) {
            super.onOffsetsChanged(xOffset, yOffset, xOffsetStep, yOffsetStep, xPixelOffset, yPixelOffset)
            // Pass xOffset to Rust for parallax?
        }
    }

    // JNI Declarations
    external fun initRust(surface: Surface, width: Int, height: Int): Long
    external fun resizeRust(statePtr: Long, width: Int, height: Int)
    external fun renderRust(statePtr: Long)
    external fun destroyRust(statePtr: Long)
    external fun updateTime(statePtr: Long, time: Float)
}

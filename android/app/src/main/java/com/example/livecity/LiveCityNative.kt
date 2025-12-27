package com.example.livecity

import android.view.Surface

class LiveCityNative {
    companion object {
        init {
            System.loadLibrary("livecity")
        }
        
        // Singleton instance for convenience if needed, 
        // but methods are external so we can just instantiate this class where needed.
    }

    external fun initRust(surface: Surface, width: Int, height: Int): Long
    external fun resizeRust(statePtr: Long, width: Int, height: Int)
    external fun renderRust(statePtr: Long)
    external fun destroyRust(statePtr: Long)
    external fun updateTime(statePtr: Long, time: Float)
    external fun updateSettings(statePtr: Long, alignX: Float, weatherType: Int, weatherIntensity: Float, windSpeed: Float, fogDensity: Float, frameX: Float, cityX: Float, dropScaleNear: Float, dropScaleFar: Float, dropDensity: Float, splashScaleNear: Float, splashScaleFar: Float, splashProb: Float)

    external fun updateGyro(statePtr: Long, x: Float, y: Float)
}

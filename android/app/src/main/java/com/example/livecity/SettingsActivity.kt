package com.example.livecity

import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Intent
import android.content.SharedPreferences
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.preference.PreferenceManager
import java.util.Calendar

@OptIn(ExperimentalMaterial3Api::class)
class SettingsActivity : ComponentActivity() {

    private val native = LiveCityNative()
    private var rustStatePtr: Long = 0
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var prefs: SharedPreferences

    // Runnable to update time/animation frame
    private val drawRunnable = object : Runnable {
        override fun run() {
            if (rustStatePtr != 0L) {
                val isAuto = prefs.getBoolean("pref_auto_time", true)
                val manualTime = prefs.getFloat("pref_manual_time", 12.0f)
                
                val timeVal: Float = if (isAuto) {
                    val calendar = Calendar.getInstance()
                    val h = calendar.get(Calendar.HOUR_OF_DAY)
                    val m = calendar.get(Calendar.MINUTE)
                    val s = calendar.get(Calendar.SECOND)
                    h + (m / 60.0f) + (s / 3600.0f)
                } else {
                    manualTime
                }
                
                native.updateTime(rustStatePtr, timeVal)
                native.renderRust(rustStatePtr)
            }
            handler.postDelayed(this, 16)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = PreferenceManager.getDefaultSharedPreferences(this)

        setContent {
            MaterialTheme(
                colorScheme = darkColorScheme()
            ) {
                Surface(modifier = Modifier.fillMaxSize(), color = Color.Black) {
                    SettingsScreen(prefs, native, 
                        onRustInit = { ptr -> 
                            rustStatePtr = ptr 
                            updateNativeFromPrefs()
                            handler.post(drawRunnable)
                        },
                        onRustDestroy = { 
                            if (rustStatePtr != 0L) {
                                native.destroyRust(rustStatePtr)
                                rustStatePtr = 0
                            }
                            handler.removeCallbacks(drawRunnable)
                        },
                        onUpdateSettings = { updateNativeFromPrefs() }
                    )
                }
            }
        }
    }

    private fun updateNativeFromPrefs() {
        if (rustStatePtr == 0L) return
        val alignX = prefs.getInt("pref_align_x", 50) / 100.0f
        val wType = prefs.getInt("pref_weather_type", 0)
        val wInt = prefs.getInt("pref_weather_intensity", 50) / 100.0f
        val wind = prefs.getInt("pref_wind_speed", 20) / 10.0f
        val fog = prefs.getInt("pref_fog_density", 0) / 100.0f
        val frameX = prefs.getInt("pref_frame_x", 0) / 100.0f
        val cityX = prefs.getInt("pref_city_x", 0) / 100.0f

        val dropScaleNear = prefs.getFloat("pref_drop_scale_near", 2.0f)
        val dropScaleFar = prefs.getFloat("pref_drop_scale_far", 30.0f)
        val dropDensity = prefs.getFloat("pref_drop_density", 3.0f)
        
        val splashScaleNear = prefs.getFloat("pref_splash_scale_near", 2.0f)
        val splashScaleFar = prefs.getFloat("pref_splash_scale_far", 30.0f)
        val splashProb = prefs.getFloat("pref_splash_prob", 0.25f)
        
        native.updateSettings(rustStatePtr, alignX, wType, wInt, wind, fog, frameX, cityX, dropScaleNear, dropScaleFar, dropDensity, splashScaleNear, splashScaleFar, splashProb)
    }
}

@Composable
fun SettingsScreen(
    prefs: SharedPreferences,
    native: LiveCityNative,
    onRustInit: (Long) -> Unit,
    onRustDestroy: () -> Unit,
    onUpdateSettings: () -> Unit
) {
    var alignX by remember { mutableStateOf(prefs.getInt("pref_align_x", 50).toFloat()) }
    var frameX by remember { mutableStateOf(prefs.getInt("pref_frame_x", 0).toFloat()) }
    var cityX by remember { mutableStateOf(prefs.getInt("pref_city_x", 0).toFloat()) }
    
    // 0=Scroll, 1=City, 2=Frame
    var adjustmentMode by remember { mutableStateOf(0) }
    
    // Helper to save alignment
    fun saveAlignments(newAlign: Float, newCity: Float, newFrame: Float) {
        prefs.edit().apply {
            putInt("pref_align_x", newAlign.toInt())
            putInt("pref_city_x", newCity.toInt())
            putInt("pref_frame_x", newFrame.toInt())
        }.apply()
        onUpdateSettings()
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .pointerInput(Unit) {
                detectHorizontalDragGestures { change, dragAmount ->
                    change.consume()
                    // Drag Sensitivity
                    val sensitivity = 0.15f 

                    
                    when (adjustmentMode) {
                        0 -> { // Scroll
                            val newValue = alignX - (dragAmount * sensitivity)
                            val clamped = newValue.coerceIn(0f, 100f)
                            if (clamped != alignX) {
                                alignX = clamped
                                saveAlignments(alignX, cityX, frameX)
                            }
                        }
                        1 -> { // City
                            val newValue = cityX - (dragAmount * sensitivity)
                            val clamped = newValue.coerceIn(0f, 100f)
                            if (clamped != cityX) {
                                cityX = clamped
                                saveAlignments(alignX, cityX, frameX)
                            }
                        }
                        2 -> { // Frame
                            val newValue = frameX - (dragAmount * sensitivity)
                            val clamped = newValue.coerceIn(0f, 100f)
                            if (clamped != frameX) {
                                frameX = clamped
                                saveAlignments(alignX, cityX, frameX)
                            }
                        }
                    }
                }
            }
    ) {
        // 1. Background: Rust SurfaceView
        AndroidView(
            factory = { context ->
                SurfaceView(context).apply {
                    holder.addCallback(object : SurfaceHolder.Callback {
                        override fun surfaceCreated(holder: SurfaceHolder) {
                            val ptr = native.initRust(holder.surface, holder.surfaceFrame.width(), holder.surfaceFrame.height())
                            onRustInit(ptr)
                        }

                        override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
                            // Resizing handled by Activity/Native usually
                        }

                        override fun surfaceDestroyed(holder: SurfaceHolder) {
                            // Destroy handled via callback to Activity to keep logic centralized of ptr
                            // But here we rely on onRustDestroy being called.
                            // The ptr is in Activity, so we just signal up.
                            onRustDestroy() 
                        }
                    })
                }
            },
            modifier = Modifier.fillMaxSize()
        )

        // 2. Foreground: Settings UI
        val ctx = LocalContext.current
        SettingsOverlay(
            prefs = prefs,
            currentMode = adjustmentMode,
            onModeChange = { adjustmentMode = it },
            onUpdateSettings = onUpdateSettings,
            onSetWallpaper = {
                val intent = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER)
                intent.putExtra(WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, 
                    ComponentName(ctx, CityWallpaperService::class.java))
                ctx.startActivity(intent)
            }
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsOverlay(
    prefs: SharedPreferences,
    currentMode: Int,
    onModeChange: (Int) -> Unit,
    onUpdateSettings: () -> Unit,
    onSetWallpaper: () -> Unit
) {
    var isUiVisible by remember { mutableStateOf(true) }
    
    // State wrappers for Prefs
    var autoTime by remember { mutableStateOf(prefs.getBoolean("pref_auto_time", true)) }
    var manualTime by remember { mutableStateOf(prefs.getFloat("pref_manual_time", 12.0f)) }
    var weatherType by remember { mutableStateOf(prefs.getInt("pref_weather_type", 0)) }
    var intensity by remember { mutableStateOf(prefs.getInt("pref_weather_intensity", 50).toFloat()) }
    var wind by remember { mutableStateOf(prefs.getInt("pref_wind_speed", 20).toFloat()) }
    var fog by remember { mutableStateOf(prefs.getInt("pref_fog_density", 0).toFloat()) }
    
    // Tuning
    var dropScaleNear by remember { mutableStateOf(prefs.getFloat("pref_drop_scale_near", 2.0f)) }
    var dropScaleFar by remember { mutableStateOf(prefs.getFloat("pref_drop_scale_far", 30.0f)) }
    var dropDensity by remember { mutableStateOf(prefs.getFloat("pref_drop_density", 3.0f)) }
    
    var splashScaleNear by remember { mutableStateOf(prefs.getFloat("pref_splash_scale_near", 2.0f)) }
    var splashScaleFar by remember { mutableStateOf(prefs.getFloat("pref_splash_scale_far", 30.0f)) }
    var splashProb by remember { mutableStateOf(prefs.getFloat("pref_splash_prob", 0.25f)) }

    // Tab State
    var selectedTab by remember { mutableStateOf(0) }
    val tabs = listOf("General", "Tuning")

    // Helper to save
    fun save() {
        prefs.edit().apply {
            putBoolean("pref_auto_time", autoTime)
            putFloat("pref_manual_time", manualTime)
            putInt("pref_weather_type", weatherType)
            putInt("pref_weather_intensity", intensity.toInt())
            putInt("pref_wind_speed", wind.toInt())
            putInt("pref_fog_density", fog.toInt())
            
            putFloat("pref_drop_scale_near", dropScaleNear)
            putFloat("pref_drop_scale_far", dropScaleFar)
            putFloat("pref_drop_density", dropDensity)
            
            putFloat("pref_splash_scale_near", splashScaleNear)
            putFloat("pref_splash_scale_far", splashScaleFar)
            putFloat("pref_splash_prob", splashProb)
            
            apply()
        }
        onUpdateSettings()
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .padding(16.dp)
    ) {
        // Toggle Button (Top End)
        IconButton(
            onClick = { isUiVisible = !isUiVisible },
            modifier = Modifier
                .align(Alignment.TopEnd)
                .background(Color.Black.copy(alpha = 0.5f), RoundedCornerShape(50))
        ) {
            Icon(
                imageVector = if (isUiVisible) Icons.Default.VisibilityOff else Icons.Default.Visibility,
                contentDescription = "Toggle UI",
                tint = Color.White
            )
        }

        // Settings Panel
        AnimatedVisibility(
            visible = isUiVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth()
                .fillMaxHeight(0.65f) // Increased height for tabs
        ) {
            Card(
                colors = CardDefaults.cardColors(containerColor = Color.Black.copy(alpha = 0.8f)),
                shape = RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp),
                modifier = Modifier.fillMaxSize()
            ) {
                Column {
                    // Tabs
                    TabRow(
                        selectedTabIndex = selectedTab,
                        containerColor = Color.Transparent,
                        contentColor = Color.White
                    ) {
                        tabs.forEachIndexed { index, title ->
                            Tab(
                                selected = selectedTab == index,
                                onClick = { selectedTab = index },
                                text = { Text(title) }
                            )
                        }
                    }

                    Column(
                        modifier = Modifier
                            .padding(16.dp)
                            .verticalScroll(rememberScrollState())
                    ) {
                        when (selectedTab) {
                            0 -> { // General Tab
                                Text("Wallpaper Settings", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = Color.White)
                                Text("Drag screen to adjust alignment", fontSize = 12.sp, color = Color.Gray)
                                
                                Spacer(modifier = Modifier.height(16.dp))
                                Divider(color = Color.DarkGray, modifier = Modifier.padding(vertical = 8.dp))
            
                                // Time
                                Row(
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text("Sync Time", color = Color.White, modifier = Modifier.weight(1f))
                                    Switch(
                                        checked = autoTime,
                                        onCheckedChange = { 
                                            autoTime = it
                                            save()
                                        }
                                    )
                                }
                                
                                if (!autoTime) {
                                    Text("Manual Time: ${String.format("%02d:%02d", manualTime.toInt(), ((manualTime - manualTime.toInt()) * 60).toInt())}", color = Color.Gray, fontSize = 12.sp)
                                    Slider(
                                        value = manualTime,
                                        onValueChange = { 
                                            manualTime = it 
                                            save() 
                                        },
                                        valueRange = 0f..24f
                                    )
                                }
                                
                                Divider(color = Color.DarkGray, modifier = Modifier.padding(vertical = 8.dp))
            
                                // Weather
                                Text("Weather", color = Color.Gray, fontSize = 12.sp)
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                                    WeatherChip(label = "Clear", selected = weatherType == 0) { weatherType = 0; save() }
                                    WeatherChip(label = "Rain", selected = weatherType == 1) { weatherType = 1; save() }
                                    WeatherChip(label = "Snow", selected = weatherType == 2) { weatherType = 2; save() }
                                }
            
                                Spacer(modifier = Modifier.height(8.dp))
                                
                                Text("Intensity", color = Color.Gray, fontSize = 12.sp)
                                Slider(value = intensity, onValueChange = { intensity = it; save() }, valueRange = 0f..100f)
            
                                Text("Wind Speed", color = Color.Gray, fontSize = 12.sp)
                                Slider(value = wind, onValueChange = { wind = it; save() }, valueRange = 0f..100f)
                                
                                Text("Fog Density", color = Color.Gray, fontSize = 12.sp)
                                Slider(value = fog, onValueChange = { fog = it; save() }, valueRange = 0f..100f)
            
                                Spacer(modifier = Modifier.height(8.dp))
                                Spacer(modifier = Modifier.height(8.dp))
                                // Adjustment Mode Toggle
                                Text("Swipe Adjustment Target", color = Color.Gray, fontSize = 12.sp)
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                                    // Toggle Logic: If clicking already selected, go back to 0 (Preview)
                                    WeatherChip(
                                        label = "City", 
                                        selected = currentMode == 1,
                                        onClick = { onModeChange(if (currentMode == 1) 0 else 1) }
                                    )
                                    WeatherChip(
                                        label = "Frame", 
                                        selected = currentMode == 2,
                                        onClick = { onModeChange(if (currentMode == 2) 0 else 2) }
                                    )
                                }
                                
                                val hint = when(currentMode) {
                                    1 -> "Swipe to move City (Background)"
                                    2 -> "Swipe to move Frame (Foreground)"
                                    else -> "Swipe to preview Parallax"
                                }
                                Text(hint, fontSize = 12.sp, color = Color.LightGray, modifier = Modifier.padding(top=4.dp))
                            }
                            1 -> { // Tuning Tab
                                Text("Effect Tuning", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = Color.White)
                                Spacer(modifier = Modifier.height(16.dp))
                                
                                // --- Rain Drops ---
                                Text("Rain Drops (Falling)", fontSize = 16.sp, color = Color.White)
                                Text("Size (Near): ${String.format("%.1f", dropScaleNear)}", color = Color.Gray, fontSize = 12.sp)
                                Slider(
                                    value = dropScaleNear, 
                                    onValueChange = { dropScaleNear = it; save() }, 
                                    valueRange = 0.5f..20.0f
                                )
                                Text("Size (Far): ${String.format("%.1f", dropScaleFar)}", color = Color.Gray, fontSize = 12.sp)
                                Slider(
                                    value = dropScaleFar, 
                                    onValueChange = { dropScaleFar = it; save() }, 
                                    valueRange = 1.0f..300.0f
                                )
                                Text("Drop Density: ${String.format("%.1f", dropDensity)}", color = Color.Gray, fontSize = 12.sp)
                                Slider(
                                    value = dropDensity, 
                                    onValueChange = { dropDensity = it; save() }, 
                                    valueRange = 1.0f..10.0f
                                )
                                
                                Spacer(modifier = Modifier.height(16.dp))
                                Divider(color = Color.DarkGray)
                                Spacer(modifier = Modifier.height(16.dp))

                                // --- Rain Splashes ---
                                Text("Rain Splashes (Surface)", fontSize = 16.sp, color = Color.White)
                                Text("Size (Near): ${String.format("%.1f", splashScaleNear)}", color = Color.Gray, fontSize = 12.sp)
                                Slider(
                                    value = splashScaleNear, 
                                    onValueChange = { splashScaleNear = it; save() }, 
                                    valueRange = 0.5f..20.0f
                                )
                                Text("Size (Far): ${String.format("%.1f", splashScaleFar)}", color = Color.Gray, fontSize = 12.sp)
                                Slider(
                                    value = splashScaleFar, 
                                    onValueChange = { splashScaleFar = it; save() }, 
                                    valueRange = 1.0f..300.0f
                                )
                                Text("Splash Probability: ${String.format("%.2f", splashProb)}", color = Color.Gray, fontSize = 12.sp)
                                Slider(
                                    value = splashProb, 
                                    onValueChange = { splashProb = it; save() }, 
                                    valueRange = 0.0f..1.0f
                                )
                            }
                        }

                        Spacer(modifier = Modifier.height(24.dp))
                        
                        Button(
                            onClick = onSetWallpaper,
                            modifier = Modifier.fillMaxWidth(),
                            colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary)
                        ) {
                            Text("Set Wallpaper")
                        }
                        Spacer(modifier = Modifier.height(32.dp))
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WeatherChip(label: String, selected: Boolean, onClick: () -> Unit) {
    FilterChip(
        selected = selected,
        onClick = onClick,
        label = { Text(label) },
        colors = FilterChipDefaults.filterChipColors(
            selectedContainerColor = MaterialTheme.colorScheme.primary,
            selectedLabelColor = Color.White
        )
    )
}

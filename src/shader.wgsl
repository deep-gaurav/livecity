struct VertexInput {
    @builtin(vertex_index) vertex_index: u32,
};

struct VertexOutput {
    @builtin(position) clip_position: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

struct TimeUniform {
    time: f32,
    sunrise: f32,
    sunset: f32,
    emission_strength: f32,
    bloom_strength: f32,
    flicker_trigger: u32,
    weather_type: u32, // 0=Clear, 1=Rain, 2=Snow
    weather_intensity: f32,
    wind_speed: f32,
    animation_time: f32,
    padding: f32,
    padding2: f32,
};

@group(0) @binding(0)
var<uniform> u_time: TimeUniform;
@group(0) @binding(1)
var t_city: texture_2d<f32>;
@group(0) @binding(2)
var s_city: sampler;
@group(0) @binding(3)
var t_window_lights: texture_2d<f32>;
@group(0) @binding(4)
var t_window_glow: texture_2d<f32>;
@group(0) @binding(5)
var s_windows: sampler;
@group(0) @binding(6)
var t_streetlights: texture_2d<f32>;
@group(0) @binding(7)
var t_city_normal: texture_2d<f32>;
@group(0) @binding(8)
var t_city_depth: texture_2d<f32>;

@vertex
fn vs_main(in: VertexInput) -> VertexOutput {
    var out: VertexOutput;
    // 0: (-1, -1), 1: (3, -1), 2: (-1, 3)
    let uv = vec2<f32>(f32((in.vertex_index << 1u) & 2u), f32(in.vertex_index & 2u));
    out.clip_position = vec4<f32>(uv * 2.0 - 1.0, 0.0, 1.0);
    out.uv = vec2<f32>(uv.x, 1.0 - uv.y); 
    return out;
}

// Pseudo-random function
fn hash(p: vec2<f32>) -> f32 {
    return fract(sin(dot(p, vec2<f32>(12.9898, 78.233))) * 43758.5453);
}

fn noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i + vec2<f32>(0.0, 0.0)), 
                   hash(i + vec2<f32>(1.0, 0.0)), u.x),
               mix(hash(i + vec2<f32>(0.0, 1.0)), 
                   hash(i + vec2<f32>(1.0, 1.0)), u.x), u.y);
}

@fragment
fn fs_main(in: VertexOutput) -> @location(0) vec4<f32> {
    let t = u_time.time; // 0..24
    let anim_t = u_time.animation_time; // Real continuous seconds
    let sunrise = u_time.sunrise;
    let sunset = u_time.sunset;
    let y = in.uv.y;
    let weather_type = u_time.weather_type;
    let intensity = u_time.weather_intensity;
    let wind = u_time.wind_speed;

    // Calculate Day/Night Factor 
    let transition_duration = 2.0; 
    let sunrise_factor = smoothstep(sunrise - transition_duration/2.0, sunrise + transition_duration/2.0, t);
    let sunset_factor = 1.0 - smoothstep(sunset - transition_duration/2.0, sunset + transition_duration/2.0, t);
    let cycle = sunrise_factor * sunset_factor; // 1 = Day, 0 = Night

    // Colors
    let day_top = vec3<f32>(0.2, 0.6, 1.0);
    let day_bot = vec3<f32>(0.7, 0.9, 1.0);
    
    // Stormy sky modification
    let storm_top = vec3<f32>(0.1, 0.15, 0.2);
    let storm_bot = vec3<f32>(0.2, 0.25, 0.3);
    
    let night_top = vec3<f32>(0.02, 0.02, 0.05); 
    let night_bot = vec3<f32>(0.05, 0.05, 0.1);
    
    let sunset_top = vec3<f32>(0.3, 0.1, 0.2); 
    let sunset_bot = vec3<f32>(0.9, 0.4, 0.1); 

    // Sunset Glow
    let dist_sunrise = abs(t - sunrise);
    let dist_sunset = abs(t - sunset);
    let glow_width = 2.5; 
    let glow_sr = max(0.0, 1.0 - (dist_sunrise / glow_width));
    let glow_ss = max(0.0, 1.0 - (dist_sunset / glow_width));
    let sunset_strength = pow(max(glow_sr, glow_ss), 2.0); 

    // Adjust sky for weather (greyer/darker if raining/snowing)
    var use_day_top = day_top;
    var use_day_bot = day_bot;
    
    if (weather_type != 0u) {
        use_day_top = mix(day_top, storm_top, intensity);
        use_day_bot = mix(day_bot, storm_bot, intensity);
    }

    // Sky Mix
    let base_top = mix(night_top, use_day_top, cycle);
    let base_bot = mix(night_bot, use_day_bot, cycle);
    let current_top = mix(base_top, sunset_top, sunset_strength * (1.0 - intensity)); // Less sunset if stormy
    let current_bot = mix(base_bot, sunset_bot, sunset_strength * (1.0 - intensity));
    let sky_color = mix(current_bot, current_top, y);

    // City Texture
    let city_color = textureSample(t_city, s_city, in.uv);
    
    // Normal & Depth
    let normal_sample = textureSample(t_city_normal, s_city, in.uv).rgb;
    let up_factor = smoothstep(0.55, 0.8, normal_sample.g);
    
    let depth_val = textureSample(t_city_depth, s_city, in.uv).r; // 1.0=Near (Window), 0.0=Far

    // Accumulation Logic (Snow)
    var accumulated_snow = 0.0;
    if (weather_type == 2u) { // Snow
        accumulated_snow = up_factor * intensity * 0.9;
        
        let frost = noise(in.uv * 50.0);
        accumulated_snow += frost * 0.1 * intensity;
    }

    // Wetness Logic (Rain)
    var wetness = 0.0;
    if (weather_type == 1u) {
        wetness = up_factor * intensity;
    }
    
    // Window Lights Logic (Static Emission)
    let win_lights_sample = textureSample(t_window_lights, s_windows, in.uv);
    let win_color = win_lights_sample.rgb;
    let win_mask = max(win_color.r, max(win_color.g, win_color.b));
    
    // Day/Night tint for city
    let city_day_tint = vec3<f32>(1.0, 1.0, 1.0);
    // Darker if stormy
    let storm_tint = vec3<f32>(0.5, 0.5, 0.6);
    let city_night_tint = vec3<f32>(0.02, 0.02, 0.04); 
    
    var target_day_tint = city_day_tint;
    if (weather_type != 0u) {
        target_day_tint = mix(city_day_tint, storm_tint, intensity);
    }
    
    var current_city_tint = mix(city_night_tint, target_day_tint, cycle);
    
    // Apply wetness (darken)
    if (wetness > 0.0) {
        current_city_tint = current_city_tint * (1.0 - wetness * 0.5);
    }
    
    // Apply tint to city texture
    var final_city_rgb = city_color.rgb * current_city_tint;
    
    // Apply Snow Overlay
    if (accumulated_snow > 0.0) {
        let snow_color = vec3<f32>(0.9, 0.95, 1.0);
        // Only apply snow where alpha > 0
        if (city_color.a > 0.1) {
             let snow_night = snow_color * 0.15;
             let snow_val = mix(snow_night, snow_color, cycle);
             final_city_rgb = mix(final_city_rgb, snow_val, accumulated_snow);
        }
    }

    // Window Emission
    // Only visible at night/twilight
    let night_strength = 1.0 - smoothstep(0.1, 0.4, cycle);
    
    var final_color = mix(sky_color, final_city_rgb, city_color.a);

    if (night_strength > 0.0 && win_mask > 0.01) {
         let emission_scale = 0.5 + u_time.emission_strength * 0.5;
         final_color += win_color * night_strength * emission_scale;
         final_color += win_color * night_strength * u_time.bloom_strength * 0.2;
    }

    // Streetlights
    let sl_color = textureSample(t_streetlights, s_city, in.uv);
    let sl_mask = sl_color.a; 
    
    if (night_strength > 0.0 && sl_mask > 0.0) {
        let sl_warmth = vec3<f32>(1.0, 0.9, 0.6); 
        let sl_intensity = sl_mask * night_strength * 2.0; 
        final_color += sl_color.rgb * sl_warmth * sl_intensity;
    }
    
    // Create Weather Particles
    // Use depth to determine if particles should be visible
    // depth_val: 1.0 = Near/foreground, 0.0 = Far/background (sky)
    var weather_color = vec4<f32>(0.0);
    
    // Only draw particles where there's some depth (not pure sky)
    // Particles appear "in the scene" based on depth layers
    let particle_depth_threshold = 0.1; // Minimum depth for particles to appear
    
    if (weather_type == 1u) { // Rain
        // --- Rain Splashes on Ground/Roof (Horizontal surfaces) ---
        // Use normal map to detect horizontal surfaces (high green = up-facing)
        if (up_factor > 0.5 && city_color.a > 0.1) {
            // Animated rain splashes
            let splash_scale = 80.0;
            let splash_pos = in.uv * splash_scale;
            
            // Multiple splash animations offset in time
            for (var sp = 0; sp < 3; sp++) {
                let sp_f = f32(sp);
                let sp_offset = sp_f * 27.3;
                let sp_time = anim_t * 3.0 + sp_f * 2.1;
                
                let splash_cell = floor(splash_pos + sp_offset);
                let splash_rand = hash(splash_cell);
                
                // Splash timing - appears briefly then fades
                let splash_phase = fract(sp_time * 0.5 + splash_rand * 10.0);
                let splash_active = smoothstep(0.0, 0.1, splash_phase) * smoothstep(0.4, 0.1, splash_phase);
                
                if (splash_active > 0.1) {
                    // Circular splash ripple
                    let cell_uv = fract(splash_pos + sp_offset);
                    let dist_center = length(cell_uv - vec2<f32>(0.5));
                    let ripple_radius = splash_phase * 0.4;
                    let ripple = smoothstep(ripple_radius + 0.05, ripple_radius, dist_center) 
                               * smoothstep(ripple_radius - 0.08, ripple_radius - 0.02, dist_center);
                    
                    let splash_bright = ripple * splash_active * intensity * 0.3;
                    weather_color += vec4<f32>(0.8, 0.85, 0.95, splash_bright);
                }
            }
            
            // Puddle shimmer on horizontal surfaces
            let puddle_noise = noise(in.uv * 200.0 + anim_t * vec2<f32>(0.5, 0.3));
            let puddle_shimmer = puddle_noise * up_factor * intensity * 0.1;
            weather_color += vec4<f32>(0.7, 0.8, 0.9, puddle_shimmer);
        }
        
        // --- Falling Rain Streaks ---
        // Multiple layers of rain for parallax depth effect
        for (var layer = 0; layer < 3; layer++) {
            let layer_f = f32(layer);
            
            // Each layer has different properties
            let layer_scale = 1.0 + layer_f * 0.5;
            let layer_speed = 12.0 + layer_f * 4.0;
            let layer_alpha = 0.15 - layer_f * 0.03;
            let layer_offset = layer_f * 31.7;
            
            // Rain parameters
            let num_columns = 150.0 * layer_scale;
            let streak_length = 0.08 / layer_scale;
            
            // Calculate column position
            let col_x = in.uv.x * num_columns + layer_offset;
            let col_id = floor(col_x);
            let col_fract = fract(col_x);
            
            // Use hash for this column to determine if it has rain
            let col_rand = hash(vec2<f32>(col_id, layer_offset));
            
            // Only some columns have rain (density based on intensity)
            let rain_threshold = 1.0 - intensity * 0.7;
            if (col_rand > rain_threshold) {
                // Wind slant
                let slant_offset = wind * 0.15 * in.uv.y;
                
                // Vertical position - falling down
                let fall_speed = layer_speed * (0.8 + col_rand * 0.4);
                let y_pos = in.uv.y - anim_t * fall_speed * 0.1 + col_rand * 10.0;
                let y_mod = fract(y_pos * (3.0 + layer_f));
                
                // Streak shape: thin vertical line
                let streak_width = 0.3 + col_rand * 0.2;
                let x_dist = abs(col_fract - 0.5 - slant_offset);
                let in_streak_x = smoothstep(streak_width * 0.5, streak_width * 0.3, x_dist);
                
                // Vertical extent of streak
                let in_streak_y = smoothstep(0.0, 0.02, y_mod) * smoothstep(streak_length, streak_length * 0.5, y_mod);
                
                let streak = in_streak_x * in_streak_y;
                
                if (streak > 0.01) {
                    // Rain color - slightly blue-white, brighter at night
                    let brightness = 0.6 + (1.0 - cycle) * 0.3;
                    let rain_col = vec3<f32>(0.7, 0.8, 0.95) * brightness;
                    
                    weather_color += vec4<f32>(rain_col, streak * layer_alpha * intensity);
                }
            }
        }
        
    } else if (weather_type == 2u) { // Snow
        let snow_zoom = 40.0; // Finer snowflakes
        let snow_speed = 1.5;
        let uv_snow = in.uv;
        
        // Multiple layers of snow at different depths
        for (var i = 0; i < 3; i++) {
            let layer_f = f32(i);
            let layer_zoom = snow_zoom * (0.5 + layer_f * 0.5); // Varying sizes
            let layer_speed = snow_speed * (0.8 + layer_f * 0.3);
            
            // Swaying effect varies per layer
            let sway = sin(anim_t * (1.0 + layer_f * 0.3) + uv_snow.y * 8.0 + layer_f * 2.0) * 0.15;
            let slant = wind * 0.15 + sway;
            
            // FIXED: Subtract anim_t to make snow fall DOWN
            let snow_pos = vec2<f32>(
                uv_snow.x * layer_zoom + slant * layer_zoom * 0.5 + layer_f * 17.3,
                uv_snow.y * layer_zoom - anim_t * layer_speed // Negative = falling down
            );
            
            let s = noise(snow_pos);
            let threshold = 0.92 - (intensity * 0.08);
            
            if (s > threshold) {
                // Soft circular flakes
                let cell_pos = fract(snow_pos);
                let dist_to_center = length(cell_pos - vec2<f32>(0.5));
                let flake_shape = smoothstep(0.3, 0.1, dist_to_center);
                
                let flake_val = smoothstep(threshold, 1.0, s) * flake_shape;
                
                // Depth-based: snow in foreground is occluded by buildings
                // Layer 0 = far (background snow), Layer 2 = near (foreground snow)  
                let layer_depth = layer_f / 2.0; // 0.0 to 1.0
                let snow_visibility = smoothstep(0.8 - layer_depth * 0.3, 0.3, depth_val);
                
                // Only add snow where it can be seen (sky or distant areas for far layers)
                if (city_color.a < 0.5 || depth_val < (0.7 - layer_depth * 0.2)) {
                    let brightness = 0.8 + layer_f * 0.1; // Far snow slightly dimmer
                    weather_color += vec4<f32>(brightness, brightness, 1.0, flake_val * 0.4 * intensity * snow_visibility);
                }
            }
        }
    }
    
    final_color = mix(final_color, weather_color.rgb, weather_color.a);
    
    // Depth Fog - reduced for rain to prevent washout
    if (weather_type != 0u) {
        var fog_strength = 0.5; // Base fog
        if (weather_type == 1u) {
            fog_strength = 0.25; // Less fog for rain
        }
        let fog_factor = (1.0 - depth_val) * intensity * fog_strength; 
        if (city_color.a > 0.0) {
             final_color = mix(final_color, sky_color, fog_factor);
        }
    }
    
    // Post-process bloom
    if (night_strength > 0.0) {
         let glow_val_tex = textureSample(t_window_glow, s_windows, in.uv).a;
         if (glow_val_tex > 0.01) {
              let glow_color = vec3<f32>(1.0, 0.7, 0.4); 
              let glow_intensity = glow_val_tex * night_strength * u_time.bloom_strength * 0.8;
              final_color += glow_color * glow_intensity;
         }
    }

    return vec4<f32>(final_color, 1.0);
}

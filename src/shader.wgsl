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
    weather_type: u32,
    weather_intensity: f32,
    wind_speed: f32,
    animation_time: f32,
    rain_scale_near: f32,
    rain_scale_far: f32,
    rain_density_far: f32,
    rain_splash_prob: f32,
    street_light_intensity: f32,
    padding: f32,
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

// --- Random Utilities ---

// Integer Hash (PCG-like) - completely avoids float precision/trig artifacts
fn hash_u(v:vec2<u32>) -> f32 {
    var p = v * 1664525u + 1013904223u;
    p.x += p.y * 1664525u;
    p.y += p.x * 1664525u;
    p = p ^ (p >> vec2<u32>(16u, 16u));
    p.x += p.y * 1664525u;
    p.y += p.x * 1664525u;
    p = p ^ (p >> vec2<u32>(16u, 16u));
    return f32(p.x) * (1.0 / 4294967296.0); 
}

// Float hash for rain streaks
fn hash(p: vec2<f32>) -> f32 {
    var p2 = fract(p * vec2<f32>(443.897, 441.423));
    p2 += dot(p2, p2.yx + 19.19);
    return fract(p2.x * p2.y);
}

// Hash function returning vec2 for ripples
fn hash22(p: vec2<f32>) -> vec2<f32> {
    var p3 = fract(vec3<f32>(p.xyx) * vec3<f32>(.1031, .1030, .0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

fn noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    
    let i_u = vec2<u32>(vec2<i32>(i));
    
    return mix(mix(hash_u(i_u + vec2<u32>(0u, 0u)), 
                   hash_u(i_u + vec2<u32>(1u, 0u)), u.x),
               mix(hash_u(i_u + vec2<u32>(0u, 1u)), 
                   hash_u(i_u + vec2<u32>(1u, 1u)), u.x), u.y);
}

// Integer Hash (PCG-like) - returning vec2<f32> for robust 2D noise
fn hash_u2(v: vec2<u32>) -> vec2<f32> {
    var p = v * 1664525u + 1013904223u;
    p.x += p.y * 1664525u;
    p.y += p.x * 1664525u;
    p = p ^ (p >> vec2<u32>(16u, 16u));
    p.x += p.y * 1664525u;
    p.y += p.x * 1664525u;
    p = p ^ (p >> vec2<u32>(16u, 16u));
    return vec2<f32>(p) * (1.0 / 4294967296.0); 
}

// --- FINAL: Animated Stochatic Ripples ---
// Uses Voronoi neighbor check + Rotated Grid + Integer Hash to eliminate all artifacts.
fn rain_ripple_stochastic(uv: vec2<f32>, time: f32, depth: f32, intensity: f32) -> f32 {
    // 1. Grid Setup
    let safe_depth = max(depth, 0.1);
    let scale = 40.0 / safe_depth; 
    
    // 2. BREAK ALIGNMENT: Rotate & Offset
    let c = 0.866;
    let s = 0.5;
    let rot_uv = vec2<f32>(uv.x * c - uv.y * s, uv.x * s + uv.y * c);
    let offset_uv = rot_uv + vec2<f32>(1234.56, 7890.12);
    
    let grid_uv = offset_uv * scale;
    
    let grid_id_i = vec2<i32>(floor(grid_uv));
    let cell_uv = fract(grid_uv);
    
    // 3. Time Windows (Animated)
    let ripple_speed = 3.0;
    let time_val = time * ripple_speed;
    let time_floor = floor(time_val);
    let time_fract = fract(time_val);
    
    var total_splash = 0.0;
    
    // 4. Neighbor Check (3x3)
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let neighbor_offset = vec2<i32>(x, y);
            let neighbor_id_i = grid_id_i + neighbor_offset;
            let neighbor_id_u = vec2<u32>(neighbor_id_i); 
            
            // Hash for this neighbor cell + time bucket to randomize every cycle
            // We use the time_floor to seed the random extraction
            // Multiply time by large primes to separate cycles
            let time_seed = vec2<u32>(u32(time_floor * 12.34), u32(time_floor * 7.13));
            let cell_rand_vec = hash_u2(neighbor_id_u + time_seed);
            
            let random_val = cell_rand_vec.x;
            
            // Probability check
            let spawn_threshold = intensity * 0.15 * u_time.rain_splash_prob; 
            
            if (random_val <= spawn_threshold) {
                // Random position
                let jitter = (cell_rand_vec - 0.5) * 0.8;
                let center = vec2<f32>(f32(x), f32(y)) + vec2<f32>(0.5) + jitter;
                
                let d = length(cell_uv - center);
                
                // Animation
                let life = time_fract; 
                let radius = 0.45 * life;
                let thickness = 0.1 * (1.0 - life);
                
                let ring = smoothstep(radius, radius - thickness, d) * smoothstep(radius - thickness * 2.0, radius - thickness, d);
                let fade = smoothstep(1.0, 0.0, life);
                
                total_splash += ring * fade;
            }
        }
    }
    
    return min(total_splash, 1.0);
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
    let glow_width = 3.5; 
    let glow_sr = max(0.0, 1.0 - (dist_sunrise / glow_width));
    let glow_ss = max(0.0, 1.0 - (dist_sunset / glow_width));
    let sunset_strength = pow(max(glow_sr, glow_ss), 1.5); 

    // Adjust sky for weather
    var use_day_top = day_top;
    var use_day_bot = day_bot;
    
    if (weather_type != 0u) {
        use_day_top = mix(day_top, storm_top, intensity);
        use_day_bot = mix(day_bot, storm_bot, intensity);
    }

    // Sky Mix
    let base_top = mix(night_top, use_day_top, cycle);
    let base_bot = mix(night_bot, use_day_bot, cycle);
    let current_top = mix(base_top, sunset_top * 1.5, sunset_strength * (1.0 - intensity)); 
    let current_bot = mix(base_bot, sunset_bot * 1.3, sunset_strength * (1.0 - intensity));
    let sky_color = mix(current_bot, current_top, y);

    // City Texture
    let city_color = textureSample(t_city, s_city, in.uv);
    
    // Normal & Depth
    let normal_sample = textureSample(t_city_normal, s_city, in.uv).rgb;
    // Green=Up(Y-up world) check
    let up_factor = smoothstep(0.55, 0.8, normal_sample.g) * smoothstep(0.1, 0.2, length(normal_sample));
    
    let depth_val = textureSample(t_city_depth, s_city, in.uv).r; // 1.0=Near, 0.0=Far

    // Accumulation Logic (Snow)
    var accumulated_snow = 0.0;
    if (weather_type == 2u) { 
        accumulated_snow = up_factor * intensity * 0.9;
        let frost = noise(in.uv * 50.0);
        accumulated_snow += frost * 0.1 * intensity;
    }

    // Wetness Logic (Rain)
    var wetness = 0.0;
    if (weather_type == 1u) {
        wetness = up_factor * intensity;
    }
    
    // Window Lights
    let win_lights_sample = textureSample(t_window_lights, s_windows, in.uv);
    let win_color = win_lights_sample.rgb;
    let win_mask = max(win_color.r, max(win_color.g, win_color.b));
    
    // Tint Logic
    let city_day_tint = vec3<f32>(1.0, 1.0, 1.0);
    let storm_tint = vec3<f32>(0.5, 0.5, 0.6);
    let city_night_tint = vec3<f32>(0.015, 0.015, 0.03); // Darker and bluer night
    
    var target_day_tint = city_day_tint;
    if (weather_type != 0u) {
        target_day_tint = mix(city_day_tint, storm_tint, intensity);
    }
    
    var current_city_tint = mix(city_night_tint, target_day_tint, cycle);
    
    // Apply Sunset Tint to City
    // Warm orange glow during sunset
    let sunset_city_tint = vec3<f32>(1.3, 0.9, 0.7); 
    if (sunset_strength > 0.0 && weather_type == 0u) { // Only in clear weather (or reduce intensity in rain)
         // Multiply the current tint by the warm color
         let sunset_mix = mix(vec3<f32>(1.0), sunset_city_tint, sunset_strength);
         current_city_tint = current_city_tint * sunset_mix;
    }
    
    // Apply wetness (darken)
    if (wetness > 0.0) {
        current_city_tint = current_city_tint * (1.0 - wetness * 0.5);
    }
    
    var final_city_rgb = city_color.rgb * current_city_tint;
    
    // Apply Snow Overlay
    if (accumulated_snow > 0.0) {
        let snow_color = vec3<f32>(0.9, 0.95, 1.0);
        if (city_color.a > 0.1) {
             let snow_night = snow_color * 0.15;
             let snow_val = mix(snow_night, snow_color, cycle);
             final_city_rgb = mix(final_city_rgb, snow_val, accumulated_snow);
        }
    }

    // Window Emission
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
        let sl_intensity = sl_mask * night_strength * u_time.street_light_intensity; 
        final_color += sl_color.rgb * sl_warmth * sl_intensity;
    }
    
    // --- Weather Particles (UPDATED) ---
    var weather_color = vec4<f32>(0.0);
    
    if (weather_type == 1u) { // Rain
        let rain_ambient = vec3<f32>(0.15) + vec3<f32>(0.6) * cycle; 
        
        // Boosted light contribution for better visibility - ONLY AT NIGHT
        // We use night_strength to ensure this doesn't glow during the day.
        // Also respect street_light_intensity (default was 2.0 -> 6.0 calc. Ratio 3.0)
        let rain_lights = (win_color * 8.0 + (sl_color.rgb * sl_mask * u_time.street_light_intensity * 3.0)) * night_strength;
        let rain_illumination = rain_ambient + rain_lights;
        
        // Calculate visibility boost based on light intensity
        // If it's bright (under light), make it more opaque
        let light_intensity = length(rain_lights);
        let vis_boost = 1.0 + light_intensity * 0.5;

        // --- 1. Rain Splashes (Stochastic & Linked) ---
        // Only show splashes on upward facing surfaces
        if (up_factor > 0.6 && city_color.a > 0.1) {
            
            // Pass intensity to control probability (link #1)
            // Layer 1: Base
            let r1 = rain_ripple_stochastic(in.uv, anim_t, depth_val, intensity);
            
            // Layer 2: Offset Time (half cycle) & Space
            // Speed 3.0 => Period ~0.33s. Offset ~0.16s.
            let r2 = rain_ripple_stochastic(in.uv + vec2<f32>(5.2, 1.3), anim_t + 0.166, depth_val, intensity);
            
            let ripples = max(r1, r2);
            
            let ripple_brightness = ripples * intensity * 1.2;
            let splash_col = vec3<f32>(0.8, 0.9, 1.0) * rain_illumination;
            
            // Apply visibility boost to splash opacity
            weather_color += vec4<f32>(splash_col, ripple_brightness * vis_boost);
        }
        
        // --- 2. Falling Rain Streaks (Slow/Parallax) ---
        // Increased layers to 4 for better depth
        for (var layer = 0; layer < 4; layer++) {
            let layer_f = f32(layer);
            
            // Depth Integration: Assign virtual depth to layers
            // Layer 0 is closest (High Depth), Layer 3 is farthest (Low Depth)
            // 1.0=Near, 0.0=Far
            let layer_depth = 0.9 - layer_f * 0.2;
            
            // Check occlusion
            // If scene depth > layer depth, scene is closer -> occludes rain
            let depth_diff = layer_depth - depth_val;
            
            // Optimization: Skip if fully occluded
            // Re-enabled
            if (depth_diff < -0.05) {
                continue;
            }
            
            // Soft fade at intersection to avoid hard cuts
            let depth_vis = smoothstep(-0.05, 0.05, depth_diff);
            
            // Tuning: Interpolate scale between near/far based on layer
            // Layer 0 = Near, Layer 3 = Far
            // mix(near_scale, far_scale, layer / 3.0)
            let scale_mix = layer_f * 0.333;
            let layer_scale = mix(u_time.rain_scale_near, u_time.rain_scale_far, scale_mix);
            
            let layer_speed = 15.0 + layer_f * 5.0;
            let layer_alpha = 0.06 - layer_f * 0.01; 
            let layer_offset = layer_f * 57.1;
            
            // Rain parameters
            // Density boost: Base 140. Add extra multiplier for far layers.
            // density_factor changes for far layers (layer_f > 0)
            let density_mult = 1.0 + layer_f * (u_time.rain_density_far - 1.0) * 0.333;
            let num_columns = 140.0 * layer_scale * density_mult;
            
            let streak_length = 0.1 / layer_scale;
            
            // Calculate column position
            let col_x = in.uv.x * num_columns + layer_offset;
            let col_id = floor(col_x);
            let col_fract = fract(col_x);
            
            // Use hash for this column to determine if it has rain
            let col_rand = hash(vec2<f32>(col_id, layer_offset));
            
            // Only some columns have rain, linked to intensity (link #2)
            let rain_threshold = 1.0 - intensity * 0.5;
            
            if (col_rand > rain_threshold) {
                // Wind slant
                let slant_offset = wind * 0.15 * in.uv.y;
                
                // Vertical position - falling down
                let fall_speed = layer_speed * (0.9 + col_rand * 0.2);
                let y_pos = in.uv.y - anim_t * fall_speed * 0.1 + col_rand * 100.0;
                let y_mod = fract(y_pos);
                
                // Streak shape
                let streak_width = 0.2 + col_rand * 0.3;
                let x_dist = abs(col_fract - 0.5 - slant_offset);
                let in_streak_x = smoothstep(streak_width * 0.5, streak_width * 0.2, x_dist);
                
                // Vertical extent
                let in_streak_y = smoothstep(0.0, 0.05, y_mod) * smoothstep(streak_length, streak_length * 0.8, y_mod);
                
                let streak = in_streak_x * in_streak_y;
                
                if (streak > 0.01) {
                    let rain_col = vec3<f32>(0.75, 0.85, 1.0) * rain_illumination;
                    // Apply depth visibility & light boost
                    weather_color += vec4<f32>(rain_col, streak * layer_alpha * intensity * depth_vis * vis_boost);
                }
            }
        }
        
    } else if (weather_type == 2u) { // Snow
        let snow_zoom = 40.0; 
        let snow_speed = 1.5;
        let uv_snow = in.uv;
        
        for (var i = 0; i < 3; i++) {
            let layer_f = f32(i);
            let layer_zoom = snow_zoom * (0.5 + layer_f * 0.5); 
            let layer_speed = snow_speed * (0.8 + layer_f * 0.3);
            
            let sway = sin(anim_t * (1.0 + layer_f * 0.3) + uv_snow.y * 8.0 + layer_f * 2.0) * 0.15;
            let slant = wind * 0.15 + sway;
            
            let snow_pos = vec2<f32>(
                uv_snow.x * layer_zoom + slant * layer_zoom * 0.5 + layer_f * 17.3,
                uv_snow.y * layer_zoom - anim_t * layer_speed 
            );
            
            let s = noise(snow_pos);
            let threshold = 0.92 - (intensity * 0.08);
            
            if (s > threshold) {
                let cell_pos = fract(snow_pos);
                let dist_to_center = length(cell_pos - vec2<f32>(0.5));
                let flake_shape = smoothstep(0.3, 0.1, dist_to_center);
                let flake_val = smoothstep(threshold, 1.0, s) * flake_shape;
                
                let layer_depth = layer_f / 2.0; 
                let snow_visibility = smoothstep(0.8 - layer_depth * 0.3, 0.3, depth_val);
                
                if (city_color.a < 0.5 || depth_val < (0.7 - layer_depth * 0.2)) {
                    let brightness = 0.8 + layer_f * 0.1; 
                    weather_color += vec4<f32>(brightness, brightness, 1.0, flake_val * 0.4 * intensity * snow_visibility);
                }
            }
        }
    }
    
    final_color = mix(final_color, weather_color.rgb, weather_color.a);
    
    // Depth Fog
    if (weather_type != 0u) {
        var fog_strength = 0.5; 
        if (weather_type == 1u) {
            fog_strength = 0.25; 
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
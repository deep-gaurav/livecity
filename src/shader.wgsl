struct VertexInput {
    @builtin(vertex_index) vertex_index: u32,
};

struct VertexOutput {
    @builtin(position) clip_position: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) frame_uv: vec2<f32>,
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
    snow_speed: f32,
    snow_scale: f32,
    snow_density: f32,
    fog_density: f32,
    screen_width: f32,
    screen_height: f32,
    // New: Alignment (0.0 = Left, 0.5 = Center, 1.0 = Right)
    align_x: f32, 
    frame_x: f32,
    city_x: f32,
    gyro_x: f32,
    gyro_y: f32,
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
@group(0) @binding(9)
var t_frame: texture_2d<f32>;

@vertex
fn vs_main(in: VertexInput) -> VertexOutput {
    var out: VertexOutput;
    // 0: (-1, -1), 1: (3, -1), 2: (-1, 3)
    let uv = vec2<f32>(f32((in.vertex_index << 1u) & 2u), f32(in.vertex_index & 2u));
    out.clip_position = vec4<f32>(uv * 2.0 - 1.0, 0.0, 1.0);
    
    // Aspect Ratio Correction (Cover Mode)
    var base_uv = vec2<f32>(uv.x, 1.0 - uv.y);
    
    let screen_w = u_time.screen_width;
    let screen_h = u_time.screen_height;
    
    // Avoid division by zero
    if (screen_w > 0.0 && screen_h > 0.0) {
        let screen_aspect = screen_w / screen_h;
        let image_aspect = 1.7777; // 16.0 / 9.0
        
        var scale = vec2<f32>(1.0, 1.0);
        
        if (screen_aspect < image_aspect) {
            // Screen is taller than image (e.g. Portrait)
            // We match Height, and horizontal UVs need crop.
            scale.x = screen_aspect / image_aspect;
            
            // Apply scale
            // UV range becomes [0 + offset, scale.x + offset] instead of [0, 1] essentially
            // But we do it by transforming standard [0,1] UVs
            
            // 1. Center logic: out.uv.x = (base_uv.x - 0.5) * scale.x + 0.5;
            
            // 2. Alignment Logic:
            // The visible width in UV space is `scale.x` (e.g. 0.5).
            // Total width is 1.0. 
            // We have free space of (1.0 - scale.x).
            // We slide the window based on align_x.
            
            // When base_uv.x = 0 (Left of Screen), we want texture_uv = start_offset
            // When base_uv.x = 1 (Right of Screen), we want texture_uv = start_offset + scale.x
            
            let visible_width = scale.x; // e.g., 0.5625 for 9:16 screen on 16:9 img
            let empty_space = 1.0 - visible_width;
            
            // align_x=0 -> offset=0
            // align_x=1 -> offset=empty_space
            
            // Dampen City movement (User Request: "move frame much more than city")
            // Dampen City movement (User Request: "move frame much more than city")
            // We mix simulated scroll (align_x) and manual offset (city_x)
            // Manual adjustment city_x should be additive or replace dampening?
            // "adjustment" implies offset.
            let city_align = clamp(mix(0.5, u_time.align_x, 0.15) + (u_time.city_x - 0.5), 0.0, 1.0); 
            let offset_x = empty_space * city_align;
            
            out.uv.x = offset_x + base_uv.x * visible_width;
            out.uv.y = base_uv.y; // Height matches
            
        } else {
            // Screen is wider than image
            // We match Width, so we scale Height (UV y) to zoom in.
            // Alignment usually only relevant x-axis for this wallpaper, vertical we keep centered
            scale.y = image_aspect / screen_aspect;
            out.uv.x = base_uv.x;
            out.uv.y = (base_uv.y - 0.5) * scale.y + 0.5;
        }
        

        
    } else {
        out.uv = base_uv;
    }

    // --- Parallax Logic ---
    // out.uv is now the "base" UV for the City (background).
    // We want to add Gyro offset to it.
    // Gyro moves the Background in the opposite direction of the tilt to create depth.
    let parallax_strength = 0.02;
    out.uv += vec2<f32>(u_time.gyro_x, -u_time.gyro_y) * parallax_strength;

    // --- Frame UV Logic ---
    // The frame is relatively static but adjustable.
    // We derive frame_uv from the 'centered' screen projection, not the swiped one.
    // Assuming we want the frame to cover the screen.
    // We basically repeat the aspect ratio logic but use `frame_x` instead of `align_x`.
    
    // Simplification: Just reuse the same aspect logic, but calculate offset using frame_x
    // if we are in crop mode.
    
    out.frame_uv = out.uv; // Default

    // screen_w/h already defined above

    if (screen_w > 0.0 && screen_h > 0.0) {
        let screen_aspect = screen_w / screen_h;
        let image_aspect = 1.7777; // 16:9
        
        var base_uv_frame = vec2<f32>(uv.x, 1.0 - uv.y); // Raw UV 0..1
        
        if (screen_aspect < image_aspect) {
            // Portrait/Taller: Width crop
             let scale_x = screen_aspect / image_aspect;
             let visible_width = scale_x;
             let empty_space = 1.0 - visible_width;
             
             // Use align_x for "movement" (Full) + frame_x for "tweak"
             let combined_align = clamp(u_time.align_x + (u_time.frame_x - 0.5), 0.0, 1.0);
             let offset_x = empty_space * combined_align;
             
             out.frame_uv.x = offset_x + base_uv_frame.x * visible_width;
             out.frame_uv.y = base_uv_frame.y;
             
        } else {
            // Wider: Height crop (zoom)
            let scale_y = image_aspect / screen_aspect;
            out.frame_uv.x = base_uv_frame.x;
            out.frame_uv.y = (base_uv_frame.y - 0.5) * scale_y + 0.5;
        }
    }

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
    let safe_depth = clamp(depth, 0.0, 1.0); // Depth 1=Near, 0=Far
    
    // Perspective Scaling:
    // Near (1.0) -> rain_scale_near (e.g. 5.0 = Large features)
    // Far (0.0) -> rain_scale_far (e.g. 60.0 = Small features)
    let scale = mix(u_time.rain_scale_far, u_time.rain_scale_near, safe_depth);
    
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
            // Density increases with distance (foreshortening)
            // Near = 1.0, Far = rain_density_far (e.g. 5.0)
            let density_factor = mix(u_time.rain_density_far, 1.0, safe_depth);
            let spawn_threshold = intensity * 0.15 * u_time.rain_splash_prob * density_factor; 
            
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
    
    // Shared Lighting for Weather (Rain & Snow)
    let w_ambient = vec3<f32>(0.15) + vec3<f32>(0.6) * cycle; 
    
    // Boosted light contribution for better visibility - ONLY AT NIGHT
    // We use night_strength to ensure this doesn't glow during the day.
    let w_lights = (win_color * 8.0 + (sl_color.rgb * sl_mask * u_time.street_light_intensity * 3.0)) * night_strength;
    let w_illumination = w_ambient + w_lights;
    
    // Calculate visibility boost based on light intensity
    let w_light_intensity = length(w_lights);
    let w_vis_boost = 1.0 + w_light_intensity * 0.5;
    
    if (weather_type == 1u) { // Rain
    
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
            let splash_col = vec3<f32>(0.8, 0.9, 1.0) * w_illumination;
            
            // Apply visibility boost to splash opacity
            weather_color += vec4<f32>(splash_col, ripple_brightness * w_vis_boost);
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
            if (depth_diff < -0.05) {
                continue;
            }
            
            // Soft fade at intersection to avoid hard cuts
            let depth_vis = smoothstep(-0.05, 0.05, depth_diff);
            
            // Tuning: Interpolate scale between near/far based on layer
            let scale_mix = layer_f * 0.333;
            let layer_scale = mix(u_time.rain_scale_near, u_time.rain_scale_far, scale_mix);
            
            let layer_speed = 15.0 + layer_f * 5.0;
            let layer_alpha = 0.06 - layer_f * 0.01; 
            let layer_offset = layer_f * 57.1;
            
            // Rain parameters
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
                    let rain_col = vec3<f32>(0.75, 0.85, 1.0) * w_illumination;
                    // Apply depth visibility & light boost
                    weather_color += vec4<f32>(rain_col, streak * layer_alpha * intensity * depth_vis * w_vis_boost);
                }
            }
        }
        
    } else if (weather_type == 2u) { // Snow
        let snow_base_scale = 30.0 / u_time.snow_scale; 
        let snow_uv = in.uv;
        
        // 4 Layers for depth
        for (var i = 0; i < 4; i++) {
            let layer_f = f32(i);
            
            // Layer Depth: 0=Close (0.9), 3=Far (0.3)
            let layer_depth = 0.9 - layer_f * 0.2;
            
            // Occlusion Check
            let depth_diff = layer_depth - depth_val;
            if (depth_diff < -0.05) { continue; }
            let depth_vis = smoothstep(-0.05, 0.05, depth_diff);
            
            // Layer Params
            let layer_scale = snow_base_scale * (0.6 + layer_f * 0.4); 
            // Far layers move slower visually (parallax) but base speed is slow
            let layer_speed = (1.5 + layer_f * 0.5) * u_time.snow_speed; 
            
            // Sway (Sinusoidal)
            // Different frequency/phase per layer
            let sway = sin(anim_t * (0.5 + layer_f * 0.2) + snow_uv.y * (4.0 + layer_f) + layer_f * 13.0) * 0.2;
            let wind_offset = wind * 0.2 + sway;
            
            // Position
            let p_x = snow_uv.x * layer_scale + wind_offset + layer_f * 17.3;
            let p_y = snow_uv.y * layer_scale - anim_t * layer_speed;
            
            let p = vec2<f32>(p_x, p_y);
            let cell = floor(p);
            
            // Noise/Random for flake
            let n = noise(p);
            let threshold = 0.93 - (intensity * 0.07 * u_time.snow_density); 
            
            if (n > threshold) {
                let local_uv = fract(p);
                let center_dist = length(local_uv - vec2<f32>(0.5));
                
                // Soft round flake
                let flake = smoothstep(0.4, 0.1, center_dist);
                let alpha = smoothstep(threshold, 1.0, n) * flake;
                
                if (alpha > 0.01) {
                    let snow_col = vec3<f32>(0.95, 0.98, 1.0) * w_illumination;
                    // Brightness varies slightly by layer
                    let layer_brightness = 1.0 - layer_f * 0.1;
                    
                    weather_color += vec4<f32>(snow_col * layer_brightness, alpha * intensity * depth_vis * w_vis_boost);
                }
            }
        }
    }
    
    final_color = mix(final_color, weather_color.rgb, weather_color.a);
    
    // Depth Fog (Standalone)
    let fog_base = u_time.fog_density;
    // Optional: Add extra fog from weather intensity if desired, or just trust the manual slider + base weather fog?
    // User asked to make it standalone. Let's make it additive? 
    // "fog can happen without snow or rain" -> So base fog is u_time.fog_density.
    // If raining, maybe we want more? 
    // Let's just use fog_density primarily as requested.
    
    let fog_dist_factor = (1.0 - depth_val); // 0 near, 1 far
    let fog_factor = clamp(fog_dist_factor * fog_base, 0.0, 1.0);
    
    if (city_color.a > 0.0 && fog_factor > 0.0) {
         final_color = mix(final_color, sky_color, fog_factor);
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

    // --- Frame Overlay ---
    let frame_col = textureSample(t_frame, s_city, in.frame_uv);
    // Assuming frame has alpha channel
    final_color = mix(final_color, frame_col.rgb, frame_col.a);

    return vec4<f32>(final_color, 1.0);
}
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
var t_window_data: texture_2d<f32>;
@group(0) @binding(4)
var t_window_glow: texture_2d<f32>;
@group(0) @binding(5)
var s_windows: sampler;
@group(0) @binding(6)
var t_streetlights: texture_2d<f32>;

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
fn random(uv: vec2<f32>) -> f32 {
    return fract(sin(dot(uv, vec2<f32>(12.9898, 78.233))) * 43758.5453);
}

@fragment
fn fs_main(in: VertexOutput) -> @location(0) vec4<f32> {
    let t = u_time.time; // 0..24
    let sunrise = u_time.sunrise;
    let sunset = u_time.sunset;
    let y = in.uv.y;

    // Calculate Day/Night Factor 
    let transition_duration = 2.0; 
    let sunrise_factor = smoothstep(sunrise - transition_duration/2.0, sunrise + transition_duration/2.0, t);
    let sunset_factor = 1.0 - smoothstep(sunset - transition_duration/2.0, sunset + transition_duration/2.0, t);
    let cycle = sunrise_factor * sunset_factor; // 1 = Day, 0 = Night

    // Colors
    let day_top = vec3<f32>(0.2, 0.6, 1.0);
    let day_bot = vec3<f32>(0.7, 0.9, 1.0);
    let night_top = vec3<f32>(0.05, 0.05, 0.1); 
    let night_bot = vec3<f32>(0.1, 0.1, 0.2);
    
    let sunset_top = vec3<f32>(0.3, 0.1, 0.2); 
    let sunset_bot = vec3<f32>(0.9, 0.4, 0.1); 

    // Sunset Glow
    let dist_sunrise = abs(t - sunrise);
    let dist_sunset = abs(t - sunset);
    let glow_width = 2.5; 
    let glow_sr = max(0.0, 1.0 - (dist_sunrise / glow_width));
    let glow_ss = max(0.0, 1.0 - (dist_sunset / glow_width));
    let sunset_strength = pow(max(glow_sr, glow_ss), 2.0); 

    // Sky Mix
    let base_top = mix(night_top, day_top, cycle);
    let base_bot = mix(night_bot, day_bot, cycle);
    let current_top = mix(base_top, sunset_top, sunset_strength);
    let current_bot = mix(base_bot, sunset_bot, sunset_strength);
    let sky_color = mix(current_bot, current_top, y);

    // City Texture
    let city_color = textureSample(t_city, s_city, in.uv);
    
    // Window Lights Logic (Calculated early for tinting)
    let win_data = textureSample(t_window_data, s_windows, in.uv);
    let win_mask = win_data.a;
    
    var final_intensity = 0.0;
    var light_color = vec3<f32>(1.0, 0.75, 0.5);

    if (win_mask > 0.01) {
        let seed = win_data.r;
        let offset = win_data.g;
        
        let trigger_threshold = 0.1 + offset * 0.3;
        let night_strength = 1.0 - smoothstep(trigger_threshold - 0.1, trigger_threshold + 0.1, cycle);
        
        if (night_strength > 0.0) {
            let base_flicker = sin(t * (1.0 + seed) + seed * 100.0) * 0.05 + 0.95;
            let time_block = floor(t / 3.0 + seed * 10.0);
            let time_rand = random(vec2<f32>(time_block, seed));
            
            var active_flicker = 1.0;
            let force_trigger = u_time.flicker_trigger > 0u;
            
            if (time_rand > 0.95 || force_trigger) {
                let noise = random(vec2<f32>(floor(t * 20.0), seed));
                active_flicker = smoothstep(0.2, 0.8, noise);
            }

            let is_occupied = step(0.15, seed);
            final_intensity = base_flicker * active_flicker * is_occupied * night_strength;
        }
    }

    // Day/Night Tinting for NON-window areas
    let city_day_tint = vec3<f32>(1.0, 1.0, 1.0);
    let city_night_tint = vec3<f32>(0.15, 0.15, 0.2); 
    var current_city_tint = mix(city_night_tint, city_day_tint, cycle);
    
    // Calculate how "active" this pixel is as a window light (0.0 to 1.0)
    let window_active_factor = final_intensity * win_mask;
    
    // Apply base night/day tint to non-window areas
    let tinted_city_color = city_color.rgb * current_city_tint;
    
    // For lit windows: create TRANSPARENCY like streetlight beams
    // 1. Reduce city texture opacity in window areas (let glow show through)
    // 2. Add warm glow additively
    
    // Window transparency: when window_active_factor is high, reduce city "solidity"
    let window_transparency = window_active_factor * 0.7; // How much to "see through"
    let effective_city_alpha = city_color.a * (1.0 - window_transparency);
    
    // Blend sky with the tinted city, using reduced alpha for windows
    var final_color = mix(sky_color, tinted_city_color, effective_city_alpha);
    
    // Now ADD warm window glow on top (like streetlight beams)
    // This is purely additive, creating the glowing transparent effect
    let emission_scale = 0.3 + u_time.emission_strength * 0.15;
    let window_glow = light_color * window_active_factor * emission_scale;
    final_color += window_glow;

    // Streetlights
    let sl_color = textureSample(t_streetlights, s_city, in.uv);
    let sl_mask = sl_color.a; 
    
    let global_night = 1.0 - smoothstep(0.1, 0.4, cycle);
    if (global_night > 0.0 && sl_mask > 0.0) {
        let sl_warmth = vec3<f32>(1.0, 0.9, 0.6); 
        let sl_intensity = sl_mask * global_night * 2.0; 
        final_color += sl_color.rgb * sl_warmth * sl_intensity;
    }

    // Additive glow for the glass surface - more pronounced for visible lighting effect
    let glass_glow = light_color * window_active_factor * u_time.emission_strength * 0.4;
    final_color += glass_glow;
    
    // Baked Glow (Bloom) from pre-rendered glow texture
    if (global_night > 0.0) {
        let glow_val_tex = textureSample(t_window_glow, s_windows, in.uv).a;
        if (glow_val_tex > 0.01) {
             let glow_color = vec3<f32>(1.0, 0.7, 0.4); // Soft warm orange
             // Bloom strength has more effect, scaled for visibility
             let glow_intensity = glow_val_tex * global_night * (u_time.bloom_strength * 2.0 + 0.3);
             final_color += glow_color * glow_intensity;
        }
    }

    return vec4<f32>(final_color, 1.0);
}

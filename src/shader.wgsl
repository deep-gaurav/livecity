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
var t_window_lights: texture_2d<f32>;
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

    // Sky Mix
    let base_top = mix(night_top, day_top, cycle);
    let base_bot = mix(night_bot, day_bot, cycle);
    let current_top = mix(base_top, sunset_top, sunset_strength);
    let current_bot = mix(base_bot, sunset_bot, sunset_strength);
    let sky_color = mix(current_bot, current_top, y);

    // City Texture
    let city_color = textureSample(t_city, s_city, in.uv);
    
    // Window Lights Logic (Static Emission)
    let win_lights_sample = textureSample(t_window_lights, s_windows, in.uv);
    // Assuming the texture is RGB where bright pixels are windows.
    // Use the max channel or luminance as mask, or just use the color directly.
    let win_color = win_lights_sample.rgb;
    let win_mask = max(win_color.r, max(win_color.g, win_color.b));
    
    // Day/Night tint for city
    let city_day_tint = vec3<f32>(1.0, 1.0, 1.0);
    let city_night_tint = vec3<f32>(0.02, 0.02, 0.04); 
    var current_city_tint = mix(city_night_tint, city_day_tint, cycle);
    
    // Apply tint to city texture
    let tinted_city_color = city_color.rgb * current_city_tint;
    
    // Window Emission
    // Only visible at night/twilight
    let night_strength = 1.0 - smoothstep(0.1, 0.4, cycle);
    
    var final_color = mix(sky_color, tinted_city_color, city_color.a);

    if (night_strength > 0.0 && win_mask > 0.01) {
         let emission_scale = 0.5 + u_time.emission_strength * 0.5;
         // Additive blending for window lights
         // Using the color from the texture itself (warm/cold variation if present in asset)
         final_color += win_color * night_strength * emission_scale;
         
         // Optional: Slight bloom/glow (simulated)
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
    
    // Baked Glow (Bloom) from pre-rendered glow texture (t_window_glow)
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


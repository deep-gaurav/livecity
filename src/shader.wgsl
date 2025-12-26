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
    padding: f32,
};

@group(0) @binding(0)
var<uniform> u_time: TimeUniform;
@group(0) @binding(1)
var t_city: texture_2d<f32>;
@group(0) @binding(2)
var s_city: sampler;

@vertex
fn vs_main(in: VertexInput) -> VertexOutput {
    var out: VertexOutput;
    // 0: (-1, -1), 1: (3, -1), 2: (-1, 3)
    let uv = vec2<f32>(f32((in.vertex_index << 1u) & 2u), f32(in.vertex_index & 2u));
    out.clip_position = vec4<f32>(uv * 2.0 - 1.0, 0.0, 1.0);
    out.uv = vec2<f32>(uv.x, 1.0 - uv.y); 
    return out;
}

@fragment
fn fs_main(in: VertexOutput) -> @location(0) vec4<f32> {
    let t = u_time.time; // 0..24
    let sunrise = u_time.sunrise;
    let sunset = u_time.sunset;
    let y = in.uv.y;

    // Calculate Day/Night Factor (0.0 = Night, 1.0 = Day)
    // We want a smooth transition around sunrise and sunset.
    let transition_duration = 2.0; // Hours
    
    // Smoothstep ensures 0..1 transition
    let sunrise_factor = smoothstep(sunrise - transition_duration/2.0, sunrise + transition_duration/2.0, t);
    let sunset_factor = 1.0 - smoothstep(sunset - transition_duration/2.0, sunset + transition_duration/2.0, t);
    
    // Combine: Day is when BOTH sunrise happened AND sunset hasn't fully happened.
    let cycle = sunrise_factor * sunset_factor; 

    // Sunset Glow Factor (Peak at sunrise and sunset)
    // We want a spike at sunrise and a spike at sunset.
    let sunrise_glow = 1.0 - abs(sunrise_factor * 2.0 - 1.0); // Simple Bell-ish shape derived from smoothstep?? 
    // Actually, simple distance check is easier:
    let dist_sunrise = abs(t - sunrise);
    let dist_sunset = abs(t - sunset);
    let glow_width = 2.5; 
    
    let glow_sr = max(0.0, 1.0 - (dist_sunrise / glow_width));
    let glow_ss = max(0.0, 1.0 - (dist_sunset / glow_width));
    let sunset_strength = pow(max(glow_sr, glow_ss), 2.0); // Sharpen
    
    // Colors
    let day_top = vec3<f32>(0.2, 0.6, 1.0);
    let day_bot = vec3<f32>(0.7, 0.9, 1.0);
    let night_top = vec3<f32>(0.05, 0.05, 0.1); 
    let night_bot = vec3<f32>(0.1, 0.1, 0.2);
    
    let sunset_top = vec3<f32>(0.3, 0.1, 0.2); // Purple-ish
    let sunset_bot = vec3<f32>(0.9, 0.4, 0.1); // Orange

    // Mix Night -> Day
    let base_top = mix(night_top, day_top, cycle);
    let base_bot = mix(night_bot, day_bot, cycle);
    
    // Apply Sunset Glow
    let current_top = mix(base_top, sunset_top, sunset_strength);
    let current_bot = mix(base_bot, sunset_bot, sunset_strength);
    
    let sky_color = mix(current_bot, current_top, y);

    // City Texture
    let city_color = textureSample(t_city, s_city, in.uv);
    
    // Day/Night Tinting for City
    // Darken the city at night, maybe add a slight blue tint
    let city_day_tint = vec3<f32>(1.0, 1.0, 1.0);
    // Dark blue-ish grey at night
    let city_night_tint = vec3<f32>(0.05, 0.05, 0.1); 
    
    let current_city_tint = mix(city_night_tint, city_day_tint, cycle);
    let lit_city_color = city_color.rgb * current_city_tint;

    // Mix city over sky based on alpha
    let final_color = mix(sky_color, lit_city_color, city_color.a);
    // let final_color = mix(sky_color, city_color.rgb, city_color.a);

    return vec4<f32>(final_color, 1.0);
}

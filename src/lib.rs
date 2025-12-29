use wgpu::util::DeviceExt;
use winit::window::Window;

#[cfg(target_os = "android")]
mod android;

#[repr(C)]
#[derive(Copy, Clone, Debug, bytemuck::Pod, bytemuck::Zeroable)]
struct TimeUniform {
    time: f32,    // 0..24
    sunrise: f32, // e.g. 6.0
    sunset: f32,  // e.g. 18.0
    emission_strength: f32,
    bloom_strength: f32,
    flicker_trigger: u32,
    weather_type: u32,      // 0=Clear, 1=Rain, 2=Snow
    weather_intensity: f32, // 0.0..1.0
    wind_speed: f32,        // e.g. 0.5
    animation_time: f32,    // Continually increasing seconds
    // New parameters (Replacing padding)
    drop_scale_near: f32,
    drop_scale_far: f32,
    drop_density: f32,
    splash_scale_near: f32,
    splash_scale_far: f32,
    splash_prob: f32,
    street_light_intensity: f32, // Intensity of street lights
    snow_speed: f32,
    snow_scale: f32,
    snow_density: f32,
    fog_density: f32,
    screen_width: f32,
    screen_height: f32,
    align_x: f32, // 0.0..1.0
    frame_x: f32, // Offset for frame

    city_x: f32, // Offset for city
    gyro_x: f32, // Gyro input X
    gyro_y: f32, // Gyro input Y
    _pad_city: u32,
}

#[cfg(target_os = "android")]
use ndk::native_window::NativeWindow;

pub struct State {
    surface: wgpu::Surface<'static>,
    device: wgpu::Device,
    queue: wgpu::Queue,
    config: wgpu::SurfaceConfiguration,
    pub size: winit::dpi::PhysicalSize<u32>,
    render_pipeline: wgpu::RenderPipeline,
    time_buffer: wgpu::Buffer,
    time_bind_group: wgpu::BindGroup,
    #[allow(dead_code)]
    city_texture: Texture,
    #[allow(dead_code)]
    win_lights_texture: Texture,
    #[allow(dead_code)]
    win_glow_texture: Texture,
    #[allow(dead_code)]
    city_normal_texture: Texture,
    #[allow(dead_code)]
    city_depth_texture: Texture,
    #[allow(dead_code)]
    frame_texture: Texture,

    // Egui
    egui_platform: Option<egui_winit::State>,
    egui_renderer: Option<egui_wgpu::Renderer>,
    egui_context: Option<egui::Context>,

    // State variables
    time_val: f32, // 0..24
    sunrise_val: f32,
    sunset_val: f32,
    emission_strength: f32,
    bloom_strength: f32,
    flicker_trigger: bool,
    weather_type: u32,

    #[cfg(target_os = "android")]
    pub android_window: Option<NativeWindow>,
    weather_intensity: f32,
    wind_speed: f32,

    // Alignment
    align_x: f32,
    frame_x: f32,
    city_x: f32,
    gyro_x: f32,
    gyro_y: f32,
    target_gyro_x: f32,
    target_gyro_y: f32,

    // Rain Drops
    drop_scale_near: f32,
    drop_scale_far: f32,
    drop_density: f32,

    // Rain Splashes
    splash_scale_near: f32,
    splash_scale_far: f32,
    splash_prob: f32,

    street_light_intensity: f32,

    // Snow Tuning
    snow_speed: f32,
    snow_scale: f32,
    snow_density: f32,

    fog_density: f32,

    // Animation
    start_time: std::time::Instant,
}

impl State {
    pub async fn new(
        instance: wgpu::Instance,
        surface: wgpu::Surface<'static>,
        width: u32,
        height: u32,
        window: Option<&Window>,
    ) -> Self {
        let size = winit::dpi::PhysicalSize::new(width, height);

        let adapter = instance
            .request_adapter(&wgpu::RequestAdapterOptions {
                power_preference: wgpu::PowerPreference::default(),
                compatible_surface: Some(&surface),
                force_fallback_adapter: false,
            })
            .await
            .unwrap();

        let (device, queue) = adapter
            .request_device(
                &wgpu::DeviceDescriptor {
                    label: None,
                    required_features: wgpu::Features::FLOAT32_FILTERABLE,
                    required_limits: wgpu::Limits::default(),
                },
                None, // Trace path
            )
            .await
            .unwrap();

        let surface_caps = surface.get_capabilities(&adapter);
        let surface_format = surface_caps
            .formats
            .iter()
            .copied()
            .find(|f| f.is_srgb())
            .unwrap_or(surface_caps.formats[0]);

        let config = wgpu::SurfaceConfiguration {
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            format: surface_format,
            width: size.width,
            height: size.height,
            present_mode: surface_caps.present_modes[0],
            alpha_mode: surface_caps.alpha_modes[0],
            view_formats: vec![],
            desired_maximum_frame_latency: 2,
        };
        surface.configure(&device, &config);

        // Egui Setup
        let (egui_context, egui_platform, egui_renderer) = if let Some(window) = window {
            let egui_context = egui::Context::default();
            let egui_viewport_id = egui_context.viewport_id();
            let egui_platform = egui_winit::State::new(
                egui_context.clone(),
                egui_viewport_id,
                &window,
                Some(window.scale_factor() as f32),
                None,
            );
            let egui_renderer = egui_wgpu::Renderer::new(&device, surface_format, None, 1);
            (Some(egui_context), Some(egui_platform), Some(egui_renderer))
        } else {
            (None, None, None)
        };

        // Shader
        let shader = device.create_shader_module(wgpu::include_wgsl!("shader.wgsl"));

        // Uniforms
        let time_val = 12.0;
        let sunrise_val = 6.0;
        let sunset_val = 18.0;

        let emission_strength = 0.5;
        let bloom_strength = 0.3;
        let flicker_trigger = false;

        // Weather defaults
        let weather_type = 0; // Clear
        let weather_intensity = 0.0;
        let wind_speed = 0.2;
        let animation_time = 0.0;

        // Rain defaults (Decoupled)
        let drop_scale_near = 2.0;
        let drop_scale_far = 1.0;
        let drop_density = 3.0;

        let splash_scale_near = 10.0;
        let splash_scale_far = 100.0;
        let splash_prob = 0.05;

        let street_light_intensity = 0.7;

        let snow_speed = 2.6;
        let snow_scale = 1.0;
        let snow_density = 1.4;

        let fog_density = 0.5;
        let align_x = 0.5; // Center default

        let time_uniform = TimeUniform {
            time: time_val,
            sunrise: sunrise_val,
            sunset: sunset_val,
            emission_strength,
            bloom_strength,
            flicker_trigger: 0,
            weather_type,
            weather_intensity,
            wind_speed,
            animation_time,
            drop_scale_near,
            drop_scale_far,
            drop_density,
            splash_scale_near,
            splash_scale_far,
            splash_prob,
            street_light_intensity,
            snow_speed,
            snow_scale,
            snow_density,
            fog_density,
            screen_width: size.width as f32,
            screen_height: size.height as f32,
            align_x,
            frame_x: 0.0,
            city_x: 0.0,
            gyro_x: 0.0,
            gyro_y: 0.0,
            _pad_city: 0,
        };
        let time_buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("Time Buffer"),
            contents: bytemuck::cast_slice(&[time_uniform]),
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
        });

        // Load Textures
        let city_bytes = include_bytes!("../assets/city.png");
        let city_texture = Texture::from_bytes(&device, &queue, city_bytes, "city.png").unwrap();

        let win_lights_bytes = include_bytes!("../assets/window_lights.png");
        let win_lights_texture =
            Texture::from_bytes(&device, &queue, win_lights_bytes, "window_lights.png").unwrap();

        let win_glow_bytes = include_bytes!("../assets/windows_glow.png");
        let win_glow_texture =
            Texture::from_bytes(&device, &queue, win_glow_bytes, "windows_glow.png").unwrap();

        let street_lights_bytes = include_bytes!("../assets/street_lights.png");
        let street_lights_texture =
            Texture::from_bytes(&device, &queue, street_lights_bytes, "street_lights.png").unwrap();

        let city_normal_bytes = include_bytes!("../assets/city_normal.exr");
        let city_normal_texture =
            Texture::from_bytes(&device, &queue, city_normal_bytes, "city_normal.exr").unwrap();

        let city_depth_bytes = include_bytes!("../assets/city_depth.exr");
        let city_depth_texture =
            Texture::from_bytes(&device, &queue, city_depth_bytes, "city_depth.exr").unwrap();

        let frame_bytes = include_bytes!("../assets/frame.png");
        let frame_texture = Texture::from_bytes(&device, &queue, frame_bytes, "frame.png").unwrap();

        let bind_group_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            entries: &[
                // 0: Time Uniform
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT | wgpu::ShaderStages::VERTEX,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                // 1: City Texture
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        multisampled: false,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    },
                    count: None,
                },
                // 2: City Sampler
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
                // 3: Window Data Texture
                wgpu::BindGroupLayoutEntry {
                    binding: 3,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        multisampled: false,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    },
                    count: None,
                },
                // 4: Window Glow Texture
                wgpu::BindGroupLayoutEntry {
                    binding: 4,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        multisampled: false,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    },
                    count: None,
                },
                // 5: Window Sampler (Shared)
                wgpu::BindGroupLayoutEntry {
                    binding: 5,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
                // 6: Streetlights Texture
                wgpu::BindGroupLayoutEntry {
                    binding: 6,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        multisampled: false,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    },
                    count: None,
                },
                // 7: City Normal Texture
                wgpu::BindGroupLayoutEntry {
                    binding: 7,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        multisampled: false,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    },
                    count: None,
                },
                // 8: City Depth Texture
                wgpu::BindGroupLayoutEntry {
                    binding: 8,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        multisampled: false,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    },
                    count: None,
                },
                // 9: Frame Texture
                wgpu::BindGroupLayoutEntry {
                    binding: 9,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        multisampled: false,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                    },
                    count: None,
                },
            ],
            label: Some("time_bind_group_layout"),
        });

        let time_bind_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            layout: &bind_group_layout,
            entries: &[
                wgpu::BindGroupEntry {
                    binding: 0,
                    resource: time_buffer.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 1,
                    resource: wgpu::BindingResource::TextureView(&city_texture.view),
                },
                wgpu::BindGroupEntry {
                    binding: 2,
                    resource: wgpu::BindingResource::Sampler(&city_texture.sampler),
                },
                wgpu::BindGroupEntry {
                    binding: 3,
                    resource: wgpu::BindingResource::TextureView(&win_lights_texture.view),
                },
                wgpu::BindGroupEntry {
                    binding: 4,
                    resource: wgpu::BindingResource::TextureView(&win_glow_texture.view),
                },
                wgpu::BindGroupEntry {
                    binding: 5,
                    resource: wgpu::BindingResource::Sampler(&win_lights_texture.sampler),
                },
                wgpu::BindGroupEntry {
                    binding: 6,
                    resource: wgpu::BindingResource::TextureView(&street_lights_texture.view),
                },
                wgpu::BindGroupEntry {
                    binding: 7,
                    resource: wgpu::BindingResource::TextureView(&city_normal_texture.view),
                },
                wgpu::BindGroupEntry {
                    binding: 8,
                    resource: wgpu::BindingResource::TextureView(&city_depth_texture.view),
                },
                wgpu::BindGroupEntry {
                    binding: 9,
                    resource: wgpu::BindingResource::TextureView(&frame_texture.view),
                },
            ],
            label: Some("time_bind_group"),
        });

        let render_pipeline_layout =
            device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
                label: Some("Render Pipeline Layout"),
                bind_group_layouts: &[&bind_group_layout],
                push_constant_ranges: &[],
            });

        let render_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Render Pipeline"),
            layout: Some(&render_pipeline_layout),
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: "vs_main",
                buffers: &[],
            },
            fragment: Some(wgpu::FragmentState {
                module: &shader,
                entry_point: "fs_main",
                targets: &[Some(wgpu::ColorTargetState {
                    format: config.format,
                    blend: Some(wgpu::BlendState::REPLACE),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleList,
                strip_index_format: None,
                front_face: wgpu::FrontFace::Ccw,
                cull_mode: None,
                polygon_mode: wgpu::PolygonMode::Fill,
                unclipped_depth: false,
                conservative: false,
            },
            depth_stencil: None,
            multisample: wgpu::MultisampleState {
                count: 1,
                mask: !0,
                alpha_to_coverage_enabled: false,
            },
            multiview: None,
        });

        Self {
            surface,
            device,
            queue,
            config,
            size,
            render_pipeline,
            time_buffer,
            time_bind_group,
            city_texture,
            #[allow(unused)]
            win_lights_texture,
            #[allow(unused)]
            win_glow_texture,
            #[allow(unused)]
            city_normal_texture,
            #[allow(unused)]
            city_depth_texture,
            #[allow(unused)]
            frame_texture,
            egui_platform,
            egui_renderer,
            egui_context,
            time_val,
            sunrise_val,
            sunset_val,
            emission_strength,
            bloom_strength,
            flicker_trigger,
            weather_type,
            weather_intensity,
            wind_speed,
            start_time: std::time::Instant::now(),
            drop_scale_near,
            drop_scale_far,
            drop_density,
            splash_scale_near,
            splash_scale_far,
            splash_prob,
            street_light_intensity,
            snow_speed,
            snow_scale,
            snow_density,
            fog_density,
            align_x,
            frame_x: 0.0,
            city_x: 0.0,
            gyro_x: 0.0,
            gyro_y: 0.0,
            target_gyro_x: 0.0,
            target_gyro_y: 0.0,
            #[cfg(target_os = "android")]
            android_window: None,
        }
    }

    pub fn handle_event(
        &mut self,
        window: &winit::window::Window,
        event: &winit::event::WindowEvent,
    ) {
        if let Some(platform) = &mut self.egui_platform {
            let _ = platform.on_window_event(window, event);
        }
    }

    pub fn resize(&mut self, new_size: winit::dpi::PhysicalSize<u32>) {
        if new_size.width > 0 && new_size.height > 0 {
            self.size = new_size;
            self.config.width = new_size.width;
            self.config.height = new_size.height;
            self.surface.configure(&self.device, &self.config);
        }
    }

    pub fn update(&mut self) {
        // Animation updates can happen here, but we update uniforms in render()
        // to ensure the latest state (including time and resize) is used.

        // Simple smoothing for Gyro
        let smooth_factor = 0.1;
        self.gyro_x += (self.target_gyro_x - self.gyro_x) * smooth_factor;
        self.gyro_y += (self.target_gyro_y - self.gyro_y) * smooth_factor;
    }

    pub fn set_time_of_day(&mut self, time: f32) {
        self.time_val = time;
    }

    pub fn update_settings(
        &mut self,
        align_x: f32,
        weather_type: u32,
        weather_intensity: f32,
        wind_speed: f32,
        fog_density: f32,
        frame_x: f32,
        city_x: f32,
        // New decoupled params
        drop_scale_near: f32,
        drop_scale_far: f32,
        drop_density: f32,
        splash_scale_near: f32,
        splash_scale_far: f32,
        splash_prob: f32,
    ) {
        self.align_x = align_x;
        self.weather_type = weather_type;
        self.weather_intensity = weather_intensity;
        self.wind_speed = wind_speed;
        self.fog_density = fog_density;
        self.frame_x = frame_x;
        self.city_x = city_x;

        self.drop_scale_near = drop_scale_near;
        self.drop_scale_far = drop_scale_far;
        self.drop_density = drop_density;

        self.splash_scale_near = splash_scale_near;
        self.splash_scale_far = splash_scale_far;
        self.splash_prob = splash_prob;
    }

    pub fn update_gyro(&mut self, x: f32, y: f32) {
        self.target_gyro_x = x;
        self.target_gyro_y = y;
    }

    pub fn render(
        &mut self,
        window: Option<&winit::window::Window>,
    ) -> Result<(), wgpu::SurfaceError> {
        // Update uniforms before render to ensure size is current
        let anim_time = self.start_time.elapsed().as_secs_f32();

        // Push uniforms
        let time_uniform = TimeUniform {
            time: self.time_val,
            sunrise: self.sunrise_val,
            sunset: self.sunset_val,
            emission_strength: self.emission_strength,
            bloom_strength: self.bloom_strength,
            flicker_trigger: if self.flicker_trigger { 1 } else { 0 },
            weather_type: self.weather_type,
            weather_intensity: self.weather_intensity,
            wind_speed: self.wind_speed,
            animation_time: anim_time,
            drop_scale_near: self.drop_scale_near,
            drop_scale_far: self.drop_scale_far,
            drop_density: self.drop_density,
            splash_scale_near: self.splash_scale_near,
            splash_scale_far: self.splash_scale_far,
            splash_prob: self.splash_prob,
            street_light_intensity: self.street_light_intensity,
            snow_speed: self.snow_speed,
            snow_scale: self.snow_scale,
            snow_density: self.snow_density,
            fog_density: self.fog_density,
            screen_width: self.size.width as f32,
            screen_height: self.size.height as f32,

            align_x: self.align_x,
            frame_x: self.frame_x,
            city_x: self.city_x,
            gyro_x: self.gyro_x,
            gyro_y: self.gyro_y,
            _pad_city: 0,
        };
        self.queue
            .write_buffer(&self.time_buffer, 0, bytemuck::cast_slice(&[time_uniform]));

        let output = self.surface.get_current_texture()?;
        let view = output
            .texture
            .create_view(&wgpu::TextureViewDescriptor::default());

        let mut encoder = self
            .device
            .create_command_encoder(&wgpu::CommandEncoderDescriptor {
                label: Some("Render Encoder"),
            });

        // 1. Scene Render Pass
        {
            let mut render_pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("Render Pass"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &view,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: None,
                occlusion_query_set: None,
                timestamp_writes: None,
            });

            render_pass.set_pipeline(&self.render_pipeline);
            render_pass.set_bind_group(0, &self.time_bind_group, &[]);
            render_pass.draw(0..3, 0..1);
        }

        // 2. Egui Render Pass
        if let (Some(egui_platform), Some(egui_ctx), Some(egui_renderer), Some(window)) = (
            &mut self.egui_platform,
            &self.egui_context,
            &mut self.egui_renderer,
            window,
        ) {
            let raw_input = egui_platform.take_egui_input(&window);
            egui_ctx.begin_frame(raw_input);

            egui::Window::new("Debug").show(egui_ctx, |ui| {
                ui.label("Time Controls (0-24h)");
                ui.add(egui::Slider::new(&mut self.time_val, 0.0..=24.0).text("Time"));

                ui.separator();
                ui.label("Configuration");
                ui.add(egui::Slider::new(&mut self.sunrise_val, 0.0..=12.0).text("Sunrise Hour"));
                ui.add(egui::Slider::new(&mut self.sunset_val, 12.0..=24.0).text("Sunset Hour"));

                if ui.button("Reset defaults").clicked() {
                    self.sunrise_val = 6.0;
                    self.sunset_val = 18.0;
                    self.emission_strength = 0.5;
                    self.bloom_strength = 0.3;
                    self.weather_type = 0;
                    self.weather_intensity = 0.0;
                    self.wind_speed = 0.2;
                    self.drop_scale_near = 2.0;
                    self.drop_scale_far = 30.0;
                    self.drop_density = 3.0;
                    self.splash_scale_near = 2.0;
                    self.splash_scale_far = 30.0;
                    self.splash_prob = 0.25;
                    self.street_light_intensity = 0.7;
                    self.snow_speed = 2.6;
                    self.snow_scale = 1.0;
                    self.snow_density = 1.4;
                    self.fog_density = 0.0;
                }

                ui.separator();
                ui.label("Window Effects");
                ui.add(
                    egui::Slider::new(&mut self.emission_strength, 0.0..=20.0).text("Emission Str"),
                );
                ui.add(egui::Slider::new(&mut self.bloom_strength, 0.0..=5.0).text("Bloom Str"));

                if ui.button("Trigger Flicker").clicked() {
                    self.flicker_trigger = true;
                } else {
                    self.flicker_trigger = false;
                }

                ui.add(
                    egui::Slider::new(&mut self.street_light_intensity, 0.0..=10.0)
                        .text("Street Light Intensity"),
                );

                ui.separator();
                ui.label("Weather Control");
                ui.horizontal(|ui| {
                    ui.radio_value(&mut self.weather_type, 0, "Clear");
                    ui.radio_value(&mut self.weather_type, 1, "Rain");
                    ui.radio_value(&mut self.weather_type, 2, "Snow");
                });
                ui.add(egui::Slider::new(&mut self.weather_intensity, 0.0..=1.0).text("Intensity"));
                ui.add(egui::Slider::new(&mut self.wind_speed, 0.0..=2.0).text("Wind Speed"));
                ui.add(egui::Slider::new(&mut self.fog_density, 0.0..=1.0).text("Fog Density"));

                ui.separator();
                ui.label("Rain Drops Tuning");
                ui.add(egui::Slider::new(&mut self.drop_scale_near, 0.1..=20.0).text("Scale Near"));
                ui.add(egui::Slider::new(&mut self.drop_scale_far, 1.0..=300.0).text("Scale Far"));
                ui.add(egui::Slider::new(&mut self.drop_density, 1.0..=10.0).text("Density"));

                ui.separator();
                ui.label("Rain Splashes Tuning");
                ui.add(
                    egui::Slider::new(&mut self.splash_scale_near, 0.1..=20.0).text("Scale Near"),
                );
                ui.add(
                    egui::Slider::new(&mut self.splash_scale_far, 1.0..=300.0).text("Scale Far"),
                );
                ui.add(egui::Slider::new(&mut self.splash_prob, 0.0..=1.0).text("Probability"));

                ui.separator();
                ui.label("Snow Fine-Tuning");
                ui.add(egui::Slider::new(&mut self.snow_speed, 0.1..=5.0).text("Speed"));
                ui.add(egui::Slider::new(&mut self.snow_scale, 0.1..=3.0).text("Size (Scale)"));
                ui.add(egui::Slider::new(&mut self.snow_density, 0.1..=5.0).text("Density"));
            });

            let full_output = egui_ctx.end_frame();
            let paint_jobs = egui_ctx.tessellate(full_output.shapes, egui_ctx.pixels_per_point());
            let screen_descriptor = egui_wgpu::ScreenDescriptor {
                size_in_pixels: [self.config.width, self.config.height],
                pixels_per_point: egui_ctx.pixels_per_point(),
            };

            for (id, image_delta) in &full_output.textures_delta.set {
                egui_renderer.update_texture(&self.device, &self.queue, *id, image_delta);
            }

            egui_renderer.update_buffers(
                &self.device,
                &self.queue,
                &mut encoder,
                &paint_jobs,
                &screen_descriptor,
            );

            {
                let mut render_pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some("Egui Pass"),
                    color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                        view: &view,
                        resolve_target: None,
                        ops: wgpu::Operations {
                            load: wgpu::LoadOp::Load, // Load the scene we just drew
                            store: wgpu::StoreOp::Store,
                        },
                    })],
                    depth_stencil_attachment: None,
                    occlusion_query_set: None,
                    timestamp_writes: None,
                });

                egui_renderer.render(&mut render_pass, &paint_jobs, &screen_descriptor);
            }

            for id in &full_output.textures_delta.free {
                egui_renderer.free_texture(id);
            }
        }

        self.queue.submit(std::iter::once(encoder.finish()));
        output.present();

        Ok(())
    }
}

pub struct Texture {
    pub texture: wgpu::Texture,
    pub view: wgpu::TextureView,
    pub sampler: wgpu::Sampler,
}

impl Texture {
    pub fn from_bytes(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        bytes: &[u8],
        label: &str,
    ) -> Result<Self, image::ImageError> {
        let img = image::load_from_memory(bytes)?;
        Self::from_image(device, queue, &img, Some(label))
    }

    pub fn from_image(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        img: &image::DynamicImage,
        label: Option<&str>,
    ) -> Result<Self, image::ImageError> {
        Self::create_texture(device, queue, img, label)
    }

    fn create_texture(
        device: &wgpu::Device,
        queue: &wgpu::Queue,
        img: &image::DynamicImage,
        label: Option<&str>,
    ) -> Result<Self, image::ImageError> {
        let label_name = label.unwrap_or("Unknown");
        log::info!("Loading texture: {}", label_name);

        // Helper to log center pixel
        let log_center_pixel = |w: u32, h: u32, pixels: &[f32], channels: usize| {
            let cx = (w / 2) as usize;
            let cy = (h / 2) as usize;
            let idx = (cy * w as usize + cx) * channels;
            if idx + 3 < pixels.len() {
                let r = pixels[idx];
                let g = pixels[idx + 1];
                let b = pixels[idx + 2];
                // If channels < 4, alpha is 1.0 implicitly
                let a = if channels > 3 { pixels[idx + 3] } else { 1.0 };
                log::info!(
                    "  CPU Sample @ ({}, {}): R={:.4}, G={:.4}, B={:.4}, A={:.4}",
                    cx,
                    cy,
                    r,
                    g,
                    b,
                    a
                );
            }
        };

        let (width, height, format, bytes, bytes_per_row) = match img {
            image::DynamicImage::ImageRgba32F(img_buffer) => {
                let (w, h) = img_buffer.dimensions();
                log::info!("  Format: ImageRgba32F (EXR/HDR), Size: {}x{}", w, h);
                log_center_pixel(w, h, img_buffer.as_raw(), 4);
                (
                    w,
                    h,
                    wgpu::TextureFormat::Rgba32Float,
                    bytemuck::cast_slice(img_buffer.as_raw()),
                    w * 16,
                )
            }
            image::DynamicImage::ImageRgb32F(img_buffer) => {
                let (w, h) = img_buffer.dimensions();
                log::info!(
                    "  Format: ImageRgb32F (EXR/HDR - No Alpha), Size: {}x{}",
                    w,
                    h
                );
                log_center_pixel(w, h, img_buffer.as_raw(), 3);

                // Convert RGB32F -> RGBA32F for WGPU (since Rgb32Float texture format is rarely supported as render target or bindable, Rgba32Float is safer)
                // Or we can just pad it.
                let pixel_count = (w * h) as usize;
                let mut rgba_data = Vec::with_capacity(pixel_count * 4);
                for pixel in img_buffer.pixels() {
                    rgba_data.push(pixel[0]);
                    rgba_data.push(pixel[1]);
                    rgba_data.push(pixel[2]);
                    rgba_data.push(1.0); // Alpha
                }

                // We need to return a slice. Since `rgba_data` is a Vec created here, we can't return a reference to it easily in this match structure
                // without changing the structure to return Cow or owned Vec.
                // The `bytes` variable in the match result expects a slice `&[u8]`.
                // Let's change the logic to handle the upload INSIDE the match arm to avoid lifetime issues with local Vec.

                let size = wgpu::Extent3d {
                    width: w,
                    height: h,
                    depth_or_array_layers: 1,
                };
                let texture = device.create_texture(&wgpu::TextureDescriptor {
                    label,
                    size,
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu::TextureFormat::Rgba32Float,
                    usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
                    view_formats: &[],
                });

                queue.write_texture(
                    wgpu::ImageCopyTexture {
                        aspect: wgpu::TextureAspect::All,
                        texture: &texture,
                        mip_level: 0,
                        origin: wgpu::Origin3d::ZERO,
                    },
                    bytemuck::cast_slice(&rgba_data),
                    wgpu::ImageDataLayout {
                        offset: 0,
                        bytes_per_row: Some(w * 16),
                        rows_per_image: Some(h),
                    },
                    size,
                );
                let view = texture.create_view(&wgpu::TextureViewDescriptor::default());
                let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
                    address_mode_u: wgpu::AddressMode::ClampToEdge,
                    address_mode_v: wgpu::AddressMode::ClampToEdge,
                    address_mode_w: wgpu::AddressMode::ClampToEdge,
                    mag_filter: wgpu::FilterMode::Linear,
                    min_filter: wgpu::FilterMode::Linear,
                    mipmap_filter: wgpu::FilterMode::Nearest,
                    ..Default::default()
                });

                return Ok(Self {
                    texture,
                    view,
                    sampler,
                });
            }
            _ => {
                let rgba = img.to_rgba8();
                let (w, h) = rgba.dimensions();
                log::info!("  Format: Rgba8UnormSrgb (PNG/JPG), Size: {}x{}", w, h);
                // ... rest of the code is unchanged logic, but we need to return vars from match
                // Actually my previous refactor made this match return tuple.
                // So I can just inject the log here.

                // Let's prevent massive duplication again and just return the tuple.
                // Re-implementing the match arm logic cleanly.

                let size = wgpu::Extent3d {
                    width: w,
                    height: h,
                    depth_or_array_layers: 1,
                };
                let texture = device.create_texture(&wgpu::TextureDescriptor {
                    label,
                    size,
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu::TextureFormat::Rgba8UnormSrgb,
                    usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
                    view_formats: &[],
                });

                queue.write_texture(
                    wgpu::ImageCopyTexture {
                        aspect: wgpu::TextureAspect::All,
                        texture: &texture,
                        mip_level: 0,
                        origin: wgpu::Origin3d::ZERO,
                    },
                    &rgba,
                    wgpu::ImageDataLayout {
                        offset: 0,
                        bytes_per_row: Some(4 * w),
                        rows_per_image: Some(h),
                    },
                    size,
                );
                let view = texture.create_view(&wgpu::TextureViewDescriptor::default());
                let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
                    address_mode_u: wgpu::AddressMode::ClampToEdge,
                    address_mode_v: wgpu::AddressMode::ClampToEdge,
                    address_mode_w: wgpu::AddressMode::ClampToEdge,
                    mag_filter: wgpu::FilterMode::Linear,
                    min_filter: wgpu::FilterMode::Nearest,
                    mipmap_filter: wgpu::FilterMode::Nearest,
                    ..Default::default()
                });

                return Ok(Self {
                    texture,
                    view,
                    sampler,
                });
            }
        };

        // Path for Float32 (ImageRgba32F only now)
        let size = wgpu::Extent3d {
            width,
            height,
            depth_or_array_layers: 1,
        };
        let texture = device.create_texture(&wgpu::TextureDescriptor {
            label,
            size,
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
            view_formats: &[],
        });

        queue.write_texture(
            wgpu::ImageCopyTexture {
                aspect: wgpu::TextureAspect::All,
                texture: &texture,
                mip_level: 0,
                origin: wgpu::Origin3d::ZERO,
            },
            bytes,
            wgpu::ImageDataLayout {
                offset: 0,
                bytes_per_row: Some(bytes_per_row),
                rows_per_image: Some(height),
            },
            size,
        );

        let view = texture.create_view(&wgpu::TextureViewDescriptor::default());
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            address_mode_u: wgpu::AddressMode::ClampToEdge,
            address_mode_v: wgpu::AddressMode::ClampToEdge,
            address_mode_w: wgpu::AddressMode::ClampToEdge,
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::FilterMode::Nearest,
            ..Default::default()
        });

        Ok(Self {
            texture,
            view,
            sampler,
        })
    }
}

use crate::State;
use android_logger::Config;
use jni::objects::JObject;
use jni::sys::{jint, jlong};
use jni::JNIEnv;
use log::LevelFilter;
use ndk::native_window::NativeWindow;
use raw_window_handle::{
    AndroidDisplayHandle, DisplayHandle, HandleError, HasDisplayHandle, HasWindowHandle,
    RawDisplayHandle, WindowHandle,
};

use android_activity::AndroidApp;

struct AppWindow {
    window: NativeWindow,
}

#[no_mangle]
pub fn android_main(_app: AndroidApp) {
    // This function is required by the android-activity crate (dependency of winit)
    // but is not used because we are running as a WallpaperService.
}

impl HasWindowHandle for AppWindow {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        self.window.window_handle()
    }
}

impl HasDisplayHandle for AppWindow {
    fn display_handle(&self) -> Result<DisplayHandle<'_>, HandleError> {
        let handle = AndroidDisplayHandle::new();
        unsafe { Ok(DisplayHandle::borrow_raw(RawDisplayHandle::Android(handle))) }
    }
}

#[no_mangle]
pub unsafe extern "system" fn Java_com_example_livecity_LiveCityNative_initRust(
    env: JNIEnv,
    _this: JObject,
    surface: JObject,
    width: jint,
    height: jint,
) -> jlong {
    android_logger::init_once(Config::default().with_max_level(LevelFilter::Info));
    log::info!("Initializing Rust LiveCity Engine");

    // Create NativeWindow from Surface
    let window = match NativeWindow::from_surface(env.get_native_interface(), surface.as_raw()) {
        Some(win) => win,
        None => {
            log::error!("Failed to create NativeWindow");
            return 0;
        }
    };

    // Clone the window to keep it later in State, ensuring the surface remains valid
    let window_clone = window.clone();

    let app_window = AppWindow { window };

    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor {
        backends: wgpu::Backends::all(),
        ..Default::default()
    });

    log::info!("Creating Surface");

    // We use create_surface_unsafe to get a Surface<'static>.
    // Proper lifetime management is ensured by keeping 'window_clone' alive in State.
    let surface = match instance
        .create_surface_unsafe(wgpu::SurfaceTargetUnsafe::from_window(&app_window).unwrap())
    {
        Ok(s) => s,
        Err(e) => {
            log::error!("Failed to create wgpu Surface: {:?}", e);
            return 0;
        }
    };

    log::info!("Creating State");
    let mut state = pollster::block_on(State::new(
        instance,
        surface,
        width as u32,
        height as u32,
        None,
    ));

    // Store the window handle to keep it alive
    state.android_window = Some(window_clone);

    log::info!("Rust Engine Initialized");
    Box::into_raw(Box::new(state)) as jlong
}

#[no_mangle]
pub unsafe extern "system" fn Java_com_example_livecity_LiveCityNative_resizeRust(
    _env: JNIEnv,
    _this: JObject,
    state_ptr: jlong,
    width: jint,
    height: jint,
) {
    if state_ptr == 0 {
        return;
    }
    let state = &mut *(state_ptr as *mut State);
    log::info!("Resizing to {}x{}", width, height);
    state.resize(winit::dpi::PhysicalSize::new(width as u32, height as u32));
}

#[no_mangle]
pub unsafe extern "system" fn Java_com_example_livecity_LiveCityNative_renderRust(
    _env: JNIEnv,
    _this: JObject,
    state_ptr: jlong,
) {
    if state_ptr == 0 {
        return;
    }
    let state = &mut *(state_ptr as *mut State);
    state.update();
    match state.render(None) {
        Ok(_) => {}
        Err(e) => log::error!("Render error: {:?}", e),
    }
}

#[no_mangle]
pub unsafe extern "system" fn Java_com_example_livecity_LiveCityNative_destroyRust(
    _env: JNIEnv,
    _this: JObject,
    state_ptr: jlong,
) {
    if state_ptr == 0 {
        return;
    }
    log::info!("Destroying Rust Engine");
    let _ = Box::from_raw(state_ptr as *mut State);
}

#[no_mangle]
pub unsafe extern "system" fn Java_com_example_livecity_LiveCityNative_updateTime(
    _env: JNIEnv,
    _this: JObject,
    state_ptr: jlong,
    time: f32,
) {
    if state_ptr == 0 {
        return;
    }
    let state = &mut *(state_ptr as *mut State);
    state.set_time_of_day(time);
}

#[no_mangle]
pub unsafe extern "system" fn Java_com_example_livecity_LiveCityNative_updateSettings(
    _env: JNIEnv,
    _this: JObject,
    state_ptr: jlong,
    align_x: f32,
    weather_type: jint,
    weather_intensity: f32,
    wind_speed: f32,

    fog_density: f32,
    frame_x: f32,
    city_x: f32,
    drop_scale_near: f32,
    drop_scale_far: f32,
    drop_density: f32,
    splash_scale_near: f32,
    splash_scale_far: f32,
    splash_prob: f32,
) {
    if state_ptr == 0 {
        return;
    }
    let state = &mut *(state_ptr as *mut State);
    state.update_settings(
        align_x,
        weather_type as u32,
        weather_intensity,
        wind_speed,
        fog_density,
        frame_x,
        city_x,
        drop_scale_near,
        drop_scale_far,
        drop_density,
        splash_scale_near,
        splash_scale_far,
        splash_prob,
    );
}

#[no_mangle]
pub unsafe extern "system" fn Java_com_example_livecity_LiveCityNative_updateGyro(
    _env: JNIEnv,
    _this: JObject,
    state_ptr: jlong,
    x: f32,
    y: f32,
) {
    if state_ptr == 0 {
        return;
    }
    let state = &mut *(state_ptr as *mut State);
    state.update_gyro(x, y);
}

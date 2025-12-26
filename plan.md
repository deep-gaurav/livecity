---

## Project Strategy: Cross-Platform Rust Architecture

To make the transition from Linux to Android seamless, you should use a **Shared Library (`lib.rs`)** approach.

* **`src/lib.rs`**: Contains all the `wgpu` logic (the "Renderer").
* **`src/main.rs`**: A thin wrapper using `winit` for the standalone Linux app.
* **`android/`**: A thin wrapper using `android-activity` and a Kotlin `WallpaperService` for the final app.

---

## Phase 1: Foundation & Sky Color Grading

**Goal:** Render the base image and implement a smooth day/night cycle using a full-screen shader.

* **Setup:** Initialize `wgpu` and load your background image as a texture.
* **Uniforms:** Create a `TimeUniform` struct containing `u_time` (0.0 to 1.0) and `u_resolution`.
* **The Sky Shader:**
* In the fragment shader, if the pixel belongs to the "sky" area (defined by UV coordinates or a mask), apply a color gradient.
* **Logic:** `mix(night_color, day_color, sin(u_time * PI))` for a basic cycle, or use a multi-stop gradient for sunrise/sunset.


* **Output:** A Linux window showing your image with a sky that slowly changes color.

---

## Phase 2: Depth Map & Parallax (2.5D Effect)

**Goal:** Use a depth map to give the scene a sense of depth when the "camera" moves (simulating a phone swipe).

* **Asset Creation:** Create a grayscale depth map where White = Foreground (Window/Plants) and Black = Distant Buildings.
* **Shader Displacement:**
* Pass a `u_offset` uniform (driven by mouse on Linux, touch/gyro on Android).
* In the shader: `shifted_uv = original_uv + (u_offset * depth_value * parallax_factor)`.


* **Layering:** Instead of a single image, you may want to separate the "Window Frame" into its own texture layer so it remains perfectly static while the city behind it moves.

---

## Phase 3: Dynamic House Lights (The "Living" City)

**Goal:** Make the windows glow warm yellow when it gets dark.

* **Light Mask:** Create a black/white mask texture where only the windows are white.
* **Emission Logic:**
* In the fragment shader: `if (u_time > 0.7) { final_color += window_mask * warm_glow_color * flicker_noise; }`.
* Add a small amount of `sin(time)` flicker to individual windows to make them feel occupied.


* **Street Lights:** Use the same mask approach for the street lamps in the background.

---

## Phase 4: Weather & Particles

**Goal:** Add atmosphere with rain or fog based on a "Weather" uniform.

* **Particle System:** Implement a simple particle system (can be vertex-based or a compute shader).
* **Rain Shader:** Draw thin, slanted lines that move downward.
* **Wet Look:** Adjust the "specular" or "brightness" of the road texture in the fragment shader when the `u_weather_intensity` is high to simulate wet pavement reflections.

---

## Phase 5: Dynamic Entities (Tram, Cars, Pedestrians)

**Goal:** Add life with moving objects on fixed paths.

* **Sprite Sheet:** Load small sprites for the tram and cars.
* **Path Logic:** * The Tram moves along the tracks on a loop.
* Cars move on the road layer.


* **Layering Check:** Ensure these entities are rendered *behind* the foreground window/plants but *in front* of the distant buildings using the depth buffer or manual draw order.

---

## Phase 6: Android Integration

**Goal:** Move the logic to the phone.

* **NDK Wrapper:** Use `cargo-apk` or `cargo-ndk` to build the `.so` library.
* **Live Wallpaper Engine:** Implement the Kotlin `WallpaperService.Engine`.
* **Surface Bridge:** Pass the `ANativeWindow` from Kotlin to Rust to initialize the `wgpu::Surface`.

---

### Prompt for Claude/AI

> "I am building an Android Live Wallpaper using Rust and wgpu. I want to start with a standalone Linux app using winit. Please help me set up a project structure where the core rendering logic is in `lib.rs`.
> For Phase 1, provide:
> 1. A `Cargo.toml` with `wgpu`, `winit`, and `bytemuck`.
> 2. A `wgpu` boilerplate that renders a single full-screen texture.
> 3. A WGSL shader that takes a `u_time` uniform and shifts the sky color from light blue to dark purple."
> 
> 

The video below covers the fundamentals of setting up shaders in `wgpu` and `winit`, which is the exact starting point for your Linux-based development phase.

[WGPU Shaders for Beginners](https://www.youtube.com/watch?v=1RTXW7HbeLg)

This video is relevant as it explains how to integrate WGSL shaders into a wgpu pipeline, which you will need for your sky color grading and parallax effects.

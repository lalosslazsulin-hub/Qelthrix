use std::f32::consts::PI;

/// C-compatible uniform buffer passed directly to Metal shaders for bloom & glow.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct QxBloomUniforms {
    /// Brightness cutoff for extracting glowing node cores (default: 0.75)
    pub threshold: f32,
    /// Soft knee transition width around the threshold
    pub soft_knee: f32,
    /// Overall glow intensity (boosted dynamically during fast rewind)
    pub intensity: f32,
    /// Blur spread radius in UV space
    pub scatter_radius: f32,
    /// Precomputed 5-tap 1D Gaussian weights for separable Kawase/Gaussian passes
    pub gaussian_weights: [f32; 5],
    /// Subtle chromatic/temporal tint strength when scrubbing backward in time
    pub rewind_warp_tint: f32,
}

/// C-compatible state representing the interactive timeline slider.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct QxTimelineSlider {
    pub min_timestamp: i64,
    pub max_timestamp: i64,
    pub current_timestamp: i64,
    /// Normalized slider thumb position [0.0, 1.0]
    pub normalized_position: f32,
    /// Current playback/scrub rate (negative = rewinding, 0.0 = paused, 1.0 = normal)
    pub scrub_velocity: f32,
    /// True while the user's finger or cursor is actively dragging the slider
    pub is_dragging: bool,
    /// True when rewinding backward in time
    pub is_rewinding: bool,
}

pub struct QxFxController {
    slider: QxTimelineSlider,
    base_bloom_threshold: f32,
    base_bloom_intensity: f32,
    base_scatter_radius: f32,
    target_rewind_speed: f32,
}

impl QxFxController {
    pub fn new(min_timestamp: i64, max_timestamp: i64) -> Self {
        let safe_max = max_timestamp.max(min_timestamp + 1);
        Self {
            slider: QxTimelineSlider {
                min_timestamp,
                max_timestamp: safe_max,
                current_timestamp: safe_max,
                normalized_position: 1.0,
                scrub_velocity: 0.0,
                is_dragging: false,
                is_rewinding: false,
            },
            base_bloom_threshold: 0.72,
            base_bloom_intensity: 1.15,
            base_scatter_radius: 0.0045,
            target_rewind_speed: 0.0,
        }
    }

    /// Updates slider position from a UI drag event (`0.0` = start of repo/group, `1.0` = latest).
    pub fn scrub_to(&mut self, normalized_pos: f32, dt: f32) {
        let clamped = normalized_pos.clamp(0.0, 1.0);
        let prev_pos = self.slider.normalized_position;

        if dt > 0.0001 {
            self.slider.scrub_velocity = (clamped - prev_pos) / dt;
        }

        self.slider.normalized_position = clamped;
        self.slider.is_dragging = true;
        self.slider.is_rewinding = self.slider.scrub_velocity < -0.005;
        self.target_rewind_speed = 0.0;

        let span = (self.slider.max_timestamp - self.slider.min_timestamp) as f64;
        self.slider.current_timestamp =
            self.slider.min_timestamp + (span * clamped as f64).round() as i64;
    }

    /// Releases the slider drag so momentum can smoothly decay.
    pub fn end_scrub(&mut self) {
        self.slider.is_dragging = false;
    }

    /// Starts continuous rewind playback at a given multiplier (e.g., `1.0` = 1x, `4.0` = 4x rewind).
    pub fn trigger_rewind(&mut self, speed_multiplier: f32) {
        self.slider.is_dragging = false;
        self.slider.is_rewinding = true;
        // Traverse the full timeline in ~12 seconds at 1x rewind speed
        self.target_rewind_speed = -(speed_multiplier.abs() / 12.0);
    }

    /// Jumps backward by a fixed percentage of the timeline (e.g., `0.05` = rewind 5%).
    pub fn step_backward(&mut self, fraction: f32) {
        let next_pos = (self.slider.normalized_position - fraction.abs()).clamp(0.0, 1.0);
        self.slider.normalized_position = next_pos;
        self.slider.scrub_velocity = -fraction.abs() * 8.0;
        self.slider.is_rewinding = true;

        let span = (self.slider.max_timestamp - self.slider.min_timestamp) as f64;
        self.slider.current_timestamp =
            self.slider.min_timestamp + (span * next_pos as f64).round() as i64;
    }

    /// Advances slider physics/momentum once per frame (`MTKView` draw tick).
    pub fn tick(&mut self, dt: f32) {
        if dt <= 0.0 {
            return;
        }

        if self.target_rewind_speed < 0.0 {
            self.slider.scrub_velocity = self.target_rewind_speed;
            let next_pos = (self.slider.normalized_position + self.slider.scrub_velocity * dt)
                .clamp(0.0, 1.0);
            self.slider.normalized_position = next_pos;

            let span = (self.slider.max_timestamp - self.slider.min_timestamp) as f64;
            self.slider.current_timestamp =
                self.slider.min_timestamp + (span * next_pos as f64).round() as i64;

            if next_pos <= 0.0 {
                self.target_rewind_speed = 0.0;
                self.slider.scrub_velocity = 0.0;
                self.slider.is_rewinding = false;
            }
        } else if !self.slider.is_dragging {
            // Exponential damping for scrub velocity after releasing the slider
            self.slider.scrub_velocity *= (-10.0 * dt).exp();
            if self.slider.scrub_velocity.abs() < 0.001 {
                self.slider.scrub_velocity = 0.0;
                self.slider.is_rewinding = false;
            }
        }
    }

    /// Builds Metal-ready bloom parameters reacting to rewind speed and active node burst density.
    pub fn compute_bloom_uniforms(&self, active_commit_burst: f32) -> QxBloomUniforms {
        let speed_factor = self.slider.scrub_velocity.abs().min(3.0);
        let burst_factor = active_commit_burst.clamp(0.0, 1.0);

        // Increase bloom intensity and radius slightly when rewinding fast or hitting big commits
        let dynamic_intensity =
            self.base_bloom_intensity + (speed_factor * 0.28) + (burst_factor * 0.35);
        let dynamic_radius = self.base_scatter_radius * (1.0 + speed_factor * 0.35);
        let rewind_tint = if self.slider.is_rewinding {
            (speed_factor * 0.45).clamp(0.0, 0.85)
        } else {
            0.0
        };

        QxBloomUniforms {
            threshold: self.base_bloom_threshold,
            soft_knee: 0.25,
            intensity: dynamic_intensity,
            scatter_radius: dynamic_radius,
            gaussian_weights: compute_gaussian_kernel(1.65),
            rewind_warp_tint: rewind_tint,
        }
    }
}

/// Computes normalized 5-tap half-kernel Gaussian weights for separable Metal blur passes.
fn compute_gaussian_kernel(sigma: f32) -> [f32; 5] {
    let mut weights = [0.0f32; 5];
    let two_sigma_sq = 2.0 * sigma * sigma;
    let norm = 1.0 / (PI * two_sigma_sq).sqrt();

    weights[0] = norm;
    let mut sum = weights[0];

    for i in 1..5 {
        let x = i as f32;
        let w = norm * (-(x * x) / two_sigma_sq).exp();
        weights[i] = w;
        sum += 2.0 * w;
    }

    for w in &mut weights {
        *w /= sum;
    }

    weights
}

// ============================================================================
// C-ABI FFI Exports for Swift / Objective-C Bridging Header
// ============================================================================

#[no_mangle]
pub extern "C" fn qx_fx_create(min_timestamp: i64, max_timestamp: i64) -> *mut QxFxController {
    Box::into_raw(Box::new(QxFxController::new(min_timestamp, max_timestamp)))
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_destroy(ptr: *mut QxFxController) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_slider_scrub(
    ptr: *mut QxFxController,
    normalized_pos: f32,
    dt: f32,
) {
    if let Some(ctrl) = ptr.as_mut() {
        ctrl.scrub_to(normalized_pos, dt);
    }
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_slider_end_scrub(ptr: *mut QxFxController) {
    if let Some(ctrl) = ptr.as_mut() {
        ctrl.end_scrub();
    }
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_trigger_rewind(ptr: *mut QxFxController, speed_multiplier: f32) {
    if let Some(ctrl) = ptr.as_mut() {
        ctrl.trigger_rewind(speed_multiplier);
    }
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_step_backward(ptr: *mut QxFxController, fraction: f32) {
    if let Some(ctrl) = ptr.as_mut() {
        ctrl.step_backward(fraction);
    }
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_tick(ptr: *mut QxFxController, dt: f32) {
    if let Some(ctrl) = ptr.as_mut() {
        ctrl.tick(dt);
    }
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_get_slider_state(ptr: *const QxFxController) -> QxTimelineSlider {
    ptr.as_ref()
        .map(|ctrl| ctrl.slider)
        .unwrap_or(QxTimelineSlider {
            min_timestamp: 0,
            max_timestamp: 1,
            current_timestamp: 0,
            normalized_position: 0.0,
            scrub_velocity: 0.0,
            is_dragging: false,
            is_rewinding: false,
        })
}

#[no_mangle]
pub unsafe extern "C" fn qx_fx_get_bloom_uniforms(
    ptr: *const QxFxController,
    active_commit_burst: f32,
) -> QxBloomUniforms {
    ptr.as_ref()
        .map(|ctrl| ctrl.compute_bloom_uniforms(active_commit_burst))
        .unwrap_or(QxBloomUniforms {
            threshold: 0.72,
            soft_knee: 0.25,
            intensity: 1.0,
            scatter_radius: 0.004,
            gaussian_weights: [0.227, 0.194, 0.121, 0.054, 0.016],
            rewind_warp_tint: 0.0,
        })
}

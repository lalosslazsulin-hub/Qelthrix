#ifndef QELTHRIX_FX_H
#define QELTHRIX_FX_H

#include <stdint.h>
#include <stdbool.h>

typedef struct {
    float threshold;
    float soft_knee;
    float intensity;
    float scatter_radius;
    float gaussian_weights[5];
    float rewind_warp_tint;
} QxBloomUniforms;

typedef struct {
    int64_t min_timestamp;
    int64_t max_timestamp;
    int64_t current_timestamp;
    float normalized_position;
    float scrub_velocity;
    bool is_dragging;
    bool is_rewinding;
} QxTimelineSlider;

typedef struct QxFxController QxFxController;

QxFxController* qx_fx_create(int64_t min_timestamp, int64_t max_timestamp);
void qx_fx_destroy(QxFxController* ptr);
void qx_fx_slider_scrub(QxFxController* ptr, float normalized_pos, float dt);
void qx_fx_slider_end_scrub(QxFxController* ptr);
void qx_fx_trigger_rewind(QxFxController* ptr, float speed_multiplier);
void qx_fx_step_backward(QxFxController* ptr, float fraction);
void qx_fx_tick(QxFxController* ptr, float dt);
QxTimelineSlider qx_fx_get_slider_state(const QxFxController* ptr);
QxBloomUniforms qx_fx_get_bloom_uniforms(const QxFxController* ptr, float active_commit_burst);

#endif

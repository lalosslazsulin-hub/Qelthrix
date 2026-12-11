#ifndef QELTHRIX_CORE_H
#define QELTHRIX_CORE_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    SOURCE_GITHUB_REPO = 0,
    SOURCE_GITLAB_GROUP = 1
} QxSourceType;

typedef enum {
    ACTION_ADD = 0,
    ACTION_MODIFY = 1,
    ACTION_DELETE = 2
} QxActionType;

typedef struct {
    uint64_t timestamp;       // Unix epoch seconds
    QxSourceType source;
    QxActionType action;
    char author[64];
    char project_name[64];    // Repo name (especially useful for GitLab Groups)
    char file_path[256];
    uint32_t color_hex;       // Derived from file extension
} QxCommitEvent;

typedef struct {
    char path[256];
    float x;
    float y;
    float vx;
    float vy;
    float radius;
    uint32_t color_hex;
    bool active;
} QxVisualNode;

typedef struct {
    QxCommitEvent *events;
    size_t event_count;
    size_t event_capacity;

    QxVisualNode *nodes;
    size_t node_count;
    size_t node_capacity;

    uint64_t current_time;
    uint64_t min_time;
    uint64_t max_time;
} QxTimelineEngine;

// Lifecycle
QxTimelineEngine* qx_engine_create(size_t initial_event_cap, size_t initial_node_cap);
void qx_engine_destroy(QxTimelineEngine *engine);

// Data Ingestion
bool qx_engine_add_event(QxTimelineEngine *engine, const QxCommitEvent *event);
void qx_engine_sort_events(QxTimelineEngine *engine);

// Simulation & Scrubbing
void qx_engine_seek(QxTimelineEngine *engine, uint64_t target_timestamp);
void qx_engine_step_physics(QxTimelineEngine *engine, float delta_time);

// Utilities
uint32_t qx_color_for_extension(const char *file_path);

#ifdef __cplusplus
}
#endif

#endif // QELTHRIX_CORE_H

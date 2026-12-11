#include "qelthrix_core.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

static int compare_events(const void *a, const void *b) {
    const QxCommitEvent *ea = (const QxCommitEvent *)a;
    const QxCommitEvent *eb = (const QxCommitEvent *)b;
    if (ea->timestamp < eb->timestamp) return -1;
    if (ea->timestamp > eb->timestamp) return 1;
    return 0;
}

QxTimelineEngine* qx_engine_create(size_t initial_event_cap, size_t initial_node_cap) {
    QxTimelineEngine *engine = (QxTimelineEngine *)calloc(1, sizeof(QxTimelineEngine));
    if (!engine) return NULL;

    engine->events = (QxCommitEvent *)calloc(initial_event_cap, sizeof(QxCommitEvent));
    engine->nodes = (QxVisualNode *)calloc(initial_node_cap, sizeof(QxVisualNode));

    if (!engine->events || !engine->nodes) {
        qx_engine_destroy(engine);
        return NULL;
    }

    engine->event_capacity = initial_event_cap;
    engine->node_capacity = initial_node_cap;
    engine->min_time = UINT64_MAX;
    engine->max_time = 0;

    return engine;
}

void qx_engine_destroy(QxTimelineEngine *engine) {
    if (!engine) return;
    free(engine->events);
    free(engine->nodes);
    free(engine);
}

bool qx_engine_add_event(QxTimelineEngine *engine, const QxCommitEvent *event) {
    if (!engine || !event) return false;

    if (engine->event_count >= engine->event_capacity) {
        size_t new_cap = engine->event_capacity * 2;
        QxCommitEvent *resized = (QxCommitEvent *)realloc(engine->events, new_cap * sizeof(QxCommitEvent));
        if (!resized) return false;
        engine->events = resized;
        engine->event_capacity = new_cap;
    }

    QxCommitEvent *dest = &engine->events[engine->event_count++];
    *dest = *event;

    if (dest->color_hex == 0) {
        dest->color_hex = qx_color_for_extension(dest->file_path);
    }

    if (dest->timestamp < engine->min_time) engine->min_time = dest->timestamp;
    if (dest->timestamp > engine->max_time) engine->max_time = dest->timestamp;

    return true;
}

void qx_engine_sort_events(QxTimelineEngine *engine) {
    if (!engine || engine->event_count < 2) return;
    qsort(engine->events, engine->event_count, sizeof(QxCommitEvent), compare_events);
}

static QxVisualNode* find_or_create_node(QxTimelineEngine *engine, const char *full_path, uint32_t color) {
    for (size_t i = 0; i < engine->node_count; i++) {
        if (strncmp(engine->nodes[i].path, full_path, sizeof(engine->nodes[i].path)) == 0) {
            return &engine->nodes[i];
        }
    }

    if (engine->node_count >= engine->node_capacity) {
        size_t new_cap = engine->node_capacity * 2;
        QxVisualNode *resized = (QxVisualNode *)realloc(engine->nodes, new_cap * sizeof(QxVisualNode));
        if (!resized) return NULL;
        engine->nodes = resized;
        engine->node_capacity = new_cap;
    }

    QxVisualNode *node = &engine->nodes[engine->node_count++];
    memset(node, 0, sizeof(QxVisualNode));
    strncpy(node->path, full_path, sizeof(node->path) - 1);

    // Deterministic initial spread based on index
    float angle = (float)engine->node_count * 2.39996f; // Golden angle
    float dist = 15.0f + sqrtf((float)engine->node_count) * 4.0f;
    node->x = cosf(angle) * dist;
    node->y = sinf(angle) * dist;
    node->radius = 4.0f;
    node->color_hex = color;
    node->active = true;

    return node;
}

void qx_engine_seek(QxTimelineEngine *engine, uint64_t target_timestamp) {
    if (!engine) return;
    engine->current_time = target_timestamp;

    // Reset active flags before re-evaluating state up to target_timestamp
    for (size_t i = 0; i < engine->node_count; i++) {
        engine->nodes[i].active = false;
    }

    char scoped_path[256];
    for (size_t i = 0; i < engine->event_count; i++) {
        QxCommitEvent *ev = &engine->events[i];
        if (ev->timestamp > target_timestamp) break;

        // Prefix with project_name so GitLab Group repos don't collide on identical file paths
        snprintf(scoped_path, sizeof(scoped_path), "%s/%s", ev->project_name, ev->file_path);

        QxVisualNode *node = find_or_create_node(engine, scoped_path, ev->color_hex);
        if (!node) continue;

        if (ev->action == ACTION_DELETE) {
            node->active = false;
        } else {
            node->active = true;
            node->color_hex = ev->color_hex;
            if (ev->action == ACTION_MODIFY && node->radius < 12.0f) {
                node->radius += 0.5f;
            }
        }
    }
}

void qx_engine_step_physics(QxTimelineEngine *engine, float delta_time) {
    if (!engine || delta_time <= 0.0f) return;

    const float repulsion = 180.0f;
    const float center_pull = 0.8f;
    const float damping = 0.85f;

    for (size_t i = 0; i < engine->node_count; i++) {
        QxVisualNode *a = &engine->nodes[i];
        if (!a->active) continue;

        // Gentle pull toward origin (0,0)
        a->vx -= a->x * center_pull * delta_time;
        a->vy -= a->y * center_pull * delta_time;

        // Node-to-node repulsion so files don't overlap
        for (size_t j = i + 1; j < engine->node_count; j++) {
            QxVisualNode *b = &engine->nodes[j];
            if (!b->active) continue;

            float dx = a->x - b->x;
            float dy = a->y - b->y;
            float dist_sq = dx * dx + dy * dy + 0.01f;
            float min_dist = (a->radius + b->radius) * 2.5f;

            if (dist_sq < min_dist * min_dist) {
                float dist = sqrtf(dist_sq);
                float force = (repulsion / dist_sq) * delta_time;
                float fx = (dx / dist) * force;
                float fy = (dy / dist) * force;

                a->vx += fx;
                a->vy += fy;
                b->vx -= fx;
                b->vy -= fy;
            }
        }
    }

    // Integrate positions
    for (size_t i = 0; i < engine->node_count; i++) {
        QxVisualNode *n = &engine->nodes[i];
        if (!n->active) continue;

        n->vx *= damping;
        n->vy *= damping;
        n->x += n->vx * delta_time;
        n->y += n->vy * delta_time;
    }
}

uint32_t qx_color_for_extension(const char *file_path) {
    const char *dot = strrchr(file_path, '.');
    if (!dot) return 0x8E8E93; // Neutral gray

    if (strcmp(dot, ".swift") == 0) return 0xF05138;
    if (strcmp(dot, ".c") == 0 || strcmp(dot, ".h") == 0) return 0x555555;
    if (strcmp(dot, ".cpp") == 0 || strcmp(dot, ".mm") == 0) return 0xF34B7D;
    if (strcmp(dot, ".rs") == 0) return 0xDEA584;
    if (strcmp(dot, ".go") == 0) return 0x00ADD8;
    if (strcmp(dot, ".ts") == 0 || strcmp(dot, ".js") == 0) return 0x3178C6;
    if (strcmp(dot, ".json") == 0 || strcmp(dot, ".yml") == 0) return 0xCB171E;

    return 0x34C759; // Default accent green
}

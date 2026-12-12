#include "qelthrix_tree.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

// Deterministic FNV-1a hash for extension coloring
static uint32_t hash_extension(const char* filename) {
    const char* dot = strrchr(filename, '.');
    if (!dot || dot == filename) {
        return 0x94A3B8FF; // Slate gray for extensionless files
    }
    uint32_t hash = 2166136261u;
    for (const char* p = dot + 1; *p; ++p) {
        hash ^= (uint8_t)(*p);
        hash *= 16777619u;
    }
    // Generate bright, saturated RGB with 0xFF alpha
    uint8_t r = 90 + (hash & 0x9F);
    uint8_t g = 90 + ((hash >> 8) & 0x9F);
    uint8_t b = 90 + ((hash >> 16) & 0x9F);
    return ((uint32_t)r << 24) | ((uint32_t)g << 16) | ((uint32_t)b << 8) | 0xFFu;
}

static int32_t alloc_node(QxTreeSim* sim, int32_t parent_id, const char* name, bool is_dir) {
    // Reuse a HIDDEN slot if available
    int32_t slot = -1;
    for (int32_t i = 0; i < sim->node_count; ++i) {
        if (sim->nodes[i].state == QX_STATE_HIDDEN) {
            slot = i;
            break;
        }
    }

    if (slot == -1) {
        if (sim->node_count >= sim->node_capacity) {
            int32_t new_cap = sim->node_capacity * 2;
            if (new_cap > QX_MAX_NODES) new_cap = QX_MAX_NODES;
            if (sim->node_count >= new_cap) return -1;

            QxTreeNode* resized = (QxTreeNode*)realloc(sim->nodes, sizeof(QxTreeNode) * new_cap);
            if (!resized) return -1;
            sim->nodes = resized;
            sim->node_capacity = new_cap;
        }
        slot = sim->node_count++;
    }

    QxTreeNode* n = &sim->nodes[slot];
    memset(n, 0, sizeof(QxTreeNode));
    n->id = slot;
    n->parent_id = parent_id;
    strncpy(n->name, name, QX_MAX_NAME_LEN - 1);
    n->is_dir = is_dir;
    n->state = QX_STATE_SPAWNING;
    n->scale = 0.01f;
    n->radius = is_dir ? 7.0f : 4.5f;
    n->color_rgba = is_dir ? 0x38BDF866 : hash_extension(name);

    // Spawn near parent with a slight deterministic radial offset
    if (parent_id >= 0 && parent_id < sim->node_count) {
        QxTreeNode* p = &sim->nodes[parent_id];
        float angle = (float)(slot * 137.508 * (M_PI / 180.0)); // Golden angle spread
        float dist = 14.0f;
        n->x = p->x + cosf(angle) * dist;
        n->y = p->y + sinf(angle) * dist;
        p->active_children++;
    }

    return slot;
}

static int32_t find_child(const QxTreeSim* sim, int32_t parent_id, const char* name) {
    for (int32_t i = 0; i < sim->node_count; ++i) {
        const QxTreeNode* n = &sim->nodes[i];
        if (n->state != QX_STATE_HIDDEN &&
            n->state != QX_STATE_DYING &&
            n->parent_id == parent_id &&
            strcmp(n->name, name) == 0) {
            return i;
        }
    }
    return -1;
}

// Recursively decrement parent child counts and trigger deletion if a folder becomes empty
static void detach_from_parent(QxTreeSim* sim, int32_t node_id) {
    if (node_id < 0 || node_id >= sim->node_count) return;
    int32_t pid = sim->nodes[node_id].parent_id;
    if (pid >= 0 && pid < sim->node_count && pid != sim->root_id) {
        QxTreeNode* parent = &sim->nodes[pid];
        if (parent->active_children > 0) {
            parent->active_children--;
        }
        if (parent->active_children == 0 && parent->state != QX_STATE_DYING) {
            parent->state = QX_STATE_DYING;
            detach_from_parent(sim, pid);
        }
    }
}

bool qx_tree_init(QxTreeSim* sim, int32_t initial_capacity) {
    if (!sim) return false;
    if (initial_capacity < 64) initial_capacity = 64;
    sim->nodes = (QxTreeNode*)calloc((size_t)initial_capacity, sizeof(QxTreeNode));
    if (!sim->nodes) return false;

    sim->node_capacity = initial_capacity;
    sim->node_count = 0;
    sim->root_id = alloc_node(sim, -1, "root", true);
    if (sim->root_id >= 0) {
        sim->nodes[sim->root_id].state = QX_STATE_ACTIVE;
        sim->nodes[sim->root_id].scale = 1.0f;
        sim->nodes[sim->root_id].radius = 10.0f;
    }
    return sim->root_id >= 0;
}

void qx_tree_free(QxTreeSim* sim) {
    if (!sim) return;
    free(sim->nodes);
    sim->nodes = NULL;
    sim->node_count = 0;
    sim->node_capacity = 0;
    sim->root_id = -1;
}

void qx_tree_reset(QxTreeSim* sim) {
    if (!sim || !sim->nodes) return;
    sim->node_count = 0;
    sim->root_id = alloc_node(sim, -1, "root", true);
    if (sim->root_id >= 0) {
        sim->nodes[sim->root_id].state = QX_STATE_ACTIVE;
        sim->nodes[sim->root_id].scale = 1.0f;
    }
}

int32_t qx_tree_apply_event(QxTreeSim* sim, const char* full_path, QxFileOp op) {
    if (!sim || !full_path || full_path[0] == '\0') return -1;

    char path_buf[QX_MAX_PATH_LEN];
    strncpy(path_buf, full_path, QX_MAX_PATH_LEN - 1);
    path_buf[QX_MAX_PATH_LEN - 1] = '\0';

    int32_t curr_parent = sim->root_id;
    char* token = strtok(path_buf, "/");
    char* next_token = NULL;

    while (token != NULL) {
        next_token = strtok(NULL, "/");
        bool is_leaf = (next_token == NULL);

        int32_t child_id = find_child(sim, curr_parent, token);

        if (!is_leaf) {
            // Intermediate directory
            if (child_id == -1) {
                if (op == QX_OP_DELETE) return -1; // Path doesn't exist
                child_id = alloc_node(sim, curr_parent, token, true);
                if (child_id == -1) return -1;
            }
            curr_parent = child_id;
        } else {
            // Target file node
            if (op == QX_OP_ADD) {
                if (child_id == -1) {
                    return alloc_node(sim, curr_parent, token, false);
                } else {
                    sim->nodes[child_id].state = QX_STATE_PULSING;
                    sim->nodes[child_id].pulse_timer = 1.0f;
                    return child_id;
                }
            } else if (op == QX_OP_MODIFY) {
                if (child_id == -1) {
                    // Treat modify on unseen file as add
                    return alloc_node(sim, curr_parent, token, false);
                }
                sim->nodes[child_id].state = QX_STATE_PULSING;
                sim->nodes[child_id].pulse_timer = 1.0f;
                return child_id;
            } else if (op == QX_OP_DELETE) {
                if (child_id != -1 && sim->nodes[child_id].state != QX_STATE_DYING) {
                    sim->nodes[child_id].state = QX_STATE_DYING;
                    detach_from_parent(sim, child_id);
                }
                return child_id;
            }
        }
        token = next_token;
    }
    return -1;
}

void qx_tree_step(QxTreeSim* sim, float dt) {
    if (!sim || !sim->nodes || dt <= 0.0f) return;
    if (dt > 0.05f) dt = 0.05f; // Clamp timestep for physics stability

    const float spring_k      = 14.0f;
    const float repulsion_k   = 1800.0f;
    const float damping       = 0.84f;
    const float growth_speed  = 4.5f;
    const float shrink_speed  = 3.5f;
    const float pulse_decay   = 2.2f;

    // 1. Update lifecycle states and scale animations
    for (int32_t i = 0; i < sim->node_count; ++i) {
        QxTreeNode* n = &sim->nodes[i];
        switch (n->state) {
            case QX_STATE_SPAWNING:
                n->scale += growth_speed * dt;
                if (n->scale >= 1.0f) {
                    n->scale = 1.0f;
                    n->state = QX_STATE_ACTIVE;
                }
                break;

            case QX_STATE_PULSING:
                n->pulse_timer -= pulse_decay * dt;
                if (n->pulse_timer <= 0.0f) {
                    n->pulse_timer = 0.0f;
                    n->scale = 1.0f;
                    n->state = QX_STATE_ACTIVE;
                } else {
                    // Smooth elastic pulse up to 1.45x radius
                    n->scale = 1.0f + 0.45f * sinf(n->pulse_timer * (float)M_PI);
                }
                break;

            case QX_STATE_DYING:
                n->scale -= shrink_speed * dt;
                if (n->scale <= 0.0f) {
                    n->scale = 0.0f;
                    n->state = QX_STATE_HIDDEN;
                }
                break;

            default:
                break;
        }
    }

    // 2. Pairwise repulsion between active nodes so branches fan out cleanly
    for (int32_t i = 0; i < sim->node_count; ++i) {
        QxTreeNode* a = &sim->nodes[i];
        if (a->state == QX_STATE_HIDDEN || i == sim->root_id) continue;

        for (int32_t j = i + 1; j < sim->node_count; ++j) {
            QxTreeNode* b = &sim->nodes[j];
            if (b->state == QX_STATE_HIDDEN || j == sim->root_id) continue;

            float dx = b->x - a->x;
            float dy = b->y - a->y;
            float dist_sq = dx * dx + dy * dy;

            // Only compute repulsion within local neighborhood (120px)
            if (dist_sq < 14400.0f) {
                if (dist_sq < 1.0f) dist_sq = 1.0f;
                float dist = sqrtf(dist_sq);
                float force = (repulsion_k * a->scale * b->scale) / dist_sq;
                float fx = (dx / dist) * force * dt;
                float fy = (dy / dist) * force * dt;

                a->vx -= fx;
                a->vy -= fy;
                b->vx += fx;
                b->vy += fy;
            }
        }
    }

    // 3. Parent-child Hookean spring attraction & velocity integration
    for (int32_t i = 0; i < sim->node_count; ++i) {
        QxTreeNode* n = &sim->nodes[i];
        if (n->state == QX_STATE_HIDDEN || i == sim->root_id) continue;

        int32_t pid = n->parent_id;
        if (pid >= 0 && pid < sim->node_count) {
            QxTreeNode* p = &sim->nodes[pid];
            float dx = p->x - n->x;
            float dy = p->y - n->y;
            float dist = sqrtf(dx * dx + dy * dy);

            // Target branch length scales with number of siblings
            float rest_len = (n->is_dir ? 42.0f : 26.0f) + (float)p->active_children * 1.2f;
if (dist > 0.001f) {
float displacement = dist - rest_len;
float force = spring_k * displacement;
n->vx += (dx / dist) * force * dt;
n->vy += (dy / dist) * force * dt;
}
}
n->vx *= damping;
n->vy *= damping;
n->x  += n->vx * dt;
n->y  += n->vy * dt;
}
}

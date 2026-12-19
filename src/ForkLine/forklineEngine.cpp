#include <cmath>
#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

namespace qelthrix::forkline {

struct Vec2 {
    float x = 0.0f;
    float y = 0.0f;
};

struct GraphNodeInput {
    std::string id;
    int32_t depth = 0;
    int32_t ahead_by = 0;
    int32_t behind_by = 0;
    bool is_target = false;
};

struct LayoutNode {
    std::string id;
    Vec2 position;
    float radius = 6.0f;
    float drift_angle = 0.0f;
};

class ForklineGraphLayout {
public:
    explicit ForklineGraphLayout(float layer_spacing = 140.0f, float sibling_spread = 75.0f)
        : layer_spacing_(layer_spacing), sibling_spread_(sibling_spread) {}

    std::vector<LayoutNode> computeLayout(const std::vector<GraphNodeInput>& nodes) const {
        std::unordered_map<int32_t, std::vector<GraphNodeInput>> layers;
        for (const auto& node : nodes) {
            layers[node.depth].push_back(node);
        }

        std::vector<LayoutNode> output;
        output.reserve(nodes.size());

        for (const auto& [depth, layer_nodes] : layers) {
            const float count = static_cast<float>(layer_nodes.size());
            const float start_y = -((count - 1.0f) * sibling_spread_) * 0.5f;

            for (size_t i = 0; i < layer_nodes.size(); ++i) {
                const auto& item = layer_nodes[i];
                const float divergence = static_cast<float>(item.ahead_by + item.behind_by);
                const float offset_x = std::log1p(divergence) * 12.0f;

                LayoutNode layout;
                layout.id = item.id;
                layout.position.x = static_cast<float>(depth) * layer_spacing_ + offset_x;
                layout.position.y = start_y + static_cast<float>(i) * sibling_spread_;
                layout.radius = item.is_target ? 11.0f : 6.5f;
                layout.drift_angle = std::atan2(
                    static_cast<float>(item.ahead_by - item.behind_by),
                    10.0f
                );

                output.push_back(std::move(layout));
            }
        }

        return output;
    }

private:
    float layer_spacing_;
    float sibling_spread_;
};

} // namespace qelthrix::forkline

extern "C" {

// C-ABI entry point for direct Swift interop without Objective-C++ wrappers
float forkline_compute_divergence_offset(int32_t ahead_by, int32_t behind_by) {
    const float total = static_cast<float>(ahead_by + behind_by);
    return std::log1p(total > 0.0f ? total : 0.0f) * 12.0f;
}

}

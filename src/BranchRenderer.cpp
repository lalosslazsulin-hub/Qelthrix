//=====================================================================
// QelthrixBranchRenderer.cpp
//=====================================================================

#include <string>
#include <unordered_map>
#include <algorithm>
#include <cmath>

struct BranchVisual
{
    float opacity = 0.0f;

    float targetOpacity = 0.0f;

    float wireframeIntensity = 0.0f;

    float pulseTime = 0.0f;
};

static std::unordered_map<
    std::string,
    BranchVisual
> gBranches;

extern "C"
void qxAnimateBranchOpacity(
    const char* branchID,
    float targetOpacity,
    float duration
)
{
    auto& branch =
        gBranches[branchID];

    branch.targetOpacity =
        std::clamp(
            targetOpacity,
            0.0f,
            1.0f
        );
}

extern "C"
void qxSetWireframeIntensity(
    const char* branchID,
    float intensity
)
{
    auto& branch =
        gBranches[branchID];

    branch.wireframeIntensity =
        std::clamp(
            intensity,
            0.0f,
            1.0f
        );

    branch.pulseTime = 0.0f;
}

static float Lerp(
    float a,
    float b,
    float t
)
{
    return a + (b - a) * t;
}

void UpdateBranches(
    float deltaTime
)
{
    for (
        auto& item : gBranches
    )
    {
        BranchVisual& branch =
            item.second;

        branch.opacity =
            Lerp(
                branch.opacity,
                branch.targetOpacity,
                deltaTime * 6.0f
            );

        if (
            branch.wireframeIntensity >
            0.001f
        )
        {
            branch.pulseTime +=
                deltaTime;

            const float pulse =
                0.5f +
                std::sin(
                    branch.pulseTime *
                    8.0f
                ) * 0.5f;

            branch.wireframeIntensity =
                std::max(
                    0.15f,
                    pulse * 0.6f
                );
        }
    }
}

struct ShaderData
{
    float opacity;

    float wireframe;
};

ShaderData BuildShaderData(
    const BranchVisual& branch
)
{
    ShaderData data{};

    data.opacity =
        branch.opacity;

    data.wireframe =
        branch.wireframeIntensity;

    return data;
}

void RenderBranch(
    const std::string& id
)
{
    auto it =
        gBranches.find(id);

    if (
        it ==
        gBranches.end()
    )
    {
        return;
    }

    ShaderData shader =
        BuildShaderData(
            it->second
        );

    // Example bindings:
    //
    // shader.opacity
    // -> branch alpha
    //
    // shader.wireframe
    // -> subtle wireframe overlay
    //
    // Fragment:
    //
    // finalColor =
    //     mix(
    //         baseColor,
    //         wireframeColor,
    //         shader.wireframe
    //     );
}

void CreatePullRequest(
    const std::string& branchID
)
{
    qxAnimateBranchOpacity(
        branchID.c_str(),
        1.0f,
        0.6f
    );

    qxSetWireframeIntensity(
        branchID.c_str(),
        1.0f
    );
}

void ClosePullRequest(
    const std::string& branchID
)
{
    qxAnimateBranchOpacity(
        branchID.c_str(),
        0.0f,
        0.35f
    );

    qxSetWireframeIntensity(
        branchID.c_str(),
        0.0f
    );
}
//=====================================================================

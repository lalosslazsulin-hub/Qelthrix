-- qelthrix_ai_face.lua
-- Generates deterministic AI facial traits from a contributor seed or embedding

local QelthrixAIFace = {}

-- Simple deterministic PRNG based on string seed (e.g., username or commit hash)
local function hash_seed(seed)
    local h = 2166136261
    for i = 1, #seed do
        h = (h ~ seed:byte(i)) * 16777619
        h = h & 0xFFFFFFFF
    end
    return h
end

local function next_float(state)
    state = (1664525 * state + 1013904223) & 0xFFFFFFFF
    return (state / 0xFFFFFFFF), state
end

-- Generates facial parameters driven by simulated AI style weights
function QelthrixAIFace.generate(seed, style_weights)
    style_weights = style_weights or { friendliness = 0.7, focus = 0.5, energy = 0.8 }
    local state = hash_seed(seed or "qelthrix_default")

    local r1, s1 = next_float(state)
    local r2, s2 = next_float(s1)
    local r3, _  = next_float(s2)

    -- Compute HSL-like RGB accent color
    local hue = math.floor(r1 * 360)
    local r = math.floor(128 + 127 * math.sin(math.rad(hue)))
    local g = math.floor(128 + 127 * math.sin(math.rad(hue + 120)))
    local b = math.floor(128 + 127 * math.sin(math.rad(hue + 240)))

    return {
        -- Base skin/visor colors
        bg_r = r, bg_g = g, bg_b = b,
        eye_r = 245, eye_g = 250, eye_b = 255,

        -- AI-derived facial geometry (normalized -1.0 to 1.0 or pixel offsets)
        eye_offset_x = math.floor(10 + r2 * 6),        -- Horizontal eye spacing
        eye_offset_y = math.floor(-4 + (1 - style_weights.focus) * 4),
        eye_radius   = math.floor(3 + style_weights.energy * 3),
        brow_tilt    = (style_weights.focus - 0.5) * 0.6, -- Radians
        mouth_curve  = (style_weights.friendliness - 0.3) * 12.0, -- Positive = smile
        mouth_width  = math.floor(12 + r3 * 8),
        blink_period_ms = math.floor(2200 + r1 * 1800)
    }
end

return QelthrixAIFace

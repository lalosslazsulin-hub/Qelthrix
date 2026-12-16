-- Statistics configuration for the Qelthrix visualization.
-- Lua module with small, reusable counters.

local Statistics = {}

Statistics.commits = 0
Statistics.files = 0
Statistics.contributors = 0

function Statistics.reset()
    Statistics.commits = 0
    Statistics.files = 0
    Statistics.contributors = 0
end

function Statistics.summary()
    return {
        commits = Statistics.commits,
        files = Statistics.files,
        contributors = Statistics.contributors
    }
end

return Statistics

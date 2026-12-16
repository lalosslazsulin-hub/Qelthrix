-- Reusable statistics for Qelthrix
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
    return Statistics.commits, Statistics.files, Statistics.contributors
end

return Statistics

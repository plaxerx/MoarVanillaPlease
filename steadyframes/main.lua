-- Steady Frames

SteadyFrames = SteadyFrames or {}

local VANILLA_BUDGET = 3e-4
local MAX_BUDGET     = 2e-3
local SCALE          = 4
local QUIET_GROWTH   = 48
local CEILING_FLOOR  = 300
local CEILING_ROOM   = 256

local stats = { budget = VANILLA_BUDGET, full = 0, last_ms = 0, baseline = nil }
SteadyFrames.stats = stats

local function mem_mb() return collectgarbage('count') / 1024 end

local function full_collect()
    local t0 = love.timer.getTime()
    collectgarbage('collect')
    stats.last_ms = (love.timer.getTime() - t0) * 1000
    stats.full = stats.full + 1
    stats.baseline = mem_mb()
    collectgarbage('stop')
end

local sf_nuGC = nuGC
function nuGC(time_budget, memory_ceiling, disable_otherwise)
    local mem = mem_mb()
    stats.baseline = stats.baseline or mem
    local base = stats.baseline
    local garbage = math.max(0, mem - base)
    stats.budget = math.min(MAX_BUDGET,
        (time_budget or VANILLA_BUDGET) * (1 + SCALE * garbage / math.max(base, 1)))
    local ceiling = math.max(memory_ceiling or CEILING_FLOOR, base + CEILING_ROOM)
    return sf_nuGC(stats.budget, ceiling, disable_otherwise)
end

local STATES = (G and G.STATES) or {}
local QUIET = { [STATES.SHOP or 5] = true, [STATES.BLIND_SELECT or 7] = true }
local last_state
local sf_update = Game.update
function Game:update(dt)
    sf_update(self, dt)
    local state = self.STATE
    if state ~= last_state then
        last_state = state
        if QUIET[state] and stats.baseline and mem_mb() - stats.baseline >= QUIET_GROWTH then
            full_collect()
        end
    end
end

local sf_delete_run = Game.delete_run
function Game:delete_run(...)
    local r = sf_delete_run(self, ...)
    full_collect()
    return r
end

-- Moar Stats Please - entry point

MSP = MSP or {}

--============================================================
-- Number helpers
--============================================================
function MSP.isnum(v)
    if is_number then return is_number(v) end
    return type(v) == 'number'
end

function MSP.plain(v)
    if type(v) == 'number' then return v end
    if to_number then
        local n = to_number(v)
        if type(n) == 'number' then return n end
    end
    return nil
end

function MSP.num(v, default)
    local n = MSP.plain(v)
    if n == nil or n ~= n then return default or 0 end
    return n
end

--============================================================
-- Magnitudes
--============================================================
local LOG10 = math.log10 or function(x) return math.log(x) / math.log(10) end

function MSP.mag(v)
    local m = { num = nil, log = -1e300, str = '0' }
    if v == nil then return m end

    local n = MSP.plain(v)
    if n and n == n and n ~= math.huge and n ~= -math.huge then
        m.num = n
        m.log = (n > 0) and LOG10(n) or ((n == 0) and -1e300 or -1e299)
    else
        if type(v) == 'table' then
            local e = MSP.plain(v.array and v.array[1]) or nil
            local layer = MSP.plain(v.sign) and MSP.plain(v.array and v.array[2]) or nil
            m.log = (layer and layer > 1) and 1e299 or (e or 1e299)
        else
            m.log = 1e299
        end
    end

    local ok, s = pcall(number_format, v)
    m.str = (ok and s) or tostring(m.num or '?')
    return m
end

function MSP.mag_gt(a, b)
    if not b then return true end
    if not a then return false end
    return (a.log or -1e300) > (b.log or -1e300)
end

--============================================================
-- Formatting
--============================================================
local function comma(n)
    local s = tostring(math.floor(n))
    local sign = ''
    if s:sub(1, 1) == '-' then sign, s = '-', s:sub(2) end
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    out = out:gsub('^,', '')
    return sign .. out
end

function MSP.format(v, fmt)
    if fmt == 'score' then
        if type(v) == 'table' and v.str then return v.str end
        local ok, s = pcall(number_format, v)
        return (ok and s) or '0'
    end

    local n = MSP.num(v)
    if fmt == 'money' then
        return (n < 0 and '-$' or '$') .. comma(math.abs(n))
    elseif fmt == 'pct' then
        return string.format('%.1f%%', n)
    elseif fmt == 'x' then
        return string.format('%.2fx', n)
    elseif fmt == 'avg' then
        return string.format('%.2f', n)
    elseif fmt == 'time' then
        local t = math.floor(n)
        local h, m, s = math.floor(t / 3600), math.floor(t / 60) % 60, t % 60
        if h > 0 then return string.format('%dh %02dm', h, m) end
        if m > 0 then return string.format('%dm %02ds', m, s) end
        return s .. 's'
    end
    return comma(n)
end

function MSP.today()
    local ok, s = pcall(os.date, '%Y-%m-%d')
    return (ok and s) or '?'
end

--============================================================
-- Content
--============================================================
assert(SMODS.load_file('stats/schema.lua'))()
assert(SMODS.load_file('stats/store.lua'))()
assert(SMODS.load_file('stats/track.lua'))()
assert(SMODS.load_file('stats/ui.lua'))()
assert(SMODS.load_file('stats/grid.lua'))()

--============================================================
-- Config tab (SMODS mod menu)
--============================================================
MSP.mod = SMODS.current_mod

local DEFAULTS = { run_tab = true, game_over_rows = true, run_log = true, run_log_max = 0 }

MSP.CFG = SMODS.current_mod.config or {}
for k, v in pairs(DEFAULTS) do
    if MSP.CFG[k] == nil then MSP.CFG[k] = v end
end
SMODS.current_mod.config = MSP.CFG

SMODS.current_mod.config_tab = function()
    local cfg = MSP.CFG
    local function toggle(label, ref)
        return { n = G.UIT.R, config = { align = 'cm', padding = 0.05 }, nodes = {
            create_toggle({ label = label, ref_table = cfg, ref_value = ref, w = 0, scale = 0.9, text_scale = 0.4 }),
        }}
    end

    return { n = G.UIT.ROOT, config = { align = 'cm', minh = 4, minw = 8, padding = 0.1, r = 0.1, colour = G.C.CLEAR }, nodes = {
        { n = G.UIT.R, config = { align = 'cm', padding = 0.1 }, nodes = {
            { n = G.UIT.T, config = { text = 'Moar Stats Please', scale = 0.5, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        }},
        toggle('Stats tab in Run Info', 'run_tab'),
        toggle('Extra rows on the Game Over screen', 'game_over_rows'),
        toggle('Keep a history of finished runs', 'run_log'),
        { n = G.UIT.R, config = { align = 'cm', padding = 0.15 }, nodes = {
            UIBox_button({
                label = { 'Career Stats' },
                button = 'mstat_open_career',
                colour = G.C.GREEN, minw = 4, minh = 0.6, scale = 0.4,
            }),
        }},
        { n = G.UIT.R, config = { align = 'cm', padding = 0.08, maxw = 7 }, nodes = {
            { n = G.UIT.T, config = { text = 'Career stats are kept per profile, split across normal and seeded runs.',
                                      scale = 0.3, colour = G.C.UI.TEXT_INACTIVE } },
        }},
    }}
end

-- Moar Stats Please - the store

MSP.VERSION = 3

local DOUBLE_MAX = 1.7976931348623157e308

--============================================================
-- Bucket
--============================================================
MSP.BUCKETS = {
    { id = 'normal', label = 'Normal' },
    { id = 'seeded', label = 'Seeded' },
}

function MSP.bucket_id()
    local g = G.GAME
    if not g then return 'normal' end
    if g.challenge then return nil end
    if g.seeded then return 'seeded' end
    return 'normal'
end

--============================================================
-- Phase
--============================================================
MSP.PHASES = {
    { id = 'all',     label = 'All' },
    { id = 'base',    label = 'Ante 8' },
    { id = 'endless', label = 'Endless' },
}

MSP.endless = false

function MSP.refresh_phase()
    local g = G and G.GAME
    MSP.endless = not not (g and g.round_resets and g.win_ante
        and MSP.num(g.round_resets.ante) > MSP.num(g.win_ante))
end

local ENDLESS = '_endless'

--============================================================
-- Career store
--============================================================
local function new_bucket()
    return { t = {}, records = {}, groups = {} }
end

function MSP.stake_key_for(index)
    if SMODS and SMODS.stake_from_index then
        local ok, k = pcall(SMODS.stake_from_index, index)
        if ok and k then return k end
    end
    local center = G.P_CENTER_POOLS and G.P_CENTER_POOLS.Stake and G.P_CENTER_POOLS.Stake[index]
    return center and center.key or nil
end

--============================================================
-- Migration
--============================================================

local function remap_group(g, to_new)
    if type(g) ~= 'table' then return end
    local moves = {}
    for k in pairs(g) do
        local nk = to_new(k)
        if nk and nk ~= k then moves[#moves + 1] = { k, nk } end
    end
    for _, m in ipairs(moves) do
        local old, new = m[1], m[2]
        local src, dst = g[old], g[new]
        g[old] = nil
        if not dst then
            g[new] = src
        else
            for f, v in pairs(src) do
                if f:sub(-4) == '_log' then
                    local base = f:sub(1, -5)
                    if not dst[f] or v > dst[f] then
                        dst[f] = v
                        dst[base .. '_str'] = src[base .. '_str']
                        dst[base .. '_num'] = src[base .. '_num']
                    end
                elseif not MSP.is_mag_field(f) then
                    dst[f] = (dst[f] or 0) + v
                end
            end
        end
    end
end

local MIGRATIONS = {
    [2] = function(st)
        local function key_for(part)
            if not part:match('^%d+$') then return nil end
            return MSP.stake_key_for(tonumber(part))
        end

        for _, bucket in pairs(st.buckets or {}) do
            local g = bucket.groups or {}
            remap_group(g.stakes, key_for)
            for _, gid in ipairs({ 'deck_stakes', 'sleeve_stakes', 'combo_stakes' }) do
                remap_group(g[gid], function(k)
                    local head, tail = k:match('^(.*)@([^@]+)$')
                    if not head then return nil end
                    local nk = key_for(tail)
                    return nk and (head .. '@' .. nk) or nil
                end)
            end
        end

        for _, rec in ipairs(st.runs or {}) do
            if not rec.stake_key and rec.stake then
                rec.stake_key = MSP.stake_key_for(MSP.num(rec.stake, 1))
            end
        end
    end,

    [3] = function(st)
        local WIPE_RECORDS  = { 'best_hand', 'best_chips', 'best_mult', 'best_overkill' }
        local WIPE_COUNTERS = { 'total_score', 'cards_scored', 'cards_unscored' }

        for _, bucket in pairs(st.buckets or {}) do
            local recs, t = bucket.records or {}, bucket.t or {}
            for _, k in ipairs(WIPE_RECORDS) do recs[k] = nil end
            for _, k in ipairs(WIPE_COUNTERS) do t[k] = nil end

            for _, e in pairs((bucket.groups or {}).hands or {}) do
                e.best_log, e.best_str, e.best_num = nil, nil, nil
            end
        end

        for _, rec in ipairs(st.runs or {}) do rec.best_hand = nil end
    end,
}

local function migrate(st)
    local from = math.floor(MSP.num(st.v, 1))
    if from >= MSP.VERSION then
        return
    end

    for v = from + 1, MSP.VERSION do
        local step = MIGRATIONS[v]
        if step then
            local ok, err = pcall(step, st)
            if not ok then
                if sendWarnMessage then
                    sendWarnMessage(('migration to v%d failed: %s'):format(v, tostring(err)), 'MoarVanillaPlease')
                end
                st.v = v - 1
                return
            end
        end
    end
    st.v = MSP.VERSION
end

local cached_owner, cached_store

function MSP.profile()
    if not (G and G.PROFILES and G.SETTINGS and G.PROFILES[G.SETTINGS.profile]) then return nil end
    local p = G.PROFILES[G.SETTINGS.profile]
    if cached_owner == p and cached_store and p.mstat == cached_store then return cached_store end

    if not p.mstat then
        p.mstat = { v = MSP.VERSION, buckets = {}, runs = {} }
    end
    local st = p.mstat
    st.buckets = st.buckets or {}
    st.runs = st.runs or {}

    migrate(st)
    for _, b in ipairs(MSP.BUCKETS) do
        st.buckets[b.id] = st.buckets[b.id] or new_bucket()
        local bk = st.buckets[b.id]
        bk.t, bk.records, bk.groups = bk.t or {}, bk.records or {}, bk.groups or {}
    end
    cached_owner, cached_store = p, st
    return st
end

function MSP.career(bucket)
    local id = bucket or MSP.bucket_id()
    if not id then return nil end
    local st = MSP.profile()
    if not st then return nil end
    return st.buckets[id]
end

local save_pending = false

function MSP.mark_dirty()
    save_pending = true
end

function MSP.save_now()
    if not save_pending then return end
    save_pending = false
    if G and G.save_settings then pcall(function() G:save_settings() end) end
end

--============================================================
-- Run store
--============================================================
function MSP.run()
    if not G or not G.GAME then return nil end
    local g = G.GAME
    local m = g.mstat
    if m and m.t and m.records and m.groups and m.flushed and m.meta then return m end
    if not g.mstat then
        g.mstat = {
            v = MSP.VERSION,
            t = {}, flushed = {}, records = {}, groups = {}, flushed_groups = {},
            meta = {}, time = 0, finished = false,
        }
    end
    local r = g.mstat
    r.t, r.flushed, r.records, r.groups = r.t or {}, r.flushed or {}, r.records or {}, r.groups or {}
    r.flushed_groups, r.meta = r.flushed_groups or {}, r.meta or {}
    return r
end

--============================================================
-- Writing
--============================================================
local function add(t, key, n)
    local cur = t[key] or 0
    local v = cur + n
    if v ~= v then return end
    if v > DOUBLE_MAX then v = DOUBLE_MAX end
    if v < -DOUBLE_MAX then v = -DOUBLE_MAX end
    t[key] = v
end

function MSP.inc(key, n)
    local r = MSP.run()
    if not r then return end
    add(r.t, key, MSP.num(n == nil and 1 or n))
end

function MSP.tally(group, key, field, n)
    local r = MSP.run()
    if not (r and key) then return end
    key, field = tostring(key), field or 'n'

    local g = r.groups[group]
    if not g then
        g = {}
        r.groups[group] = g
    end
    local e = g[key]
    if not e then
        e = {}
        g[key] = e
    end
    local v = MSP.num(n == nil and 1 or n)
    add(e, field, v)
    if MSP.endless then add(e, field .. ENDLESS, v) end
end

function MSP.tally_best(group, key, value, prefix)
    local r = MSP.run()
    if not (r and key) then return end
    local m = MSP.mag(value)
    if m.log <= -1e300 then return end

    local g = r.groups[group]
    if not g then
        g = {}
        r.groups[group] = g
    end
    key = tostring(key)
    local e = g[key]
    if not e then
        e = {}
        g[key] = e
    end
    prefix = prefix or 'best'
    local function put(p)
        local lk, sk, nk = p .. '_log', p .. '_str', p .. '_num'
        if not e[lk] or m.log > e[lk] then
            e[lk], e[sk], e[nk] = m.log, m.str, m.num
        end
    end
    put(prefix)
    put(prefix .. (MSP.endless and ENDLESS or '_base'))
end

--============================================================
-- Reading a group entry for a phase
--============================================================
function MSP.field_for(entry, field, phase)
    if not entry then return 0 end
    if phase == 'endless' then return MSP.num(entry[field .. ENDLESS]) end
    local total = MSP.num(entry[field])
    if phase == 'base' then return math.max(0, total - MSP.num(entry[field .. ENDLESS])) end
    return total
end

function MSP.mag_for(entry, prefix, phase)
    if not entry then return nil end
    prefix = prefix or 'best'

    local function get(p)
        local l = entry[p .. '_log']
        if l == nil then return nil end
        return { log = l, str = entry[p .. '_str'], num = entry[p .. '_num'] }
    end

    if phase == 'endless' then return get(prefix .. ENDLESS) end
    if phase == 'base' then return get(prefix .. '_base') end

    local best
    for _, p in ipairs({ prefix, prefix .. '_base', prefix .. ENDLESS }) do
        local e = get(p)
        if e and (not best or MSP.num(e.log, -1e300) > MSP.num(best.log, -1e300)) then best = e end
    end
    return best
end

function MSP.is_mag_field(f)
    return f:sub(-4) == '_log' or f:sub(-4) == '_str' or f:sub(-4) == '_num'
end

function MSP.tally_get(store, group, key, field)
    local g = store and store.groups and store.groups[group]
    local e = g and g[tostring(key)]
    return e and MSP.num(e[field or 'n']) or 0
end

--============================================================
-- Records
--============================================================
local REC_BY_KEY = {}
for _, r in ipairs(MSP.RECORDS) do REC_BY_KEY[r.key] = r end

function MSP.record(key, value, ctx)
    local def = REC_BY_KEY[key]
    local r = MSP.run()
    if not (def and r) then return end
    local m = MSP.mag(value)
    if m.log <= -1e300 and not def.lowest then return end

    local cur = r.records[key]
    local better
    if not cur then better = true
    elseif def.lowest then better = (m.log < (cur.log or 1e300))
    else better = (m.log > (cur.log or -1e300)) end
    if not better then return end

    ctx = ctx or {}
    r.records[key] = {
        num = m.num, log = m.log, str = m.str,
        seed = ctx.seed, deck = ctx.deck, stake = ctx.stake, date = ctx.date or MSP.today(),
    }
end

local function offer_record(c, key, entry)
    local def = REC_BY_KEY[key]
    local cur = c.records[key]
    local better
    if not cur then better = true
    elseif def and def.lowest then better = (entry.log or 1e300) < (cur.log or 1e300)
    else better = (entry.log or -1e300) > (cur.log or -1e300) end
    if better then c.records[key] = entry end
end

function MSP.record_text(def, entry)
    if not entry then return '-' end
    if def.fmt == 'score' then return entry.str or '0' end
    return MSP.format(entry.num or 0, def.fmt)
end

--============================================================
-- Flushing run -> career
--============================================================
local function fold_groups(r, c)
    r.flushed_groups = r.flushed_groups or {}
    for gid, g in pairs(r.groups) do
        c.groups[gid] = c.groups[gid] or {}
        r.flushed_groups[gid] = r.flushed_groups[gid] or {}
        local cg, fg = c.groups[gid], r.flushed_groups[gid]

        for key, fields in pairs(g) do
            cg[key] = cg[key] or {}
            fg[key] = fg[key] or {}
            local ce, fe = cg[key], fg[key]

            for f, v in pairs(fields) do
                if f:sub(-4) == '_log' then
                    local base = f:sub(1, -5)
                    if not ce[f] or MSP.num(v) > MSP.num(ce[f]) then
                        ce[f] = v
                        ce[base .. '_str'] = fields[base .. '_str']
                        ce[base .. '_num'] = fields[base .. '_num']
                    end
                elseif not MSP.is_mag_field(f) then
                    local delta = MSP.num(v) - MSP.num(fe[f])
                    if delta ~= 0 then
                        add(ce, f, delta)
                        fe[f] = v
                    end
                end
            end
        end
    end
end

function MSP.flush(run, career)
    local r = run or MSP.run()
    local c = career or MSP.career(run and run.meta and run.meta.bucket or nil)
    if not (r and c) then return end

    for key, v in pairs(r.t) do
        local delta = MSP.num(v) - MSP.num(r.flushed[key])
        if delta ~= 0 then
            add(c.t, key, delta)
            r.flushed[key] = v
        end
    end

    fold_groups(r, c)
    for key, entry in pairs(r.records) do offer_record(c, key, entry) end

    MSP.mark_dirty()
    MSP.save_now()
end

function MSP.abandon(r)
    if not r or r.finished then return end
    local c = MSP.career(r.meta and r.meta.bucket)
    if not c then return end
    r.finished = true
    MSP.flush(r, c)
    add(c.t, 'runs_abandoned', 1)
    MSP.mark_dirty()
    MSP.save_now()
end

--============================================================
-- Run lifecycle
--============================================================
function MSP.run_ctx()
    local r = MSP.run()
    local m = r and r.meta or {}
    return { seed = m.seed, deck = m.deck, stake = m.stake, date = MSP.today() }
end

local function deck_key()
    local b = G.GAME and G.GAME.selected_back
    local c = b and b.effect and b.effect.center
    return (c and c.key) or (b and b.name) or '?'
end

local function stake_key_for(index)
    if SMODS and SMODS.stake_from_index then
        local ok, k = pcall(SMODS.stake_from_index, index)
        if ok and k then return k end
    end
    local center = G.P_CENTER_POOLS and G.P_CENTER_POOLS.Stake and G.P_CENTER_POOLS.Stake[index]
    return (center and center.key) or ('stake_' .. tostring(index))
end

function MSP.matrix_key(...)
    local parts = {}
    for _, v in ipairs({ ... }) do parts[#parts + 1] = tostring(v) end
    return table.concat(parts, '@')
end

local function sleeve_key()
    local s = G.GAME and (G.GAME.selected_sleeve or (G.GAME.selected_back and G.GAME.selected_back.sleeve))
    if type(s) == 'table' then return s.key or s.name end
    return s
end

function MSP.begin_run()
    local r = MSP.run()
    if not r then return end
    MSP.active_run = r
    if r.meta.started then return end

    r.meta = {
        started  = true,
        bucket   = MSP.bucket_id(),
        seed     = G.GAME.pseudorandom and G.GAME.pseudorandom.seed or '?',
        deck     = deck_key(),
        sleeve   = sleeve_key(),
        stake    = MSP.num(G.GAME.stake, 1),
        stake_key = stake_key_for(MSP.num(G.GAME.stake, 1)),
        challenge = G.GAME.challenge,
        date     = MSP.today(),
    }

    local c = MSP.career()
    if c then
        add(c.t, 'runs_started', 1)
        MSP.tally('decks', r.meta.deck, 'plays')
        MSP.tally('stakes', r.meta.stake_key, 'plays')
        if r.meta.sleeve then MSP.tally('sleeves', r.meta.sleeve, 'plays') end
    end
    MSP.refresh_phase()
    MSP.flush()
end

local function apply_streak(c, won)
    c.streak = c.streak or { win = 0, loss = 0 }
    if won then
        c.streak.win, c.streak.loss = c.streak.win + 1, 0
        MSP.record('win_streak', c.streak.win)
    else
        c.streak.loss, c.streak.win = c.streak.loss + 1, 0
        MSP.record('loss_streak', c.streak.loss)
    end
end

function MSP.finish_run(result, extra)
    local r = MSP.run()
    if not r or r.finished then return end

    local c = MSP.career()
    if not c then
        r.finished = true
        MSP.active_run = nil
        return
    end
    r.finished = true
    MSP.active_run = nil
    extra = extra or {}

    add(c.t, result == 'win' and 'runs_won' or result == 'loss' and 'runs_lost' or 'runs_abandoned', 1)
    local won = (result == 'win')
    if result ~= 'quit' then
        apply_streak(c, won)
        local field = won and 'wins' or 'losses'
        MSP.tally('decks', r.meta.deck, field)
        MSP.tally('stakes', r.meta.stake_key, field)
        if r.meta.sleeve then MSP.tally('sleeves', r.meta.sleeve, field) end

        local sk, deck, sleeve = r.meta.stake_key, r.meta.deck, r.meta.sleeve
        if sk and deck then
            MSP.tally('deck_stakes', MSP.matrix_key(deck, sk), field)
            if sleeve then
                MSP.tally('sleeve_stakes', MSP.matrix_key(sleeve, sk), field)
                MSP.tally('combo_stakes', MSP.matrix_key(deck, sleeve, sk), field)
            end
        end
        if G.jokers and G.jokers.cards then
            for _, card in ipairs(G.jokers.cards) do
                local k = card.config and card.config.center_key
                if k then MSP.tally('jokers', k, field) end
            end
        end
    end

    local ctx = MSP.run_ctx()
    MSP.record('longest_run', r.time, ctx)
    if won then
        MSP.record('fastest_win', r.time, ctx)
        MSP.record('fewest_hands_win', MSP.num(r.t.hands_played), ctx)
    end

    if MSP.CFG and MSP.CFG.run_log then
        MSP.log_run(result, extra)
    end

    MSP.flush()
end

--============================================================
-- Run log
--============================================================
function MSP.log_run(result, extra)
    local st = MSP.profile()
    local r = MSP.run()
    if not (st and r) then return end

    local jokers = {}
    if G.jokers and G.jokers.cards then
        for _, card in ipairs(G.jokers.cards) do
            jokers[#jokers + 1] = card.config and card.config.center_key
        end
    end

    local best = r.records.best_hand
    st.runs[#st.runs + 1] = {
        date      = r.meta.date or MSP.today(),
        bucket    = r.meta.bucket,
        seed      = r.meta.seed,
        deck      = r.meta.deck,
        sleeve    = r.meta.sleeve,
        stake     = r.meta.stake,
        stake_key = r.meta.stake_key,
        challenge = r.meta.challenge,
        result    = result,
        ante      = MSP.num(G.GAME and G.GAME.round_resets and G.GAME.round_resets.ante),
        round     = MSP.num(G.GAME and G.GAME.round),
        hands     = MSP.num(r.t.hands_played),
        discards  = MSP.num(r.t.discards_used),
        best_hand = best and best.str or '0',
        earned    = MSP.num(r.t.earned_total),
        time      = math.floor(MSP.num(r.time)),
        jokers    = jokers,
        beaten_by = extra.beaten_by,
    }

    local cap = MSP.num(MSP.CFG and MSP.CFG.run_log_max)
    if cap > 0 then
        while #st.runs > cap do table.remove(st.runs, 1) end
    end
end

--============================================================
-- Reading for display
--============================================================
function MSP.stat_value(store, entry)
    if not store then return 0 end
    if entry.derive then return entry.derive(store.t or {}) end
    return MSP.num((store.t or {})[entry.key])
end

function MSP.combined_career()
    local st = MSP.profile()
    if not st then return nil end
    local out = new_bucket()
    for _, b in ipairs(MSP.BUCKETS) do
        local bk = st.buckets[b.id]
        if bk then
            for k, v in pairs(bk.t or {}) do add(out.t, k, MSP.num(v)) end
            for k, e in pairs(bk.records or {}) do offer_record(out, k, e) end
            for gid, g in pairs(bk.groups or {}) do
                out.groups[gid] = out.groups[gid] or {}
                for key, fields in pairs(g) do
                    local oe = out.groups[gid][key] or {}
                    out.groups[gid][key] = oe
                    for f, v in pairs(fields) do
                        if f:sub(-4) == '_log' then
                            local base = f:sub(1, -5)
                            if not oe[f] or MSP.num(v) > MSP.num(oe[f]) then
                                oe[f] = v
                                oe[base .. '_str'] = fields[base .. '_str']
                                oe[base .. '_num'] = fields[base .. '_num']
                            end
                        elseif not MSP.is_mag_field(f) then
                            add(oe, f, MSP.num(v))
                        end
                    end
                end
            end
        end
    end
    return out
end

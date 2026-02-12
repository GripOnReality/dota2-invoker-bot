-------------------------------------------------------------------------------
-- lib/map_awareness.lua — Map awareness, missing-hero tracking & danger
-- estimation for the Invoker bot (Dota 2 Bot API)
--
-- Tracks when each enemy hero was last visible, estimates danger levels,
-- and provides safety heuristics so the bot can avoid ganks in PvP games.
-------------------------------------------------------------------------------
local Utils = require(GetScriptDirectory() .. "/lib/utils")

local MapAwareness = {}

-------------------------------------------------------------------------------
-- CONSTANTS
-------------------------------------------------------------------------------

-- Seconds an enemy must be unseen to count as "missing"
local MISSING_THRESHOLD          = 10
-- Seconds threshold for ShouldPlaySafe
local SAFE_PLAY_MISSING_SECONDS  = 15
-- Danger score below which farming is considered safe
local SAFE_FARM_DANGER_THRESHOLD = 0.35
-- Maximum enemies missing before IsSafeToFarm returns false
local SAFE_FARM_MAX_MISSING      = 1
-- Approximate Y-coordinate of the river centre line (world units)
local RIVER_Y                    = 0
-- Distance considered "near" a tower for safety calculations
local TOWER_SAFE_RADIUS          = 1300
-- Peak gank window (seconds of game time)
local GANK_WINDOW_START          = 360   -- 6 min
local GANK_WINDOW_END            = 1800  -- 30 min

-------------------------------------------------------------------------------
-- INTERNAL STATE — keyed by enemy player_id
--   .last_seen_time      : DotaTime() when last visible
--   .last_seen_location  : Vector position when last visible
--   .is_alive            : cached alive flag
-------------------------------------------------------------------------------
local enemy_data = {}

-- Set to true after the first call to TrackMissing
local initialized = false

-------------------------------------------------------------------------------
-- Helper: safe wrapper around GetHeroLastSeenInfo
-- Returns (time_since_seen, location) or (nil, nil) on failure.
-------------------------------------------------------------------------------
local function SafeGetLastSeen(player_id)
    local ok, info = pcall(GetHeroLastSeenInfo, player_id)
    if not ok or info == nil then
        return nil, nil
    end
    -- API returns table array; entry [1] has the data
    local entry = info[1]
    if entry == nil then return nil, nil end
    local time_since = entry.time_since_seen
    local location   = entry.location
    return time_since, location
end

-------------------------------------------------------------------------------
-- Helper: get all enemy player IDs safely
-------------------------------------------------------------------------------
local function GetEnemyPlayerIDs()
    local opposing = GetOpposingTeam()
    if opposing == nil then return {} end
    local players = GetTeamPlayers(opposing)
    if players == nil then return {} end
    return players
end

-------------------------------------------------------------------------------
-- 1. TrackMissing(bot)
--    Call once per frame. Updates internal tracking tables for every enemy hero.
-------------------------------------------------------------------------------
function MapAwareness.TrackMissing(bot)
    if bot == nil then return end

    local game_time  = DotaTime()
    local enemy_ids  = GetEnemyPlayerIDs()

    for _, pid in pairs(enemy_ids) do
        -- Initialise entry on first encounter
        if enemy_data[pid] == nil then
            enemy_data[pid] = {
                last_seen_time     = game_time,
                last_seen_location = nil,
                is_alive           = true,
            }
        end

        -- Update alive status (nil-safe)
        local alive = IsHeroAlive(pid)
        if alive ~= nil then
            enemy_data[pid].is_alive = alive
        end

        -- Query engine for last-seen info
        local time_since, location = SafeGetLastSeen(pid)

        if time_since ~= nil and time_since == 0 then
            -- Hero is currently visible — update timestamp & location
            enemy_data[pid].last_seen_time     = game_time
            enemy_data[pid].last_seen_location = location
        elseif time_since ~= nil then
            -- Hero not visible; derive last-seen time from offset
            enemy_data[pid].last_seen_time = game_time - time_since
            if location ~= nil then
                enemy_data[pid].last_seen_location = location
            end
        end
        -- If time_since is nil we leave old data intact (stale but better than nothing)
    end

    initialized = true
end

-------------------------------------------------------------------------------
-- 2. GetMissingCount()
--    Returns the number of enemy heroes not seen for > MISSING_THRESHOLD seconds.
-------------------------------------------------------------------------------
function MapAwareness.GetMissingCount()
    local count     = 0
    local game_time = DotaTime()

    for pid, data in pairs(enemy_data) do
        if data.is_alive then
            local elapsed = game_time - (data.last_seen_time or 0)
            if elapsed > MISSING_THRESHOLD then
                count = count + 1
            end
        end
    end

    return count
end

-------------------------------------------------------------------------------
-- 3. GetMissingDuration(player_id)
--    Returns seconds since the given enemy was last seen, or 0 if visible.
--    Returns -1 if the player_id is unknown.
-------------------------------------------------------------------------------
function MapAwareness.GetMissingDuration(player_id)
    if player_id == nil then return -1 end

    local data = enemy_data[player_id]
    if data == nil then return -1 end

    local game_time = DotaTime()
    local elapsed   = game_time - (data.last_seen_time or 0)
    return math.max(0, elapsed)
end

-------------------------------------------------------------------------------
-- 4. GetDangerLevel(bot)
--    Returns a value in [0, 1] representing how dangerous the bot's current
--    situation is. Higher = more dangerous.
--
--    Factors (each normalised to 0-1 then weighted):
--      a) Missing enemy count               weight 0.30
--      b) Average missing duration           weight 0.15
--      c) Distance from nearest safe tower   weight 0.25
--      d) Game-time gank likelihood          weight 0.10
--      e) Bot HP percentage (inverted)       weight 0.20
-------------------------------------------------------------------------------
function MapAwareness.GetDangerLevel(bot)
    if bot == nil then return 0 end

    local game_time = DotaTime()

    ---------- (a) Missing enemy count (0-5 mapped to 0-1) --------------------
    local missing_count = MapAwareness.GetMissingCount()
    local missing_score = Utils.Clamp(missing_count / 5, 0, 1)

    ---------- (b) Average missing duration ------------------------------------
    local total_duration = 0
    local missing_n      = 0
    for pid, data in pairs(enemy_data) do
        if data.is_alive then
            local elapsed = game_time - (data.last_seen_time or 0)
            if elapsed > MISSING_THRESHOLD then
                total_duration = total_duration + elapsed
                missing_n      = missing_n + 1
            end
        end
    end
    -- Normalise: 60 s average missing → score 1.0
    local avg_duration  = (missing_n > 0) and (total_duration / missing_n) or 0
    local duration_score = Utils.Clamp(avg_duration / 60, 0, 1)

    ---------- (c) Distance from nearest safe tower ----------------------------
    local tower_loc  = MapAwareness.GetNearestSafeTower(bot)
    local tower_dist = 0
    if tower_loc ~= nil then
        tower_dist = Utils.GetDistance(bot, tower_loc)
    else
        tower_dist = 9999  -- no tower alive — very dangerous
    end
    -- Normalise: 3000+ units from tower → score 1.0
    local distance_score = Utils.Clamp(tower_dist / 3000, 0, 1)

    ---------- (d) Game-time gank likelihood -----------------------------------
    local time_score = 0
    if game_time >= GANK_WINDOW_START and game_time <= GANK_WINDOW_END then
        -- Peak gank window
        time_score = 0.8
    elseif game_time > GANK_WINDOW_END then
        -- Late game: ganks still happen but less frequent roaming
        time_score = 0.4
    else
        -- Very early game: ganks rare
        time_score = 0.1
    end

    ---------- (e) Bot HP percentage (lower HP = more danger) ------------------
    local hp_pct   = Utils.GetHPPercent(bot)        -- 0-1
    local hp_score = Utils.Clamp(1 - hp_pct, 0, 1)  -- invert

    ---------- Weighted sum ----------------------------------------------------
    local danger = (missing_score  * 0.30)
                 + (duration_score * 0.15)
                 + (distance_score * 0.25)
                 + (time_score     * 0.10)
                 + (hp_score       * 0.20)

    return Utils.Clamp(danger, 0, 1)
end

-------------------------------------------------------------------------------
-- 5. IsSafeToFarm(bot)
--    Returns true when the danger level is below threshold AND at most
--    SAFE_FARM_MAX_MISSING enemies are unaccounted for.
-------------------------------------------------------------------------------
function MapAwareness.IsSafeToFarm(bot)
    if bot == nil then return false end

    local danger  = MapAwareness.GetDangerLevel(bot)
    local missing = MapAwareness.GetMissingCount()

    return (danger < SAFE_FARM_DANGER_THRESHOLD) and (missing <= SAFE_FARM_MAX_MISSING)
end

-------------------------------------------------------------------------------
-- 6. ShouldPlaySafe(bot)
--    Returns true when 2+ enemies have been missing for > SAFE_PLAY_MISSING_SECONDS
--    AND the bot is extended past the river line (towards enemy territory).
-------------------------------------------------------------------------------
function MapAwareness.ShouldPlaySafe(bot)
    if bot == nil then return false end

    local game_time       = DotaTime()
    local long_missing    = 0

    for pid, data in pairs(enemy_data) do
        if data.is_alive then
            local elapsed = game_time - (data.last_seen_time or 0)
            if elapsed > SAFE_PLAY_MISSING_SECONDS then
                long_missing = long_missing + 1
            end
        end
    end

    if long_missing < 2 then
        return false
    end

    -- Determine if bot is extended past the river.
    -- Radiant base is bottom-left (negative Y), Dire is top-right (positive Y).
    -- "Past the river" means the bot crossed the Y = RIVER_Y line towards the enemy.
    local bot_loc = bot:GetLocation()
    if bot_loc == nil then return true end  -- can't determine position → play safe

    local my_team = GetTeam()
    -- bot_loc[2] is the Y component in the Dota 2 Bot API Vector
    local bot_y = bot_loc[2] or 0
    if my_team == TEAM_RADIANT then
        -- Radiant: past river when Y > RIVER_Y
        if bot_y > RIVER_Y then
            return true
        end
    elseif my_team == TEAM_DIRE then
        -- Dire: past river when Y < RIVER_Y
        if bot_y < RIVER_Y then
            return true
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- 7. GetNearestSafeTower(bot)
--    Returns the *location* (Vector) of the nearest alive friendly tower,
--    or nil if no friendly tower is found.
-------------------------------------------------------------------------------
function MapAwareness.GetNearestSafeTower(bot)
    if bot == nil then return nil end

    local my_team = GetTeam()
    if my_team == nil then return nil end

    local best_loc  = nil
    local best_dist = 999999

    -- Dota 2 Bot API tower indices:
    --   TOWER_TOP_1 = 0, TOWER_TOP_2 = 1, TOWER_TOP_3 = 2
    --   TOWER_MID_1 = 3, TOWER_MID_2 = 4, TOWER_MID_3 = 5
    --   TOWER_BOT_1 = 6, TOWER_BOT_2 = 7, TOWER_BOT_3 = 8
    --   TOWER_BASE_1 = 9, TOWER_BASE_2 = 10
    for i = 0, 10 do
        local tower = GetTower(my_team, i)
        if tower ~= nil and tower:IsAlive() then
            local tower_loc = tower:GetLocation()
            if tower_loc ~= nil then
                local dist = Utils.GetDistance(bot, tower_loc)
                if dist < best_dist then
                    best_dist = dist
                    best_loc  = tower_loc
                end
            end
        end
    end

    return best_loc
end

-------------------------------------------------------------------------------
-- 8. EstimateGankProbability(bot)
--    Returns a value in [0, 1] representing the probability of an incoming gank.
--
--    Heuristic combines:
--      a) Number of missing enemies                              weight 0.35
--      b) How long they have been missing (sweet spot 20-50 s)   weight 0.20
--      c) Bot's distance from safe tower                         weight 0.20
--      d) Game-time gank window                                  weight 0.10
--      e) Visible nearby allies (more = less likely target)      weight 0.15
-------------------------------------------------------------------------------
function MapAwareness.EstimateGankProbability(bot)
    if bot == nil then return 0 end

    local game_time = DotaTime()

    ---------- (a) Missing enemies (2-3 missing is prime gank territory) -------
    local missing_count  = MapAwareness.GetMissingCount()
    local missing_factor = 0
    if missing_count == 0 then
        missing_factor = 0
    elseif missing_count == 1 then
        missing_factor = 0.25
    elseif missing_count == 2 then
        missing_factor = 0.70
    elseif missing_count == 3 then
        missing_factor = 0.90
    else
        missing_factor = 1.0
    end

    ---------- (b) Missing duration sweet-spot ---------------------------------
    -- Ganks typically arrive 20-50 s after heroes disappear from map.
    -- Very short (<10 s) or very long (>90 s) = less likely to be a gank rotation.
    local max_relevant_dur = 0
    for pid, data in pairs(enemy_data) do
        if data.is_alive then
            local elapsed = game_time - (data.last_seen_time or 0)
            if elapsed > MISSING_THRESHOLD and elapsed > max_relevant_dur then
                max_relevant_dur = elapsed
            end
        end
    end
    local duration_factor = 0
    if max_relevant_dur >= 20 and max_relevant_dur <= 50 then
        -- Sweet-spot: high probability
        duration_factor = 1.0
    elseif max_relevant_dur > 50 and max_relevant_dur <= 90 then
        -- Tapering off
        duration_factor = Utils.Clamp(1.0 - ((max_relevant_dur - 50) / 40), 0, 1)
    elseif max_relevant_dur > 10 and max_relevant_dur < 20 then
        -- Building up
        duration_factor = Utils.Clamp((max_relevant_dur - 10) / 10, 0, 1)
    else
        duration_factor = 0
    end

    ---------- (c) Distance from nearest safe tower ----------------------------
    local tower_loc  = MapAwareness.GetNearestSafeTower(bot)
    local tower_dist = 0
    if tower_loc ~= nil then
        tower_dist = Utils.GetDistance(bot, tower_loc)
    else
        tower_dist = 9999
    end
    local distance_factor = Utils.Clamp(tower_dist / 3000, 0, 1)

    ---------- (d) Game-time gank window ---------------------------------------
    local time_factor = 0
    if game_time >= GANK_WINDOW_START and game_time <= GANK_WINDOW_END then
        time_factor = 1.0
    elseif game_time > GANK_WINDOW_END then
        time_factor = 0.5
    else
        time_factor = 0.15
    end

    ---------- (e) Nearby allies (more = less attractive gank target) ----------
    local ally_count  = Utils.CountNearbyAllyHeroes(bot, 1500)
    -- 0 allies → factor 1.0, 1 ally → 0.5, 2+ → 0.15
    local ally_factor = 1.0
    if ally_count == 1 then
        ally_factor = 0.5
    elseif ally_count >= 2 then
        ally_factor = 0.15
    end

    ---------- Weighted sum ----------------------------------------------------
    local probability = (missing_factor  * 0.35)
                      + (duration_factor * 0.20)
                      + (distance_factor * 0.20)
                      + (time_factor     * 0.10)
                      + (ally_factor     * 0.15)

    return Utils.Clamp(probability, 0, 1)
end

-------------------------------------------------------------------------------
-- Utility: Reset internal state (useful for testing or game restarts)
-------------------------------------------------------------------------------
function MapAwareness.Reset()
    enemy_data  = {}
    initialized = false
end

-------------------------------------------------------------------------------
-- Utility: Dump current tracking data (debug / console)
-------------------------------------------------------------------------------
function MapAwareness.DebugPrint()
    local game_time = DotaTime()
    print("[MapAwareness] ---- Enemy Tracking Dump ----")
    for pid, data in pairs(enemy_data) do
        local elapsed = game_time - (data.last_seen_time or 0)
        local alive_str = data.is_alive and "ALIVE" or "DEAD"
        print(string.format(
            "  PID %d | %s | last seen %.1fs ago | loc: %s",
            pid,
            alive_str,
            elapsed,
            tostring(data.last_seen_location)
        ))
    end
    print(string.format("  Missing count: %d", MapAwareness.GetMissingCount()))
    print("[MapAwareness] ---- End Dump ----")
end

return MapAwareness

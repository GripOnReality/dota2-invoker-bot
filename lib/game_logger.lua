-------------------------------------------------------------------------------
-- lib/game_logger.lua — Post-game analysis logger
--
-- Writes detailed event logs to the console in a structured format
-- so you can review what the bot did, when, and why.
--
-- Events tracked:
--   • Kill attempts (combo used, target, damage, result)
--   • Deaths (what killed us, HP at time, enemies nearby)
--   • Item timings (when each major item was completed)
--   • Combo execution (Eul's / One-shot — step-by-step success/fail)
--   • Decision changes (mode switches with context)
--   • CS milestones (every 10 CS)
--   • Map awareness events (gank dodged, danger spikes)
-------------------------------------------------------------------------------
local GameLogger = {}

-------------------------------------------------------------------------------
-- Internal log storage (prints to console + stores for summary)
-------------------------------------------------------------------------------
local event_log = {}
local game_start_time = nil
local last_summary_time = -999
local SUMMARY_INTERVAL = 300  -- Print summary every 5 minutes

-- Stats tracking
local stats = {
    euls_combos_attempted = 0,
    euls_combos_kills = 0,
    oneshot_combos_attempted = 0,
    oneshot_combos_kills = 0,
    sunstrike_snipes_attempted = 0,
    sunstrike_snipes_kills = 0,
    ganks_dodged = 0,
    tower_dives_avoided = 0,
    total_gold_earned = 0,
    last_known_gold = 0,
    deaths_under_tower = 0,
    deaths_to_gank = 0,
    mode_switches = 0,
    last_mode = "",
    items_completed = {},
}

-------------------------------------------------------------------------------
-- Format game time as MM:SS
-------------------------------------------------------------------------------
local function FormatTime(game_time)
    if game_time == nil then return "??:??" end
    local min = math.floor(game_time / 60)
    local sec = math.floor(game_time) % 60
    return string.format("%d:%02d", min, sec)
end

-------------------------------------------------------------------------------
-- Core logging function
-------------------------------------------------------------------------------
local function Log(event_type, message, details)
    local game_time = DotaTime()
    if game_start_time == nil then game_start_time = game_time end

    local entry = {
        time = game_time,
        type = event_type,
        message = message,
        details = details or "",
    }
    table.insert(event_log, entry)

    -- Print to console with color-coded prefix
    local prefix_map = {
        KILL     = "★ KILL",
        DEATH    = "✖ DEATH",
        COMBO    = "⚡ COMBO",
        ITEM     = "📦 ITEM",
        DECISION = "🧠 DECISION",
        CS       = "🌾 CS",
        MAP      = "👁 MAP",
        WARN     = "⚠ WARNING",
        INFO     = "ℹ INFO",
    }
    local prefix = prefix_map[event_type] or event_type

    print(string.format("[%s] [%s] %s %s",
        FormatTime(game_time), prefix, message,
        details ~= "" and ("| " .. details) or ""))
end

-------------------------------------------------------------------------------
-- Public logging functions
-------------------------------------------------------------------------------

-- Log a combo attempt
function GameLogger.LogComboAttempt(combo_type, target_name, target_hp, est_damage)
    if combo_type == "euls" then
        stats.euls_combos_attempted = stats.euls_combos_attempted + 1
    elseif combo_type == "oneshot" then
        stats.oneshot_combos_attempted = stats.oneshot_combos_attempted + 1
    end

    Log("COMBO", combo_type:upper() .. " combo on " .. (target_name or "unknown"),
        string.format("Target HP: %d | Est Damage: %d | Kill likely: %s",
            math.floor(target_hp or 0),
            math.floor(est_damage or 0),
            (target_hp and est_damage and target_hp <= est_damage) and "YES" or "NO"))
end

-- Log a combo result
function GameLogger.LogComboResult(combo_type, killed, target_name)
    if killed then
        if combo_type == "euls" then
            stats.euls_combos_kills = stats.euls_combos_kills + 1
        elseif combo_type == "oneshot" then
            stats.oneshot_combos_kills = stats.oneshot_combos_kills + 1
        end
        Log("KILL", combo_type:upper() .. " combo KILLED " .. (target_name or "target"), "")
    else
        Log("COMBO", combo_type:upper() .. " combo on " .. (target_name or "target") .. " — survived", "")
    end
end

-- Log Sun Strike snipe
function GameLogger.LogSunStrikeSnipe(target_hp, killed)
    stats.sunstrike_snipes_attempted = stats.sunstrike_snipes_attempted + 1
    if killed then
        stats.sunstrike_snipes_kills = stats.sunstrike_snipes_kills + 1
        Log("KILL", "SUN STRIKE SNIPE! Target HP was " .. math.floor(target_hp or 0), "")
    else
        Log("COMBO", "Sun Strike snipe attempted, target HP: " .. math.floor(target_hp or 0), "")
    end
end

-- Log death
function GameLogger.LogDeath(bot, enemies_nearby, under_tower, was_ganked)
    local details = string.format("Enemies nearby: %d | Under tower: %s | Ganked: %s",
        enemies_nearby or 0,
        under_tower and "YES" or "NO",
        was_ganked and "YES" or "NO")

    if under_tower then stats.deaths_under_tower = stats.deaths_under_tower + 1 end
    if was_ganked then stats.deaths_to_gank = stats.deaths_to_gank + 1 end

    Log("DEATH", "Bot died!", details)
end

-- Log item completion
function GameLogger.LogItemCompleted(item_name)
    local game_time = DotaTime()
    local timing = FormatTime(game_time)
    table.insert(stats.items_completed, { name = item_name, time = timing, raw_time = game_time })
    Log("ITEM", "Completed: " .. item_name, "at " .. timing)
end

-- Log mode switch
function GameLogger.LogModeSwitch(new_mode, reason)
    if new_mode ~= stats.last_mode then
        stats.mode_switches = stats.mode_switches + 1
        stats.last_mode = new_mode
        Log("DECISION", "Mode → " .. new_mode, reason or "")
    end
end

-- Log gank dodged
function GameLogger.LogGankDodged(missing_count, danger_level)
    stats.ganks_dodged = stats.ganks_dodged + 1
    Log("MAP", "Potential gank DODGED!",
        string.format("Missing: %d | Danger: %.0f%%", missing_count, (danger_level or 0) * 100))
end

-- Log tower dive avoided
function GameLogger.LogTowerDiveAvoided()
    stats.tower_dives_avoided = stats.tower_dives_avoided + 1
    Log("MAP", "Tower dive AVOIDED — backed off", "")
end

-- Log CS milestone
function GameLogger.LogCSMilestone(cs_count)
    if cs_count > 0 and cs_count % 10 == 0 then
        local game_time = DotaTime()
        local cs_per_min = cs_count / math.max(game_time / 60, 1)
        Log("CS", cs_count .. " CS reached",
            string.format("%.1f CS/min", cs_per_min))
    end
end

-- Log general warning
function GameLogger.LogWarning(message)
    Log("WARN", message, "")
end

-- Log general info
function GameLogger.LogInfo(message)
    Log("INFO", message, "")
end

-------------------------------------------------------------------------------
-- Print periodic performance summary
-------------------------------------------------------------------------------
function GameLogger.PrintSummary()
    local game_time = DotaTime()
    if game_time - last_summary_time < SUMMARY_INTERVAL then return end
    last_summary_time = game_time

    local w = 50
    local border = "+" .. string.rep("=", w) .. "+"
    local sep = "|" .. string.rep("-", w) .. "|"

    local function row(text)
        local pad = w - #text
        if pad < 0 then text = string.sub(text, 1, w); pad = 0 end
        return "| " .. text .. string.rep(" ", pad - 1) .. "|"
    end

    -- Combo success rates
    local euls_rate = stats.euls_combos_attempted > 0
        and math.floor(stats.euls_combos_kills / stats.euls_combos_attempted * 100) or 0
    local oneshot_rate = stats.oneshot_combos_attempted > 0
        and math.floor(stats.oneshot_combos_kills / stats.oneshot_combos_attempted * 100) or 0

    print("")
    print(border)
    print(row("  PERFORMANCE REPORT @ " .. FormatTime(game_time)))
    print(sep)
    print(row("Euls Combos: " .. stats.euls_combos_kills .. "/" ..
        stats.euls_combos_attempted .. " kills (" .. euls_rate .. "%)"))
    print(row("One-Shot Combos: " .. stats.oneshot_combos_kills .. "/" ..
        stats.oneshot_combos_attempted .. " kills (" .. oneshot_rate .. "%)"))
    print(row("SS Snipes: " .. stats.sunstrike_snipes_kills .. "/" ..
        stats.sunstrike_snipes_attempted))
    print(sep)
    print(row("Ganks Dodged: " .. stats.ganks_dodged))
    print(row("Tower Dives Avoided: " .. stats.tower_dives_avoided))
    print(row("Deaths under tower: " .. stats.deaths_under_tower))
    print(row("Deaths to gank: " .. stats.deaths_to_gank))
    print(sep)

    -- Item timings
    if #stats.items_completed > 0 then
        print(row("ITEM TIMINGS:"))
        for _, item in ipairs(stats.items_completed) do
            print(row("  " .. item.name .. " @ " .. item.time))
        end
    end

    print(border)
    print("")
end

-------------------------------------------------------------------------------
-- Get stats table (for external access)
-------------------------------------------------------------------------------
function GameLogger.GetStats()
    return stats
end

-------------------------------------------------------------------------------
-- Get full event log
-------------------------------------------------------------------------------
function GameLogger.GetEventLog()
    return event_log
end

return GameLogger

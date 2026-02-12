-------------------------------------------------------------------------------
-- lib/info_panel.lua — Console-based HUD info panel (PvP Edition)
--
-- ★ PvP Additions:
--   • Map awareness display (missing heroes, danger level)
--   • Eul's combo status alongside one-shot status
--   • Combo active indicator
-------------------------------------------------------------------------------
local InfoPanel = {}

local last_print_time = -999
local PRINT_INTERVAL = 3.0

-- State tracking
InfoPanel.current_decision = "Initializing..."
InfoPanel.current_orbs = "---"
InfoPanel.spell_1 = "None"
InfoPanel.spell_2 = "None"
InfoPanel.next_item = "None"
InfoPanel.next_item_cost = 0
InfoPanel.farm_cs = 0
InfoPanel.kills = 0
InfoPanel.deaths = 0
InfoPanel.assists = 0
InfoPanel.oneshot_status = "Not Ready"
InfoPanel.oneshot_est_damage = 0

-- ★ New PvP fields
InfoPanel.map_status = "Unknown"
InfoPanel.danger_level = 0

-------------------------------------------------------------------------------
-- Update functions
-------------------------------------------------------------------------------
function InfoPanel.SetDecision(text)
    InfoPanel.current_decision = text or "..."
end

function InfoPanel.SetOrbs(orb_string)
    InfoPanel.current_orbs = orb_string or "---"
end

function InfoPanel.SetSpells(s1, s2)
    InfoPanel.spell_1 = s1 or "None"
    InfoPanel.spell_2 = s2 or "None"
end

function InfoPanel.SetNextItem(name, remaining_cost)
    InfoPanel.next_item = name or "None"
    InfoPanel.next_item_cost = remaining_cost or 0
end

function InfoPanel.SetKDA(k, d, a)
    InfoPanel.kills = k or 0
    InfoPanel.deaths = d or 0
    InfoPanel.assists = a or 0
end

function InfoPanel.SetCS(cs)
    InfoPanel.farm_cs = cs or 0
end

function InfoPanel.SetOneShotStatus(status, est_damage)
    InfoPanel.oneshot_status = status or "Not Ready"
    InfoPanel.oneshot_est_damage = est_damage or 0
end

-- ★ NEW
function InfoPanel.SetMapInfo(status, danger)
    InfoPanel.map_status = status or "Unknown"
    InfoPanel.danger_level = danger or 0
end

-------------------------------------------------------------------------------
-- Get bot mode as string
-------------------------------------------------------------------------------
local function GetModeString(bot)
    local mode = bot:GetActiveMode()
    local modes = {
        [BOT_MODE_NONE]           = "IDLE",
        [BOT_MODE_LANING]         = "LANING",
        [BOT_MODE_ATTACK]         = "ATTACKING",
        [BOT_MODE_ROAM]           = "ROAMING",
        [BOT_MODE_RETREAT]        = "RETREATING",
        [BOT_MODE_SECRET_SHOP]    = "SECRET SHOP",
        [BOT_MODE_SIDE_SHOP]      = "SIDE SHOP",
        [BOT_MODE_PUSH_TOWER_TOP] = "PUSH TOP",
        [BOT_MODE_PUSH_TOWER_MID] = "PUSH MID",
        [BOT_MODE_PUSH_TOWER_BOT] = "PUSH BOT",
        [BOT_MODE_DEFEND_TOWER_TOP] = "DEFEND TOP",
        [BOT_MODE_DEFEND_TOWER_MID] = "DEFEND MID",
        [BOT_MODE_DEFEND_TOWER_BOT] = "DEFEND BOT",
        [BOT_MODE_FARM]           = "FARMING",
        [BOT_MODE_ROSHAN]         = "ROSHAN",
        [BOT_MODE_WARD]           = "WARDING",
        [BOT_MODE_ASSEMBLE]       = "ASSEMBLING",
        [BOT_MODE_TEAM_ROAM]      = "TEAM ROAM",
        [BOT_MODE_DEFEND_ALLY]    = "DEFEND ALLY",
        [BOT_MODE_EVASIVE_MANEUVERS] = "EVADING",
    }
    return modes[mode] or "UNKNOWN"
end

-------------------------------------------------------------------------------
-- Item list
-------------------------------------------------------------------------------
local function GetItemString(bot)
    local items = {}
    for i = 0, 5 do
        local item = bot:GetItemInSlot(i)
        if item ~= nil then
            local name = item:GetName()
            name = string.gsub(name, "^item_", "")
            table.insert(items, name)
        end
    end
    if #items == 0 then return "Empty" end
    return table.concat(items, ", ")
end

-------------------------------------------------------------------------------
-- CS/min
-------------------------------------------------------------------------------
local function GetCSPerMin(bot)
    local time = DotaTime()
    if time <= 0 then return 0 end
    return InfoPanel.farm_cs / (time / 60)
end

-------------------------------------------------------------------------------
-- ★ Danger bar visualization
-------------------------------------------------------------------------------
local function GetDangerBar(danger)
    local bar_len = 20
    local filled = math.floor(danger * bar_len)
    local empty = bar_len - filled
    local bar = string.rep("█", filled) .. string.rep("░", empty)

    local label = "LOW"
    if danger > 0.6 then label = "!!HIGH!!"
    elseif danger > 0.35 then label = "MEDIUM"
    end

    return bar .. " " .. label .. " (" .. math.floor(danger * 100) .. "%)"
end

-------------------------------------------------------------------------------
-- Print panel
-------------------------------------------------------------------------------
function InfoPanel.Think(bot)
    local now = DotaTime()
    if now - last_print_time < PRINT_INTERVAL then return end
    last_print_time = now

    local mode_str = GetModeString(bot)
    local hp_str = string.format("%d/%d", bot:GetHealth(), bot:GetMaxHealth())
    local mana_str = string.format("%d/%d",
        math.floor(bot:GetMana()), math.floor(bot:GetMaxMana()))
    local gold_str = tostring(math.floor(bot:GetGold()))
    local item_str = GetItemString(bot)
    local cs_min = string.format("%.1f", GetCSPerMin(bot))
    local kda_str = string.format("%d/%d/%d",
        InfoPanel.kills, InfoPanel.deaths, InfoPanel.assists)
    local next_item_str = string.format("%s (%dg away)",
        InfoPanel.next_item, InfoPanel.next_item_cost)
    local time_str = string.format("%d:%02d",
        math.floor(now / 60), math.floor(now) % 60)

    -- Build panel
    local w = 55  -- ★ Slightly wider for PvP info
    local border_top = "+" .. string.rep("=", w) .. "+"
    local border_bot = "+" .. string.rep("=", w) .. "+"
    local sep       = "|" .. string.rep("-", w) .. "|"

    local function row(text)
        local pad = w - #text
        if pad < 0 then
            text = string.sub(text, 1, w)
            pad = 0
        end
        return "| " .. text .. string.rep(" ", pad - 1) .. "|"
    end

    -- One-shot / combo status
    local combo_line = InfoPanel.oneshot_status
    if InfoPanel.oneshot_est_damage > 0 then
        combo_line = combo_line .. " (Est: " ..
            math.floor(InfoPanel.oneshot_est_damage) .. " dmg)"
    end

    -- ★ Danger display
    local danger_bar = GetDangerBar(InfoPanel.danger_level)

    print(border_top)
    print(row("INVOKER BOT v2.0 [PvP]           Time: " .. time_str))
    print(sep)
    print(row("Mode: " .. mode_str))
    print(row("HP: " .. hp_str .. "   Mana: " .. mana_str))
    print(row("Gold: " .. gold_str))
    print(row("Items: " .. item_str))
    print(sep)
    print(row("Orbs: " .. InfoPanel.current_orbs))
    print(row("Spell D: " .. InfoPanel.spell_1))
    print(row("Spell F: " .. InfoPanel.spell_2))
    print(sep)
    print(row("COMBO: " .. combo_line))
    print(sep)
    print(row("MAP: " .. InfoPanel.map_status))
    print(row("DANGER: " .. danger_bar))
    print(sep)
    print(row("Next Item: " .. next_item_str))
    print(row("CS: " .. InfoPanel.farm_cs .. " (" .. cs_min .. "/min)"))
    print(row("KDA: " .. kda_str))
    print(sep)
    print(row(">> " .. InfoPanel.current_decision))
    print(border_bot)
end

return InfoPanel

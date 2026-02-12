-------------------------------------------------------------------------------
-- heroes/invoker/bot.lua — Main Think loop for the Invoker bot (PvP Edition)
--
-- ★ PvP Additions:
--   • Map awareness integration (missing hero tracking)
--   • Danger-based mode selection
--   • Faster TP responses to team fights
--   • Eul's combo awareness in mode selection
--   • Gank detection and proactive retreat
--   • Smoke awareness heuristics
-------------------------------------------------------------------------------
local Utils        = require(GetScriptDirectory() .. "/lib/utils")
local InfoPanel    = require(GetScriptDirectory() .. "/lib/info_panel")
local MapAwareness = require(GetScriptDirectory() .. "/lib/map_awareness")
local GameLogger   = require(GetScriptDirectory() .. "/lib/game_logger")
local Farming      = require(GetScriptDirectory() .. "/heroes/invoker/farming")
local Fighting     = require(GetScriptDirectory() .. "/heroes/invoker/fighting")
local AbilityUsage = require(GetScriptDirectory() .. "/heroes/invoker/ability_usage")
local Spells       = require(GetScriptDirectory() .. "/heroes/invoker/spells")

local InvokerBot = {}

-- ★ Death tracking for logger
local was_alive_last_frame = true

-------------------------------------------------------------------------------
-- Courier management
-------------------------------------------------------------------------------
local last_courier_time = 0
local COURIER_INTERVAL = 30

local function ManageCourier(bot)
    local game_time = DotaTime()
    if game_time - last_courier_time < COURIER_INTERVAL then return end
    last_courier_time = game_time

    local courier = GetCourier(0)
    if courier and GetCourierState(courier) == COURIER_STATE_IDLE then
        bot:ActionImmediate_Courier(courier, COURIER_ACTION_TRANSFER_ITEMS)
    end
end

-------------------------------------------------------------------------------
-- TP scroll management
-------------------------------------------------------------------------------
local function EnsureTPScroll(bot)
    local has_tp, _ = Utils.HasItem(bot, "item_tpscroll")
    if not has_tp then
        local gold = bot:GetGold()
        if gold >= 100 then
            bot:ActionImmediate_PurchaseItem("item_tpscroll")
        end
    end
end

-------------------------------------------------------------------------------
-- TP to defend towers under attack — ★ faster reaction
-------------------------------------------------------------------------------
local last_tp_defend_check = 0
local TP_DEFEND_INTERVAL = 5  -- Check every 5 seconds

local function TPDefendTower(bot)
    local game_time = DotaTime()
    if game_time - last_tp_defend_check < TP_DEFEND_INTERVAL then return false end
    last_tp_defend_check = game_time

    local has_tp, tp = Utils.HasItem(bot, "item_tpscroll")
    if not has_tp or not tp:IsFullyCastable() then return false end

    local lanes = { LANE_TOP, LANE_MID, LANE_BOT }
    for _, lane in pairs(lanes) do
        local tower = GetTower(GetTeam(), lane)
        if tower and tower:IsAlive() and tower:GetHealth() / tower:GetMaxHealth() < 0.5 then
            local bot_dist = Utils.GetDistance(bot, tower)
            if bot_dist > 2500 then
                -- ★ PvP: Check if we're strong enough to defend
                local hp_pct = Utils.GetHPPercent(bot)
                local mana_pct = Utils.GetManaPercent(bot)
                if hp_pct > 0.5 and mana_pct > 0.3 then
                    bot:Action_UseAbilityOnEntity(tp, tower)
                    InfoPanel.SetDecision("★ TP to defend tower!")
                    return true
                end
            end
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- ★ TP to join team fights
-------------------------------------------------------------------------------
local last_tp_fight_check = 0

local function TPToTeamFight(bot)
    local game_time = DotaTime()
    if game_time - last_tp_fight_check < 3 then return false end
    last_tp_fight_check = game_time

    local has_tp, tp = Utils.HasItem(bot, "item_tpscroll")
    if not has_tp or not tp:IsFullyCastable() then return false end

    -- Check if allies are fighting (multiple allies near enemies)
    local allies = GetTeamPlayers(GetTeam())
    if allies == nil then return false end

    for _, ally_id in pairs(allies) do
        if IsHeroAlive(ally_id) and ally_id ~= bot:GetPlayerID() then
            -- Check if this ally is near enemies (fighting)
            local ally_info = GetHeroLastSeenInfo(ally_id)
            if ally_info and ally_info[1] then
                local last_seen = ally_info[1]
                if last_seen.time_since_seen < 1 and last_seen.location then
                    -- Is this ally close to enemies?
                    local ally_loc = last_seen.location
                    local bot_dist = Utils.GetDistance(bot, ally_loc)

                    -- Only TP if we're far away (>3000 units)
                    if bot_dist > 3000 then
                        local hp_pct = Utils.GetHPPercent(bot)
                        local mana_pct = Utils.GetManaPercent(bot)

                        -- Can we meaningfully contribute?
                        local can_oneshot = Spells.CanDoOneShotCombo(bot)
                        local can_euls = Spells.CanDoEulsCombo(bot)

                        if (can_oneshot or can_euls) and hp_pct > 0.6 and mana_pct > 0.4 then
                            -- Find a tower near the fight to TP to
                            local lanes = { LANE_TOP, LANE_MID, LANE_BOT }
                            for _, lane in pairs(lanes) do
                                local tower = GetTower(GetTeam(), lane)
                                if tower and tower:IsAlive() then
                                    local tower_dist = Utils.GetDistance(tower, ally_loc)
                                    if tower_dist < 2500 then
                                        bot:Action_UseAbilityOnEntity(tp, tower)
                                        InfoPanel.SetDecision("★ TP to join team fight!")
                                        return true
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- KDA tracking
-------------------------------------------------------------------------------
local last_kills = 0
local last_deaths = 0
local last_assists = 0

local function UpdateKDA(bot)
    local k = bot:GetKills() or 0
    local d = bot:GetDeaths() or 0
    local a = bot:GetAssists() or 0

    if k ~= last_kills or d ~= last_deaths or a ~= last_assists then
        last_kills = k
        last_deaths = d
        last_assists = a
        InfoPanel.SetKDA(k, d, a)
    end
end

-------------------------------------------------------------------------------
-- Lane assignment — Invoker goes mid
-------------------------------------------------------------------------------
local lane_assigned = false

local function AssignLane(bot)
    if not lane_assigned then
        bot:SetPrimaryLane(LANE_MID)
        lane_assigned = true
    end
end

-------------------------------------------------------------------------------
-- Healing / fountain logic
-------------------------------------------------------------------------------
local function ShouldReturnToBase(bot)
    local hp_pct = Utils.GetHPPercent(bot)
    local mana_pct = Utils.GetManaPercent(bot)
    local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 1500)

    if hp_pct < 0.15 and enemies_near == 0 then return true end
    if hp_pct < 0.08 then return true end
    if hp_pct < 0.3 and mana_pct < 0.15 and enemies_near == 0 then return true end

    return false
end

local function ReturnToBase(bot)
    local fountain = GetShopLocation(GetTeam(), SHOP_HOME)
    if fountain then
        local has_tp, tp = Utils.HasItem(bot, "item_tpscroll")
        local dist_to_base = Utils.GetDistance(bot, fountain)

        if has_tp and tp:IsFullyCastable() and dist_to_base > 3000 then
            bot:Action_UseAbilityOnLocation(tp, fountain)
            InfoPanel.SetDecision("TP to fountain")
        else
            bot:Action_MoveToLocation(fountain)
            InfoPanel.SetDecision("Walking to fountain")
        end
    end
end

-------------------------------------------------------------------------------
-- Mode selection — ★ PvP-aware with map danger
-------------------------------------------------------------------------------
local function SelectMode(bot)
    local fight_desire = Fighting.GetDesire(bot)
    local farm_desire  = Farming.GetDesire(bot)
    local retreat_desire = 0

    local hp_pct = Utils.GetHPPercent(bot)
    local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 1400)
    local danger = MapAwareness.GetDangerLevel(bot)

    -- Retreat desire
    if hp_pct < 0.2 and enemies_near > 0 then
        retreat_desire = 0.95
    elseif hp_pct < 0.3 and enemies_near > 1 then
        retreat_desire = 0.8
    elseif ShouldReturnToBase(bot) then
        retreat_desire = 0.7
    end

    -- ★ PvP: Increase retreat desire when danger is high
    if danger > 0.6 and hp_pct < 0.5 then
        retreat_desire = math.max(retreat_desire, 0.65)
    end
    if danger > 0.75 and enemies_near == 0 and hp_pct < 0.6 then
        -- Enemies are missing and we're not healthy — play safe
        retreat_desire = math.max(retreat_desire, 0.5)
    end

    -- Push desire
    local push_desire = 0
    local creeps = bot:GetNearbyLaneCreeps(1000, false)
    if creeps and #creeps >= 3 and enemies_near == 0 then
        push_desire = 0.35
        -- ★ Reduce push desire when danger is high
        if danger > 0.5 then
            push_desire = push_desire - 0.15
        end
    end

    -- ★ Gank/roam desire (mid-game, when we have kill potential)
    local roam_desire = 0
    local game_phase = Utils.GetGamePhase()
    if game_phase == "mid" then
        local can_euls = Spells.CanDoEulsCombo(bot)
        local can_oneshot = Spells.CanDoOneShotCombo(bot)
        if (can_euls or can_oneshot) and hp_pct > 0.7 then
            roam_desire = 0.4
        end
    end

    local desires_str = string.format(
        "Fight:%.2f Farm:%.2f Retreat:%.2f Push:%.2f Danger:%.2f",
        fight_desire, farm_desire, retreat_desire, push_desire, danger
    )

    local max_desire = math.max(fight_desire, farm_desire, retreat_desire, push_desire, roam_desire)

    if max_desire == retreat_desire and retreat_desire > 0 then
        return "retreat", desires_str
    elseif max_desire == fight_desire and fight_desire > 0.2 then
        return "fight", desires_str
    elseif max_desire == roam_desire and roam_desire > 0.35 then
        return "roam", desires_str
    elseif max_desire == push_desire and push_desire > 0.3 then
        return "push", desires_str
    else
        return "farm", desires_str
    end
end

-------------------------------------------------------------------------------
-- ★ Roaming logic — move to a lane with kill potential
-------------------------------------------------------------------------------
local function DoRoam(bot)
    local game_time = DotaTime()
    -- Simple roam: move to the lane where enemies are most vulnerable
    local lanes = { LANE_TOP, LANE_BOT }  -- Roam from mid to side lanes
    local best_lane = nil
    local best_score = -1

    for _, lane in pairs(lanes) do
        local tower = GetTower(GetOpposingTeam(), lane)
        if tower and tower:IsAlive() then
            local score = 0
            -- Prefer lanes with low enemy tower
            local tower_hp = tower:GetHealth() / tower:GetMaxHealth()
            if tower_hp < 0.5 then score = score + 20 end

            -- Prefer side with more allied creeps pushing
            score = score + 10  -- Base roam desire

            if score > best_score then
                best_score = score
                best_lane = lane
            end
        end
    end

    if best_lane then
        local tower = GetTower(GetOpposingTeam(), best_lane)
        if tower then
            bot:Action_MoveToLocation(tower:GetLocation())
            InfoPanel.SetDecision("★ Roaming to " ..
                (best_lane == LANE_TOP and "TOP" or "BOT") .. " for gank!")
            return true
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- Main Think() — ★ PvP Edition
-------------------------------------------------------------------------------
function InvokerBot.Think(bot)
    if not bot:IsAlive() then
        -- ★ Log death event (once)
        if was_alive_last_frame then
            was_alive_last_frame = false
            local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 1500)
            local under_tower = Utils.IsUnderEnemyTower(bot, 900)
            local missing = MapAwareness.GetMissingCount()
            local was_ganked = (missing >= 2)
            GameLogger.LogDeath(bot, enemies_near, under_tower, was_ganked)
        end
        InfoPanel.SetDecision("Dead. Waiting to respawn...")
        InfoPanel.Think(bot)
        GameLogger.PrintSummary()
        return
    end
    was_alive_last_frame = true

    -- ★ Always update map awareness first
    MapAwareness.TrackMissing(bot)

    -- ★ COMBO LOCKS: if ANY combo is active, nothing interrupts it
    if Fighting.IsComboActive() then
        Fighting.Think(bot)
        InfoPanel.Think(bot)
        return
    end

    -- Don't interrupt current cast
    if bot:IsUsingAbility() or bot:IsChanneling() then
        return
    end

    -- Lane assignment
    AssignLane(bot)

    -- Always: level abilities, manage orbs, pre-invoke
    AbilityUsage.Think(bot)

    -- Always: manage courier, keep TP
    ManageCourier(bot)
    EnsureTPScroll(bot)

    -- Update KDA tracking
    UpdateKDA(bot)

    -- ★ TP to team fights (before mode selection — proactive joining)
    if TPToTeamFight(bot) then
        InfoPanel.Think(bot)
        return
    end

    -- TP defend towers
    if TPDefendTower(bot) then
        InfoPanel.Think(bot)
        return
    end

    -- Update combo readiness on info panel
    local can_oneshot, oneshot_reason = Spells.CanDoOneShotCombo(bot)
    local can_euls, euls_reason = Spells.CanDoEulsCombo(bot)

    if can_oneshot then
        local est_dmg = Spells.EstimateOneShotDamage(bot)
        InfoPanel.SetOneShotStatus("★ READY ★", est_dmg)
    elseif can_euls then
        local est_dmg = Spells.EstimateEulsComboDAMage(bot)
        InfoPanel.SetOneShotStatus("EUL'S READY (" .. math.floor(est_dmg) .. " dmg)", est_dmg)
    else
        -- Show whichever is closer to being ready
        InfoPanel.SetOneShotStatus(oneshot_reason .. " | Euls: " .. euls_reason, 0)
    end

    -- ★ Show map danger info
    local danger = MapAwareness.GetDangerLevel(bot)
    local missing = MapAwareness.GetMissingCount()
    if missing > 0 then
        InfoPanel.SetMapInfo(missing .. " MISSING", danger)
    else
        InfoPanel.SetMapInfo("All visible", danger)
    end

    -- Select mode
    local mode, desires_str = SelectMode(bot)
    GameLogger.LogModeSwitch(mode, desires_str)

    -- Execute based on mode
    if mode == "retreat" then
        if Utils.CountNearbyEnemyHeroes(bot, 1200) > 0 then
            local ghost_walk = bot:GetAbilityByName("invoker_ghost_walk")
            if ghost_walk and ghost_walk:IsFullyCastable() then
                bot:Action_UseAbility(ghost_walk)
                InfoPanel.SetDecision("Ghost Walk escape! [" .. desires_str .. "]")
            else
                ReturnToBase(bot)
            end
        else
            ReturnToBase(bot)
        end

    elseif mode == "fight" then
        Fighting.Think(bot)

    elseif mode == "roam" then
        DoRoam(bot)

    elseif mode == "push" then
        local enemy_tower = bot:GetNearbyTowers(900, true)
        if enemy_tower and #enemy_tower > 0 then
            bot:Action_AttackUnit(enemy_tower[1], true)
            InfoPanel.SetDecision("Hitting tower! [" .. desires_str .. "]")
        else
            Farming.Think(bot)
        end

    else -- farm
        Farming.Think(bot)
    end

    -- Update info panel
    InfoPanel.Think(bot)

    -- ★ Periodic performance summary
    GameLogger.PrintSummary()
end

return InvokerBot

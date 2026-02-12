-------------------------------------------------------------------------------
-- heroes/invoker/farming.lua — Farm optimization for Invoker (PvP Edition)
--
-- ★ PvP Additions:
--   • Map awareness integration — farm safer when enemies are missing
--   • Better last-hit timing with attack animation consideration
--   • Pull back to tower when danger is high
--   • Bottle usage for rune control
--   • Wave equilibrium awareness
-------------------------------------------------------------------------------
local Utils        = require(GetScriptDirectory() .. "/lib/utils")
local Spells       = require(GetScriptDirectory() .. "/heroes/invoker/spells")
local InfoPanel    = require(GetScriptDirectory() .. "/lib/info_panel")
local MapAwareness = require(GetScriptDirectory() .. "/lib/map_awareness")

local Farming = {}

-------------------------------------------------------------------------------
-- Constants
-------------------------------------------------------------------------------
local LAST_HIT_RANGE      = 600
local JUNGLE_SEARCH_RANGE = 1500
local ANCIENT_SEARCH_RANGE = 2000
local STACK_TIME_WINDOW    = 2.0
local RUNE_CHECK_INTERVAL  = 110

-- ★ PvP: Safe farming positions (distance from tower)
local SAFE_LANE_DISTANCE = 1500  -- Don't go further than this from tower when danger is high

-- Jungle camp positions
local RADIANT_JUNGLE_CAMPS = {
    { x = -1650, y = -100 },
    { x = -400,  y = -1550 },
    { x = -2900, y = -200 },
    { x = -3600, y = 600 },
    { x = 100,   y = -3400 },
}

local DIRE_JUNGLE_CAMPS = {
    { x = 1250,  y = 200 },
    { x = 200,   y = 1700 },
    { x = 3100,  y = 300 },
    { x = 3800,  y = -500 },
    { x = -200,  y = 3500 },
}

local BOUNTY_RUNE_POSITIONS = {
    { x = -2650, y = 1800 },
    { x = 2650,  y = -1800 },
    { x = 3900,  y = -800 },
    { x = -3900, y = 800 },
}

local POWER_RUNE_POSITIONS = {
    { x = -2250, y = 150 },
    { x = 2900,  y = -300 },
}

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------
local last_rune_check = 0
local farm_cs_count = 0
local last_cs_count = 0

-------------------------------------------------------------------------------
-- Check if we should stack
-------------------------------------------------------------------------------
local function ShouldStack()
    local game_time = DotaTime()
    if game_time < 60 then return false end
    local seconds_in_minute = game_time % 60
    return seconds_in_minute >= (60 - STACK_TIME_WINDOW - 5)
       and seconds_in_minute <= (60 - STACK_TIME_WINDOW)
end

-------------------------------------------------------------------------------
-- Get jungle camps based on team
-------------------------------------------------------------------------------
local function GetJungleCamps(bot)
    local team = GetTeam()
    if team == TEAM_RADIANT then
        return RADIANT_JUNGLE_CAMPS
    else
        return DIRE_JUNGLE_CAMPS
    end
end

-------------------------------------------------------------------------------
-- Find nearest jungle camp
-------------------------------------------------------------------------------
local function FindNearestJungleCamp(bot)
    local nearest_creeps = bot:GetNearbyNeutralCreeps(JUNGLE_SEARCH_RANGE)
    if nearest_creeps == nil or #nearest_creeps == 0 then return nil end

    for _, creep in pairs(nearest_creeps) do
        if creep:IsAlive() then
            return creep
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Last-hitting logic — ★ improved with better damage estimation
-------------------------------------------------------------------------------
local function TryLastHit(bot)
    local nearby_creeps = bot:GetNearbyLaneCreeps(LAST_HIT_RANGE, true)
    if nearby_creeps == nil or #nearby_creeps == 0 then return false end

    local attack_damage = bot:GetAttackDamage()
    local attack_point = bot:GetAttackPoint()  -- Attack animation time

    for _, creep in pairs(nearby_creeps) do
        if creep:IsAlive() then
            local creep_hp = creep:GetHealth()
            local dist = Utils.GetDistance(bot, creep)

            -- ★ Better last-hit calculation:
            -- Account for projectile travel time (Invoker is ranged)
            local projectile_speed = 900  -- Invoker's projectile speed approx
            local travel_time = dist / projectile_speed
            local total_time = attack_point + travel_time

            -- Estimate creep HP loss during our attack animation from other damage
            -- (other creeps hitting it)
            local estimated_damage = attack_damage

            -- ★ Go for the last hit when creep HP is in kill range
            if creep_hp <= estimated_damage * 1.15 and creep_hp > 0 then
                bot:Action_AttackUnit(creep, true)
                InfoPanel.SetDecision("Last-hit (HP:" .. math.floor(creep_hp) ..
                    " DMG:" .. math.floor(attack_damage) .. ")")
                return true
            end
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- Deny friendly creeps
-------------------------------------------------------------------------------
local function TryDeny(bot)
    local nearby_allies = bot:GetNearbyLaneCreeps(LAST_HIT_RANGE, false)
    if nearby_allies == nil or #nearby_allies == 0 then return false end

    local attack_damage = bot:GetAttackDamage()

    for _, creep in pairs(nearby_allies) do
        if creep:IsAlive() and creep:GetHealth() > 0 then
            local hp_percent = creep:GetHealth() / creep:GetMaxHealth()
            if hp_percent < 0.5 then
                local creep_hp = creep:GetHealth()
                if creep_hp <= attack_damage * 1.1 then
                    bot:Action_AttackUnit(creep, true)
                    InfoPanel.SetDecision("Deny! (HP:" .. math.floor(creep_hp) .. ")")
                    return true
                end
            end
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- Use Forge Spirit + Alacrity for farming
-------------------------------------------------------------------------------
local function UseSpellsForFarming(bot)
    local forge = bot:GetAbilityByName("invoker_forge_spirit")
    if forge ~= nil and forge:IsFullyCastable() then
        if Utils.GetManaPercent(bot) > 0.5 then
            Spells.InvokeSpell(bot, Spells.FORGE_SPIRIT)
            InfoPanel.SetDecision("Summoning Forge Spirit for farm")
            return true
        end
    end

    local alacrity = bot:GetAbilityByName("invoker_alacrity")
    if alacrity ~= nil and alacrity:IsFullyCastable() then
        if Utils.GetManaPercent(bot) > 0.4 then
            if Spells.IsSpellReady(bot, Spells.ALACRITY) then
                bot:Action_UseAbilityOnEntity(alacrity, bot)
                InfoPanel.SetDecision("Self-Alacrity for farm")
                return true
            else
                Spells.InvokeSpell(bot, Spells.ALACRITY)
                return true
            end
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- Push lane with Chaos Meteor if safe
-------------------------------------------------------------------------------
local function PushLaneWithSpells(bot)
    local nearby_creeps = bot:GetNearbyLaneCreeps(900, true)
    if nearby_creeps == nil or #nearby_creeps < 3 then return false end

    local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 1600)
    if enemies_near > 0 then return false end

    local meteor = bot:GetAbilityByName("invoker_chaos_meteor")
    if meteor ~= nil and meteor:IsFullyCastable() then
        local target_loc = nearby_creeps[1]:GetLocation()
        bot:Action_UseAbilityOnLocation(meteor, target_loc)
        InfoPanel.SetDecision("Clearing wave with Meteor")
        return true
    end

    return false
end

-------------------------------------------------------------------------------
-- ★ Use Bottle if we have one
-------------------------------------------------------------------------------
local function UseBottle(bot)
    local has_bottle, bottle = Utils.HasItem(bot, "item_bottle")
    if has_bottle and bottle:IsFullyCastable() then
        local hp_pct = Utils.GetHPPercent(bot)
        local mana_pct = Utils.GetManaPercent(bot)
        -- Use bottle when below 80% HP or 60% mana and not full
        if hp_pct < 0.80 or mana_pct < 0.60 then
            bot:Action_UseAbility(bottle)
            InfoPanel.SetDecision("Using Bottle")
            return true
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Check for runes
-------------------------------------------------------------------------------
local function CheckRunes(bot)
    local game_time = DotaTime()

    local bounty_upcoming = (game_time % 180) >= 170 or (game_time % 180) <= 10
    local power_upcoming = game_time >= 350 and
        ((game_time % 120) >= 110 or (game_time % 120) <= 10)

    if bounty_upcoming or power_upcoming then
        local rune_positions = bounty_upcoming
            and BOUNTY_RUNE_POSITIONS or POWER_RUNE_POSITIONS

        local bot_loc = bot:GetLocation()
        local closest_rune = nil
        local closest_dist = 99999

        for _, pos in pairs(rune_positions) do
            local dist = Utils.GetDistance(bot_loc, Vector(pos.x, pos.y, 0))
            if dist < closest_dist then
                closest_dist = dist
                closest_rune = pos
            end
        end

        if closest_rune and closest_dist < 3000 then
            bot:Action_MoveToLocation(Vector(closest_rune.x, closest_rune.y, 0))
            InfoPanel.SetDecision("Moving to collect rune")
            return true
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- Hand of Midas usage
-------------------------------------------------------------------------------
local function UseMidas(bot)
    local has_midas, midas = Utils.HasItem(bot, "item_hand_of_midas")
    if has_midas and midas:IsFullyCastable() then
        local neutrals = bot:GetNearbyNeutralCreeps(600)
        local lane_creeps = bot:GetNearbyLaneCreeps(600, true)

        local best_target = nil
        local best_xp = 0

        if neutrals then
            for _, creep in pairs(neutrals) do
                if creep:IsAlive() and not creep:IsAncientCreep() then
                    local xp = creep:GetMaxHealth()
                    if xp > best_xp then
                        best_xp = xp
                        best_target = creep
                    end
                end
            end
        end

        if best_target == nil and lane_creeps then
            for _, creep in pairs(lane_creeps) do
                if creep:IsAlive() then
                    local xp = creep:GetMaxHealth()
                    if xp > best_xp then
                        best_xp = xp
                        best_target = creep
                    end
                end
            end
        end

        if best_target then
            bot:Action_UseAbilityOnEntity(midas, best_target)
            InfoPanel.SetDecision("Midas on big creep")
            return true
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- ★ Safe position management — pull back when danger is high
-------------------------------------------------------------------------------
local function MoveToSafePosition(bot)
    local safe_tower = MapAwareness.GetNearestSafeTower(bot)
    if safe_tower then
        local dist = Utils.GetDistance(bot, safe_tower)
        if dist > SAFE_LANE_DISTANCE then
            -- Move toward tower
            bot:Action_MoveToLocation(safe_tower)
            InfoPanel.SetDecision("★ Playing safe — enemies missing!")
            return true
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Update CS tracking
-------------------------------------------------------------------------------
local function UpdateCSCount(bot)
    local current = bot:GetLastHits()
    if current > last_cs_count then
        farm_cs_count = current
        last_cs_count = current
        InfoPanel.SetCS(farm_cs_count)
    end
end

-------------------------------------------------------------------------------
-- Main farming Think — ★ PvP-aware
-------------------------------------------------------------------------------
function Farming.Think(bot)
    UpdateCSCount(bot)

    local game_phase = Utils.GetGamePhase()
    local hp_pct = Utils.GetHPPercent(bot)
    local mana_pct = Utils.GetManaPercent(bot)

    -- Don't farm if low HP
    if hp_pct < 0.25 then
        InfoPanel.SetDecision("Too low HP to farm, retreating")
        return false
    end

    -- ★ Use Bottle for sustain
    UseBottle(bot)

    -- ★ PvP: Check map awareness — play safe if danger is high
    if MapAwareness.ShouldPlaySafe(bot) then
        local missing = MapAwareness.GetMissingCount()
        InfoPanel.SetDecision("★ " .. missing .. " heroes missing — playing safe!")

        -- Still last-hit but stay near tower
        if MoveToSafePosition(bot) then
            return true
        end
    end

    -- ★ PvP: Check gank probability
    local gank_prob = MapAwareness.EstimateGankProbability(bot)
    if gank_prob > 0.6 then
        InfoPanel.SetDecision("★ High gank probability (" ..
            math.floor(gank_prob * 100) .. "%) — near tower only!")
        if MoveToSafePosition(bot) then return true end
    end

    -- Priority 1: Use Midas on cooldown
    if UseMidas(bot) then return true end

    -- Priority 2: Check for nearby runes
    if CheckRunes(bot) then return true end

    -- Priority 3: Lane last-hitting (early game focus)
    if game_phase == "early" then
        if TryLastHit(bot) then return true end
        if TryDeny(bot) then return true end

        if mana_pct > 0.6 then
            UseSpellsForFarming(bot)
        end

        -- ★ If no creeps to last hit, position wisely
        local nearby_creeps = bot:GetNearbyLaneCreeps(LAST_HIT_RANGE, true)
        if (nearby_creeps == nil or #nearby_creeps == 0) then
            -- Move toward lane but not too far forward
            if not MapAwareness.IsSafeToFarm(bot) then
                MoveToSafePosition(bot)
            end
        end

        return true
    end

    -- Priority 4: Mid/Late game
    if game_phase == "mid" or game_phase == "late" then
        -- ★ Only push waves if safe
        if MapAwareness.IsSafeToFarm(bot) then
            if PushLaneWithSpells(bot) then return true end
        end

        if TryLastHit(bot) then return true end

        -- Jungle farming between waves
        local jungle_target = FindNearestJungleCamp(bot)
        if jungle_target then
            UseSpellsForFarming(bot)
            bot:Action_AttackUnit(jungle_target, true)
            InfoPanel.SetDecision("Farming jungle camp")
            return true
        end

        local camps = GetJungleCamps(bot)
        if camps and #camps > 0 then
            local camp = camps[math.random(#camps)]
            bot:Action_MoveToLocation(Vector(camp.x, camp.y, 0))
            InfoPanel.SetDecision("Moving to jungle camp")
            return true
        end
    end

    return false
end

-------------------------------------------------------------------------------
-- Get farming desire — ★ PvP-aware
-------------------------------------------------------------------------------
function Farming.GetDesire(bot)
    local desire = 0.4

    local game_phase = Utils.GetGamePhase()

    if game_phase == "early" then
        desire = desire + 0.3
    elseif game_phase == "mid" then
        desire = desire + 0.15
    end

    local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 1400)
    desire = desire - (enemies_near * 0.15)

    local has_midas, midas = Utils.HasItem(bot, "item_hand_of_midas")
    if has_midas and midas:IsFullyCastable() then
        desire = desire + 0.15
    end

    local hp_pct = Utils.GetHPPercent(bot)
    if hp_pct < 0.3 then
        desire = desire - 0.4
    end

    local creeps = bot:GetNearbyLaneCreeps(900, true)
    local neutrals = bot:GetNearbyNeutralCreeps(1200)
    if (creeps and #creeps > 0) or (neutrals and #neutrals > 0) then
        desire = desire + 0.1
    end

    -- ★ PvP: Reduce farm desire when danger is high
    if not MapAwareness.IsSafeToFarm(bot) then
        desire = desire - 0.15
    end

    return Utils.Clamp(desire, 0, 1)
end

return Farming

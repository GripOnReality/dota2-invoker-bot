-------------------------------------------------------------------------------
-- lib/utils.lua — Shared utility helpers for the Invoker bot (PvP Edition)
-------------------------------------------------------------------------------
local Utils = {}

-------------------------------------------------------------------------------
-- Distance between two units or locations
-------------------------------------------------------------------------------
function Utils.GetDistance(a, b)
    if a == nil or b == nil then return 99999 end

    local a_loc = a
    local b_loc = b

    -- If they're units, grab location
    if type(a) == "table" or type(a) == "userdata" then
        if type(a.GetLocation) == "function" then a_loc = a:GetLocation() end
    end
    if type(b) == "table" or type(b) == "userdata" then
        if type(b.GetLocation) == "function" then b_loc = b:GetLocation() end
    end

    -- Vector subtraction
    local dx = (a_loc[1] or 0) - (b_loc[1] or 0)
    local dy = (a_loc[2] or 0) - (b_loc[2] or 0)
    return math.sqrt(dx * dx + dy * dy)
end

-------------------------------------------------------------------------------
-- Is the unit alive, visible, and not invulnerable?
-------------------------------------------------------------------------------
function Utils.IsValidTarget(unit)
    if unit == nil then return false end
    if not unit:IsAlive() then return false end
    if not unit:CanBeSeen() then return false end
    if unit:IsInvulnerable() then return false end
    return true
end

-------------------------------------------------------------------------------
-- Is the bot in a safe position (near tower or allies)?
-------------------------------------------------------------------------------
function Utils.IsSafePosition(bot)
    local nearby_allies = bot:GetNearbyHeroes(1200, false, BOT_MODE_NONE)
    local nearby_enemies = bot:GetNearbyHeroes(1200, true, BOT_MODE_NONE)

    local ally_count = nearby_allies and #nearby_allies or 0
    local enemy_count = nearby_enemies and #nearby_enemies or 0

    -- Near a friendly tower?
    local nearby_towers = bot:GetNearbyTowers(900, false)
    local near_tower = nearby_towers and #nearby_towers > 0

    if near_tower then return true end
    if ally_count >= enemy_count then return true end

    return false
end

-------------------------------------------------------------------------------
-- Health & Mana percentage helpers
-------------------------------------------------------------------------------
function Utils.GetHPPercent(unit)
    if unit == nil or not unit:IsAlive() then return 0 end
    return unit:GetHealth() / unit:GetMaxHealth()
end

function Utils.GetManaPercent(unit)
    if unit == nil or not unit:IsAlive() then return 0 end
    local max_mana = unit:GetMaxMana()
    if max_mana <= 0 then return 0 end
    return unit:GetMana() / max_mana
end

-------------------------------------------------------------------------------
-- Count nearby enemies/allies
-------------------------------------------------------------------------------
function Utils.CountNearbyEnemyHeroes(bot, radius)
    local enemies = bot:GetNearbyHeroes(radius, true, BOT_MODE_NONE)
    if enemies == nil then return 0 end
    local count = 0
    for _, e in pairs(enemies) do
        if Utils.IsValidTarget(e) then count = count + 1 end
    end
    return count
end

function Utils.CountNearbyAllyHeroes(bot, radius)
    local allies = bot:GetNearbyHeroes(radius, false, BOT_MODE_NONE)
    if allies == nil then return 0 end
    local count = 0
    for _, a in pairs(allies) do
        if a ~= bot and a:IsAlive() then count = count + 1 end
    end
    return count
end

-------------------------------------------------------------------------------
-- Gold helpers
-------------------------------------------------------------------------------
function Utils.GetNetWorth(bot)
    local gold = bot:GetGold()
    for i = 0, 8 do
        local item = bot:GetItemInSlot(i)
        if item ~= nil then
            gold = gold + GetItemCost(item:GetName())
        end
    end
    return gold
end

-------------------------------------------------------------------------------
-- Check if bot has a specific item (searches all slots including backpack)
-------------------------------------------------------------------------------
function Utils.HasItem(bot, item_name)
    for i = 0, 15 do
        local item = bot:GetItemInSlot(i)
        if item ~= nil and item:GetName() == item_name then
            return true, item
        end
    end
    return false, nil
end

-------------------------------------------------------------------------------
-- ★ NEW: Check if enemy currently has BKB active (magic immunity)
-------------------------------------------------------------------------------
function Utils.HasMagicImmunity(unit)
    if unit == nil then return false end
    -- The API exposes IsMagicImmune() on unit handles
    if unit.IsMagicImmune and unit:IsMagicImmune() then
        return true
    end
    return false
end

-------------------------------------------------------------------------------
-- ★ NEW: Check if we are under an enemy tower
-------------------------------------------------------------------------------
function Utils.IsUnderEnemyTower(bot, buffer_range)
    buffer_range = buffer_range or 800
    local enemy_towers = bot:GetNearbyTowers(buffer_range, true)
    if enemy_towers and #enemy_towers > 0 then
        return true
    end
    return false
end

-------------------------------------------------------------------------------
-- ★ NEW: Check if the target is under their tower
-------------------------------------------------------------------------------
function Utils.IsTargetUnderTower(target, buffer_range)
    buffer_range = buffer_range or 800
    -- Get enemy towers near the target
    local towers = target:GetNearbyTowers(buffer_range, false) -- false = friendly to target
    if towers and #towers > 0 then
        return true
    end
    return false
end

-------------------------------------------------------------------------------
-- ★ NEW: Get effective magic resistance of a target (estimated)
-- Default heroes have 25% magic resistance
-------------------------------------------------------------------------------
function Utils.EstimateMagicResist(target)
    if target == nil then return 0.25 end
    -- Check for common magic resistance items
    local resist = 0.25  -- base

    -- Pipe of Insight active gives +magic resist
    -- Hood of Defiance gives +magic resist
    -- We can't directly read it, so use a heuristic:
    -- If target has very high max HP and is a STR hero, they might have pipe
    if target:GetMaxHealth() > 2500 then
        resist = resist + 0.05  -- Slightly higher assumed resist for tanky heroes
    end

    return resist
end

-------------------------------------------------------------------------------
-- ★ NEW: Predict target location based on movement
-------------------------------------------------------------------------------
function Utils.PredictLocation(target, delay_seconds)
    if target == nil then return nil end

    local loc = target:GetLocation()
    if loc == nil then return nil end

    local speed = target:GetCurrentMovementSpeed()
    if speed == nil or speed <= 0 then return loc end

    -- Get facing direction
    local facing = target:GetFacing()
    if facing == nil then return loc end

    -- Convert facing angle to radians and compute direction vector
    local rad = math.rad(facing)
    local dx = math.cos(rad) * speed * delay_seconds
    local dy = math.sin(rad) * speed * delay_seconds

    return Vector(loc[1] + dx, loc[2] + dy, 0)
end

-------------------------------------------------------------------------------
-- Find the weakest nearby enemy hero
-------------------------------------------------------------------------------
function Utils.GetWeakestEnemy(bot, radius)
    local enemies = bot:GetNearbyHeroes(radius, true, BOT_MODE_NONE)
    if enemies == nil then return nil end

    local weakest = nil
    local lowest_hp = 999999

    for _, e in pairs(enemies) do
        if Utils.IsValidTarget(e) and e:GetHealth() < lowest_hp then
            lowest_hp = e:GetHealth()
            weakest = e
        end
    end

    return weakest
end

-------------------------------------------------------------------------------
-- Estimate total team fight strength (rough heuristic)
-------------------------------------------------------------------------------
function Utils.EstimateTeamStrength(heroes)
    if heroes == nil then return 0 end
    local strength = 0
    for _, hero in pairs(heroes) do
        if hero ~= nil and hero:IsAlive() then
            strength = strength + hero:GetHealth()
            strength = strength + hero:GetMana() * 0.5
            strength = strength + hero:GetAttackDamage() * 10
        end
    end
    return strength
end

-------------------------------------------------------------------------------
-- Get game phase: "early", "mid", "late"
-------------------------------------------------------------------------------
function Utils.GetGamePhase()
    local time = DotaTime()
    if time < 900 then      -- < 15 min
        return "early"
    elseif time < 1800 then  -- < 30 min
        return "mid"
    else
        return "late"
    end
end

-------------------------------------------------------------------------------
-- Clamp a value
-------------------------------------------------------------------------------
function Utils.Clamp(val, min_val, max_val)
    return math.max(min_val, math.min(max_val, val))
end

-------------------------------------------------------------------------------
-- ★ NEW: Check if bot has enough mana to cast a spell
-------------------------------------------------------------------------------
function Utils.HasManaFor(bot, mana_cost)
    if bot == nil then return false end
    return bot:GetMana() >= mana_cost
end

-------------------------------------------------------------------------------
-- ★ NEW: Is hero currently affected by Eul's (cycloned)?
-------------------------------------------------------------------------------
function Utils.IsCycloned(unit)
    if unit == nil then return false end
    -- Check for cyclone modifier
    if unit.HasModifier then
        return unit:HasModifier("modifier_eul_cyclone") or
               unit:HasModifier("modifier_invoker_tornado")
    end
    return false
end

return Utils

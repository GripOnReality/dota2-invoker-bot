-------------------------------------------------------------------------------
-- heroes/invoker/fighting.lua — Fight detection, evaluation, engagement,
-- Eul's combo, ONE-SHOT combo, and PvP-aware decision making
--
-- ★ PvP Additions:
--   • Eul's Combo sequencer (mid-game bread-and-butter)
--   • BKB detection — don't waste combo on magic immune
--   • Tower dive prevention — don't fight under enemy tower alone
--   • Better retreat with Ice Wall + Tornado defensively
--   • Target priority: avoid tanky BKB carriers
--   • Disengage logic when fight turns bad
-------------------------------------------------------------------------------
local Utils      = require(GetScriptDirectory() .. "/lib/utils")
local Spells     = require(GetScriptDirectory() .. "/heroes/invoker/spells")
local InfoPanel  = require(GetScriptDirectory() .. "/lib/info_panel")
local GameLogger = require(GetScriptDirectory() .. "/lib/game_logger")

local Fighting = {}

-------------------------------------------------------------------------------
-- Constants
-------------------------------------------------------------------------------
local FIGHT_SEARCH_RADIUS  = 1400
local ENGAGE_RADIUS        = 900
local RETREAT_HP_THRESHOLD  = 0.20
local SUNSTRIKE_KILL_RANGE = 99999
local COMBO_COOLDOWN       = 4.0

-- ★ PvP constants
local TOWER_DIVE_HP_THRESHOLD = 0.6   -- Don't dive unless we have 60%+ HP
local DISENGAGE_HP_THRESHOLD  = 0.30  -- Disengage if we drop below this mid-fight
local MAX_TOWER_DIVE_ENEMIES  = 1     -- Only dive for 1 enemy under tower

-------------------------------------------------------------------------------
-- Simple combo state (for non-oneshot combos)
-------------------------------------------------------------------------------
local last_combo_time = -999
local current_combo_step = 0
local active_combo = nil

-------------------------------------------------------------------------------
-- ONE-SHOT COMBO STATE MACHINE
-------------------------------------------------------------------------------
local oneshot_active        = false
local oneshot_start_time    = 0
local oneshot_step          = 1
local oneshot_target        = nil
local oneshot_target_loc    = nil
local oneshot_last_attempt  = -999
local oneshot_combo_data    = nil   -- ★ Dynamic combo with adjusted timings

local ONESHOT_ATTEMPT_CD    = 12.0
local ONESHOT_MAX_DURATION  = 8.0

-------------------------------------------------------------------------------
-- ★ EUL'S COMBO STATE MACHINE
-------------------------------------------------------------------------------
local euls_active           = false
local euls_start_time       = 0
local euls_step             = 1
local euls_target           = nil
local euls_target_loc       = nil     -- Location where we Eul'd them
local euls_last_attempt     = -999

local EULS_ATTEMPT_CD       = 8.0
local EULS_MAX_DURATION     = 5.0

-------------------------------------------------------------------------------
-- Target priority scoring — ★ PvP-improved
-------------------------------------------------------------------------------
local function ScoreTarget(bot, enemy)
    if not Utils.IsValidTarget(enemy) then return -1 end

    local score = 0
    local hp_pct = Utils.GetHPPercent(enemy)
    local dist = Utils.GetDistance(bot, enemy)

    -- ★ SKIP magic-immune targets for spell-based kills
    if Utils.HasMagicImmunity(enemy) then
        score = score - 50  -- Heavy penalty — can't combo them
    end

    -- Prefer low HP targets
    score = score + (1 - hp_pct) * 50

    -- Prefer closer targets
    if dist < 600 then
        score = score + 30
    elseif dist < 1000 then
        score = score + 15
    end

    -- Prefer squishy heroes (supports)
    if enemy:GetMaxHealth() < 1200 then
        score = score + 20
    elseif enemy:GetMaxHealth() > 2800 then
        score = score - 10  -- ★ Penalty for tanky heroes
    end

    -- Bonus if target is stunned/disabled
    if enemy:IsStunned() or enemy:IsRooted() or enemy:IsHexed() then
        score = score + 25
    end

    -- Prefer targets we can kill
    local our_burst = bot:GetAttackDamage() * 5 + 500
    if enemy:GetHealth() < our_burst then
        score = score + 35
    end

    -- ★ Penalty if target is under their tower
    if Utils.IsTargetUnderTower(enemy, 800) then
        local our_hp = Utils.GetHPPercent(bot)
        if our_hp < TOWER_DIVE_HP_THRESHOLD then
            score = score - 40  -- Don't dive low HP
        else
            score = score - 15  -- Still risky
        end
    end

    return score
end

-------------------------------------------------------------------------------
-- Find best target
-------------------------------------------------------------------------------
local function GetBestTarget(bot)
    local enemies = bot:GetNearbyHeroes(FIGHT_SEARCH_RADIUS, true, BOT_MODE_NONE)
    if enemies == nil or #enemies == 0 then return nil end

    local best = nil
    local best_score = -1

    for _, enemy in pairs(enemies) do
        local s = ScoreTarget(bot, enemy)
        if s > best_score then
            best_score = s
            best = enemy
        end
    end

    return best
end

-------------------------------------------------------------------------------
-- Find the best one-shot target (unchanged logic + BKB check)
-------------------------------------------------------------------------------
local function GetOneShotTarget(bot)
    local enemies = bot:GetNearbyHeroes(1600, true, BOT_MODE_NONE)
    if enemies == nil or #enemies == 0 then return nil end

    local combo_damage = Spells.EstimateOneShotDamage(bot)
    local best = nil
    local best_score = -1

    for _, enemy in pairs(enemies) do
        if Utils.IsValidTarget(enemy) then
            local dist = Utils.GetDistance(bot, enemy)
            local score = 0

            if dist > 1600 then goto continue end

            -- ★ Skip magic immune targets
            if Utils.HasMagicImmunity(enemy) then goto continue end

            local enemy_hp = enemy:GetHealth()
            if enemy_hp <= combo_damage then
                score = score + 100
            elseif enemy_hp <= combo_damage * 1.3 then
                score = score + 60
            else
                score = score + 20
            end

            if dist < 800 then score = score + 25
            elseif dist < 1200 then score = score + 15 end

            -- Clump bonus
            for _, other in pairs(enemies) do
                if other ~= enemy and Utils.IsValidTarget(other) then
                    local clump_dist = Utils.GetDistance(enemy, other)
                    if clump_dist < 500 then
                        score = score + 30
                    end
                end
            end

            if enemy:GetMaxHealth() < 1500 then score = score + 15 end
            if enemy:GetMaxHealth() > 3000 then score = score - 20 end

            if score > best_score then
                best_score = score
                best = enemy
            end

            ::continue::
        end
    end

    return best
end

-------------------------------------------------------------------------------
-- ★ Find the best Eul's combo target
-------------------------------------------------------------------------------
local function GetEulsTarget(bot)
    local enemies = bot:GetNearbyHeroes(800, true, BOT_MODE_NONE)
    if enemies == nil or #enemies == 0 then return nil end

    local combo_damage = Spells.EstimateEulsComboDAMage(bot)
    local best = nil
    local best_score = -1

    for _, enemy in pairs(enemies) do
        if Utils.IsValidTarget(enemy) then
            local dist = Utils.GetDistance(bot, enemy)
            local score = 0

            -- Must be in Eul's range
            if dist > Spells.EULS_RANGE + 50 then goto continue end

            -- Skip magic immune
            if Utils.HasMagicImmunity(enemy) then goto continue end

            -- Can we kill them?
            local enemy_hp = enemy:GetHealth()
            if enemy_hp <= combo_damage then
                score = score + 100  -- Guaranteed kill
            elseif enemy_hp <= combo_damage * 1.5 then
                score = score + 50   -- Likely kill with follow-up
            else
                score = score + 10
            end

            -- Prefer squishier
            if enemy:GetMaxHealth() < 1500 then score = score + 20 end

            -- Prefer closer
            score = score + (Spells.EULS_RANGE - dist) * 0.05

            if score > best_score then
                best_score = score
                best = enemy
            end

            ::continue::
        end
    end

    return best
end

-------------------------------------------------------------------------------
-- Should we take this fight? — ★ PvP-improved
-------------------------------------------------------------------------------
local function ShouldFight(bot)
    local allies = bot:GetNearbyHeroes(FIGHT_SEARCH_RADIUS, false, BOT_MODE_NONE)
    local enemies = bot:GetNearbyHeroes(FIGHT_SEARCH_RADIUS, true, BOT_MODE_NONE)

    if enemies == nil or #enemies == 0 then return false end

    local ally_strength = Utils.EstimateTeamStrength(allies)
    local enemy_strength = Utils.EstimateTeamStrength(enemies)

    local mana_pct = Utils.GetManaPercent(bot)
    ally_strength = ally_strength + (mana_pct * 1500)

    local ratio = ally_strength / math.max(enemy_strength, 1)

    local has_bkb, bkb = Utils.HasItem(bot, "item_black_king_bar")
    if has_bkb and bkb:IsFullyCastable() then ratio = ratio + 0.15 end

    -- ONE-SHOT READY = always fight
    local can_oneshot, _ = Spells.CanDoOneShotCombo(bot)
    if can_oneshot then ratio = ratio + 0.5 end

    -- ★ Eul's combo ready = more willing to fight
    local can_euls, _ = Spells.CanDoEulsCombo(bot)
    if can_euls then ratio = ratio + 0.3 end

    local has_refresher, refresher = Utils.HasItem(bot, "item_refresher")
    if has_refresher and refresher:IsFullyCastable() then
        ratio = ratio + 0.2
    end

    -- ★ Don't fight under enemy tower unless strong advantage
    if Utils.IsUnderEnemyTower(bot, 800) then
        ratio = ratio - 0.3
    end

    return ratio >= 0.75
end

-------------------------------------------------------------------------------
-- Use BKB
-------------------------------------------------------------------------------
local function TryUseBKB(bot, enemy_count)
    if enemy_count < 2 then return false end

    local has_bkb, bkb = Utils.HasItem(bot, "item_black_king_bar")
    if has_bkb and bkb:IsFullyCastable() then
        bot:Action_UseAbility(bkb)
        InfoPanel.SetDecision("Popping BKB (" .. enemy_count .. " enemies)")
        return true
    end
    return false
end

-------------------------------------------------------------------------------
-- Execute a single spell cast (used by simple combos)
-------------------------------------------------------------------------------
local function ExecuteComboSpell(bot, spell_def, target)
    if not Spells.IsSpellReady(bot, spell_def) then
        Spells.InvokeSpell(bot, spell_def)
        InfoPanel.SetDecision("Invoking: " ..
            Spells.GetOrbString(spell_def.recipe) .. " → " .. spell_def.name)
        return false
    end

    local ability = bot:GetAbilityByName(spell_def.name)
    if ability == nil or not ability:IsFullyCastable() then return false end

    if spell_def.target == "unit" and target ~= nil then
        bot:Action_UseAbilityOnEntity(ability, target)
    elseif spell_def.target == "point" and target ~= nil then
        -- ★ Use prediction for point-target spells
        local target_loc = Utils.PredictLocation(target, 0.3)
        if target_loc == nil then target_loc = target:GetLocation() end
        bot:Action_UseAbilityOnLocation(ability, target_loc)
    elseif spell_def.target == "no_target" then
        bot:Action_UseAbility(ability)
    end

    InfoPanel.SetDecision("Casting: " .. spell_def.name)
    return true
end

-------------------------------------------------------------------------------
-- Execute simple combo sequence (non-oneshot)
-------------------------------------------------------------------------------
local function ExecuteCombo(bot, combo, target)
    if combo == nil or #combo == 0 then return false end
    if target == nil then return false end

    local game_time = DotaTime()

    if active_combo == nil or game_time - last_combo_time > COMBO_COOLDOWN then
        active_combo = combo
        current_combo_step = 1
        last_combo_time = game_time
    end

    if current_combo_step > #active_combo then
        active_combo = nil
        current_combo_step = 0
        return false
    end

    local spell = active_combo[current_combo_step]
    if ExecuteComboSpell(bot, spell, target) then
        current_combo_step = current_combo_step + 1
    end

    return true
end

-------------------------------------------------------------------------------
-- ★★★ EUL'S COMBO SEQUENCER ★★★
-------------------------------------------------------------------------------

-- Start the Eul's combo
local function StartEulsCombo(bot, target)
    -- Pre-condition: Sun Strike + Meteor should be invoked before starting
    -- Try to invoke them now if needed
    if not Spells.IsSpellReady(bot, Spells.SUN_STRIKE) then
        Spells.InvokeSpell(bot, Spells.SUN_STRIKE)
    end
    if not Spells.IsSpellReady(bot, Spells.CHAOS_METEOR) then
        Spells.InvokeSpell(bot, Spells.CHAOS_METEOR)
    end

    euls_active     = true
    euls_start_time = DotaTime()
    euls_step       = 1
    euls_target     = target
    euls_target_loc = target:GetLocation()
    euls_last_attempt = DotaTime()

    InfoPanel.SetDecision("★ EUL'S COMBO INITIATED ★ Target: " .. target:GetUnitName())
    GameLogger.LogComboAttempt("euls", target:GetUnitName(), target:GetHealth(),
        Spells.EstimateEulsComboDAMage(bot))
end

-- Abort Eul's combo
local function AbortEulsCombo(reason)
    euls_active = false
    euls_step = 1
    euls_target = nil
    euls_target_loc = nil
    InfoPanel.SetDecision("EULS COMBO ABORTED: " .. (reason or "unknown"))
    print("[INVOKER] EULS COMBO ABORTED: " .. (reason or "unknown"))
end

-- Execute one frame of the Eul's combo
local function TickEulsCombo(bot)
    if not euls_active then return false end

    local now = DotaTime()
    local elapsed = now - euls_start_time

    -- Timeout
    if elapsed > EULS_MAX_DURATION then
        AbortEulsCombo("Timeout")
        return false
    end

    -- Target died
    if euls_target == nil or not euls_target:IsAlive() then
        if euls_target and not euls_target:IsAlive() then
            InfoPanel.SetDecision("★ EUL'S COMBO KILL! ★")
            GameLogger.LogComboResult("euls", true, "target")
        else
            GameLogger.LogComboResult("euls", false, "target")
        end
        euls_active = false
        euls_step = 1
        return false
    end

    -- All steps done
    local combo = Spells.EULS_COMBO
    if euls_step > #combo then
        InfoPanel.SetDecision("EUL'S COMBO COMPLETE — right-clicking")
        euls_active = false
        euls_step = 1
        bot:Action_AttackUnit(euls_target, true)
        return true
    end

    local step = combo[euls_step]
    if elapsed < step.delay then
        return true  -- Still in combo, block other actions
    end

    -- Execute this step
    local action = step.action
    local spell_def = step.spell
    local step_name = "Eul Step " .. euls_step .. "/" .. #combo

    if action == Spells.ACTION_EULS then
        local has_euls, euls_item = Utils.HasItem(bot, "item_cyclone")
        if has_euls and euls_item:IsFullyCastable() then
            bot:Action_UseAbilityOnEntity(euls_item, euls_target)
            -- Lock the location where we Eul'd them
            euls_target_loc = euls_target:GetLocation()
            InfoPanel.SetDecision(step_name .. ": ★ EUL'S CYCLONE ★")
        else
            AbortEulsCombo("Eul's not castable")
            return false
        end

    elseif action == Spells.ACTION_INVOKE then
        Spells.InvokeSpell(bot, spell_def)
        InfoPanel.SetDecision(step_name .. ": Invoke " .. spell_def.name)

    elseif action == Spells.ACTION_CAST then
        local ability = bot:GetAbilityByName(spell_def.name)
        if ability ~= nil and ability:IsFullyCastable() then
            if spell_def.target == "unit" then
                bot:Action_UseAbilityOnEntity(ability, euls_target)
            elseif spell_def.target == "point" then
                -- Cast at the LOCKED Eul's location (where they'll land)
                bot:Action_UseAbilityOnLocation(ability, euls_target_loc)
            elseif spell_def.target == "no_target" then
                bot:Action_UseAbility(ability)
            end
            InfoPanel.SetDecision(step_name .. ": Cast " .. spell_def.name)
        else
            -- Spell not ready — invoke it, retry next frame
            Spells.InvokeSpell(bot, spell_def)
            return true  -- Don't advance step
        end

    elseif action == Spells.ACTION_ATTACK then
        bot:Action_AttackUnit(euls_target, true)
        InfoPanel.SetDecision(step_name .. ": Right-click!")
    end

    euls_step = euls_step + 1
    return true
end

-- Public: is the Eul's combo active?
function Fighting.IsEulsActive()
    return euls_active
end

-------------------------------------------------------------------------------
-- ★★★ ONE-SHOT REFRESHER COMBO SEQUENCER ★★★ (mostly unchanged)
-------------------------------------------------------------------------------
local function StartOneShotCombo(bot, target)
    oneshot_active     = true
    oneshot_start_time = DotaTime()
    oneshot_step       = 1
    oneshot_target     = target
    oneshot_target_loc = target:GetLocation()
    oneshot_last_attempt = DotaTime()

    -- ★ Build dynamically-timed combo
    oneshot_combo_data = Spells.BuildOneShotCombo(bot)

    InfoPanel.SetDecision("★ ONE-SHOT COMBO INITIATED ★ Target: " .. target:GetUnitName())
    GameLogger.LogComboAttempt("oneshot", target:GetUnitName(), target:GetHealth(),
        Spells.EstimateOneShotDamage(bot))
    GameLogger.LogInfo("Tornado Lift Time: " .. string.format("%.1fs", Spells.GetTornadoLiftTime(bot)))
end

local function AbortOneShotCombo(reason)
    oneshot_active = false
    oneshot_step = 1
    oneshot_target = nil
    oneshot_target_loc = nil
    oneshot_combo_data = nil
    InfoPanel.SetDecision("ONE-SHOT ABORTED: " .. (reason or "unknown"))
    print("[INVOKER] ONE-SHOT ABORTED: " .. (reason or "unknown"))
end

local function TickOneShotCombo(bot)
    if not oneshot_active then return false end

    local now = DotaTime()
    local elapsed = now - oneshot_start_time

    if elapsed > ONESHOT_MAX_DURATION then
        AbortOneShotCombo("Timeout (" .. ONESHOT_MAX_DURATION .. "s)")
        return false
    end

    if oneshot_target == nil or not oneshot_target:IsAlive() then
        if oneshot_target and not oneshot_target:IsAlive() then
            InfoPanel.SetDecision("★ ONE-SHOT KILL! ★")
            GameLogger.LogComboResult("oneshot", true, "target")
        else
            GameLogger.LogComboResult("oneshot", false, "target")
        end
        oneshot_active = false
        oneshot_step = 1
        return false
    end

    if oneshot_target:CanBeSeen() then
        oneshot_target_loc = oneshot_target:GetLocation()
    end

    -- Use dynamic combo data
    local combo = oneshot_combo_data or Spells.ONESHOT_COMBO
    if oneshot_step > #combo then
        InfoPanel.SetDecision("ONE-SHOT COMBO COMPLETE — right-clicking")
        oneshot_active = false
        oneshot_step = 1
        bot:Action_AttackUnit(oneshot_target, true)
        return true
    end

    local step = combo[oneshot_step]
    if elapsed < step.delay then
        return true
    end

    local action = step.action
    local spell_def = step.spell
    local step_name = "Step " .. oneshot_step .. "/" .. #combo

    if action == Spells.ACTION_INVOKE then
        Spells.InvokeSpell(bot, spell_def)
        InfoPanel.SetDecision(step_name .. ": Invoke " ..
            Spells.GetOrbString(spell_def.recipe) ..
            " → " .. spell_def.name)

    elseif action == Spells.ACTION_BLINK then
        local has_blink, blink = Utils.HasItem(bot, "item_blink")
        if has_blink and blink:IsFullyCastable() then
            local blink_target = oneshot_target_loc
            local bot_loc = bot:GetLocation()
            local dir = oneshot_target_loc - bot_loc
            local dist = Utils.GetDistance(bot_loc, oneshot_target_loc)
            if dist > Spells.ONESHOT_BLINK_RANGE then
                blink_target = bot_loc + dir * (Spells.ONESHOT_BLINK_RANGE / dist)
            end
            bot:Action_UseAbilityOnLocation(blink, blink_target)
            InfoPanel.SetDecision(step_name .. ": ★ BLINK IN ★")
        else
            bot:Action_MoveToLocation(oneshot_target_loc)
            InfoPanel.SetDecision(step_name .. ": Walking to target (no blink)")
        end

    elseif action == Spells.ACTION_CAST then
        local ability = bot:GetAbilityByName(spell_def.name)
        if ability ~= nil and ability:IsFullyCastable() then
            if spell_def.target == "unit" then
                bot:Action_UseAbilityOnEntity(ability, oneshot_target)
            elseif spell_def.target == "point" then
                bot:Action_UseAbilityOnLocation(ability, oneshot_target_loc)
            elseif spell_def.target == "no_target" then
                bot:Action_UseAbility(ability)
            end
            InfoPanel.SetDecision(step_name .. ": Cast " .. spell_def.name)
        else
            Spells.InvokeSpell(bot, spell_def)
            return true
        end

    elseif action == Spells.ACTION_REFRESHER then
        local has_ref, refresher = Utils.HasItem(bot, "item_refresher")
        if has_ref and refresher:IsFullyCastable() then
            bot:Action_UseAbility(refresher)
            InfoPanel.SetDecision(step_name .. ": ★★ REFRESHER ORB ★★")
            print("[INVOKER] REFRESHER POPPED — Round 2!")
        else
            AbortOneShotCombo("Refresher not available for round 2")
            return false
        end
    end

    oneshot_step = oneshot_step + 1
    return true
end

function Fighting.IsOneShotActive()
    return oneshot_active
end

-- ★ NEW: is ANY combo sequence active?
function Fighting.IsComboActive()
    return oneshot_active or euls_active
end

-------------------------------------------------------------------------------
-- Choose combo for the situation — ★ PvP-improved with Eul's priority
-------------------------------------------------------------------------------
local function ChooseCombo(bot, enemy_count, target)
    local mana_pct = Utils.GetManaPercent(bot)
    local game_phase = Utils.GetGamePhase()

    -- ★ SKIP COMBO if target is magic immune
    if target and Utils.HasMagicImmunity(target) then
        return "simple", Spells.COMBOS.lane_harass  -- Just right-click + cold snap timing
    end

    -- ★ PRIORITY 1: ONE-SHOT check (highest priority)
    local can_oneshot, reason = Spells.CanDoOneShotCombo(bot)
    if can_oneshot then
        local oneshot_target = GetOneShotTarget(bot)
        if oneshot_target then
            return "oneshot", oneshot_target
        end
    end

    -- ★ PRIORITY 2: EUL'S COMBO (mid-game bread and butter)
    local can_euls, euls_reason = Spells.CanDoEulsCombo(bot)
    if can_euls then
        local euls_target = GetEulsTarget(bot)
        if euls_target then
            local combo_dmg = Spells.EstimateEulsComboDAMage(bot)
            -- Only Eul's combo if we can meaningfully damage (>50% of their HP)
            if euls_target:GetHealth() <= combo_dmg * 1.5 then
                return "euls", euls_target
            end
        end
    end

    -- Fallback combos
    if mana_pct < 0.3 then
        return "simple", Spells.COMBOS.lane_harass
    end

    if enemy_count >= 3 and mana_pct > 0.5 then
        InfoPanel.SetDecision("Full team combo! " .. enemy_count .. " enemies")
        return "simple", Spells.COMBOS.full_combo
    end

    if enemy_count >= 2 then
        return "simple", Spells.COMBOS.gank
    end

    if game_phase == "early" then
        return "simple", Spells.COMBOS.cold_snap_harass
    end

    if target and target:GetMaxMana() > 800 then
        return "simple", Spells.COMBOS.mana_burn
    end

    return "simple", Spells.COMBOS.gank
end

-------------------------------------------------------------------------------
-- Sun Strike snipe — look for low-HP enemies globally
-------------------------------------------------------------------------------
local function TrySunStrikeSnipe(bot)
    if oneshot_active or euls_active then return false end

    local sun_strike = bot:GetAbilityByName("invoker_sun_strike")

    if sun_strike == nil or not sun_strike:IsFullyCastable() then
        if not Spells.IsSpellReady(bot, Spells.SUN_STRIKE) then
            return false
        end
    end

    local enemy_team = GetTeamPlayers(GetOpposingTeam())
    if enemy_team == nil then return false end

    for _, player_id in pairs(enemy_team) do
        if IsHeroAlive(player_id) then
            local enemy_info = GetHeroLastSeenInfo(player_id)
            if enemy_info and enemy_info[1] then
                local last_seen = enemy_info[1]
                local time_since = last_seen.time_since_seen

                if time_since < 3 and last_seen.health > 0 then
                    local exort_level = bot:GetAbilityByName("invoker_exort")
                    local ss_damage = 100 + (exort_level and exort_level:GetLevel() * 62.5 or 0)
                    -- Sun Strike is pure damage — no reduction
                    -- But account for regen and slight inaccuracy
                    ss_damage = ss_damage * 0.85

                    if last_seen.health < ss_damage and last_seen.health > 50 then
                        local target_loc = last_seen.location
                        if target_loc then
                            if not Spells.IsSpellReady(bot, Spells.SUN_STRIKE) then
                                Spells.InvokeSpell(bot, Spells.SUN_STRIKE)
                                return true
                            end

                            sun_strike = bot:GetAbilityByName("invoker_sun_strike")
                            if sun_strike and sun_strike:IsFullyCastable() then
                                -- ★ Predict movement for 1.7s Sun Strike delay
                                -- Use last known position + slight offset toward their base
                                bot:Action_UseAbilityOnLocation(sun_strike, target_loc)
                                InfoPanel.SetDecision("★ SUN STRIKE SNIPE! Target HP: "
                                    .. math.floor(last_seen.health))
                                return true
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
-- Retreat logic — ★ PvP-improved with defensive spells
-------------------------------------------------------------------------------
local function DoRetreat(bot)
    if oneshot_active or euls_active then return false end

    local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 800)

    -- ★ Ice Wall if enemies are close (slows them massively)
    if enemies_near > 0 then
        local ice_wall = bot:GetAbilityByName("invoker_ice_wall")
        if ice_wall and ice_wall:IsFullyCastable() then
            bot:Action_UseAbility(ice_wall)
            InfoPanel.SetDecision("Ice Wall to slow pursuers!")
            return true
        end
    end

    -- Ghost Walk (invisibility escape)
    local ghost_walk = bot:GetAbilityByName("invoker_ghost_walk")
    if ghost_walk and ghost_walk:IsFullyCastable() then
        bot:Action_UseAbility(ghost_walk)
        InfoPanel.SetDecision("Ghost Walk retreat!")
        return true
    end

    if not Spells.IsSpellReady(bot, Spells.GHOST_WALK) then
        Spells.InvokeSpell(bot, Spells.GHOST_WALK)
        InfoPanel.SetDecision("Invoking Ghost Walk for escape")
        return true
    end

    -- ★ Defensive Tornado (throw it at pursuing enemies to lift them)
    if enemies_near > 0 then
        local tornado = bot:GetAbilityByName("invoker_tornado")
        if tornado and tornado:IsFullyCastable() then
            local closest_enemy = Utils.GetWeakestEnemy(bot, 1000) -- any nearby enemy
            if closest_enemy then
                bot:Action_UseAbilityOnLocation(tornado, closest_enemy:GetLocation())
                InfoPanel.SetDecision("Defensive Tornado!")
                return true
            end
        end
    end

    -- Eul's self for safety
    local has_euls, euls = Utils.HasItem(bot, "item_cyclone")
    if has_euls and euls:IsFullyCastable() then
        bot:Action_UseAbilityOnEntity(euls, bot)
        InfoPanel.SetDecision("Self Eul's to buy time")
        return true
    end

    local retreat_pos = GetAncient(GetTeam()):GetLocation()
    bot:Action_MoveToLocation(retreat_pos)
    InfoPanel.SetDecision("Retreating to base!")
    return true
end

-------------------------------------------------------------------------------
-- ★ Main fighting Think function — PvP-ready
-------------------------------------------------------------------------------
function Fighting.Think(bot)
    local hp_pct = Utils.GetHPPercent(bot)
    local enemy_count = Utils.CountNearbyEnemyHeroes(bot, FIGHT_SEARCH_RADIUS)

    -- ★ PRIORITY 0a: If Eul's combo is active, keep executing it
    if euls_active then
        local still_going = TickEulsCombo(bot)
        if still_going then
            return true
        end
    end

    -- PRIORITY 0b: If one-shot combo is active, keep executing it
    if oneshot_active then
        local still_going = TickOneShotCombo(bot)
        if still_going then
            return true
        end
    end

    -- ★ PvP: Disengage mid-fight if HP drops too low
    if hp_pct < DISENGAGE_HP_THRESHOLD and enemy_count > 0 then
        -- Check if we can get a kill before disengaging
        local weakest = Utils.GetWeakestEnemy(bot, 600)
        if weakest and weakest:GetHealth() < bot:GetAttackDamage() * 3 then
            -- Finish the kill then retreat
            bot:Action_AttackUnit(weakest, true)
            InfoPanel.SetDecision("Finishing kill before retreat!")
            return true
        end

        InfoPanel.SetDecision("LOW HP — retreating (PvP)")
        return DoRetreat(bot)
    end

    -- Emergency retreat
    if hp_pct < RETREAT_HP_THRESHOLD and enemy_count > 0 then
        InfoPanel.SetDecision("LOW HP — retreating")
        return DoRetreat(bot)
    end

    -- Sun Strike snipe when no nearby enemies
    if enemy_count == 0 then
        TrySunStrikeSnipe(bot)
        return false
    end

    -- ★ PvP: Don't fight under enemy tower unless strong advantage
    if Utils.IsUnderEnemyTower(bot, 800) then
        local ally_count = Utils.CountNearbyAllyHeroes(bot, 1200)
        if ally_count < enemy_count and hp_pct < TOWER_DIVE_HP_THRESHOLD then
            InfoPanel.SetDecision("Under enemy tower — backing off!")
            return DoRetreat(bot)
        end
        if enemy_count > MAX_TOWER_DIVE_ENEMIES and ally_count < 2 then
            InfoPanel.SetDecision("Too many enemies under tower — retreat!")
            return DoRetreat(bot)
        end
    end

    -- Should we fight?
    if not ShouldFight(bot) and hp_pct < 0.5 then
        InfoPanel.SetDecision("Fight unfavorable — retreating")
        return DoRetreat(bot)
    end

    -- Find best target
    local target = GetBestTarget(bot)
    if target == nil then return false end

    -- ★ PRIORITY 1: Choose the best combo
    local now = DotaTime()
    local combo_type, combo_data = ChooseCombo(bot, enemy_count, target)

    if combo_type == "oneshot" and now - oneshot_last_attempt > ONESHOT_ATTEMPT_CD then
        TryUseBKB(bot, enemy_count)
        StartOneShotCombo(bot, combo_data)
        return TickOneShotCombo(bot)

    elseif combo_type == "euls" and now - euls_last_attempt > EULS_ATTEMPT_CD then
        -- ★ Walk into Eul's range first if needed
        local dist = Utils.GetDistance(bot, combo_data)
        if dist > Spells.EULS_RANGE then
            -- Blink in if we have blink
            local has_blink, blink = Utils.HasItem(bot, "item_blink")
            if has_blink and blink:IsFullyCastable() and dist < 1200 then
                local target_loc = combo_data:GetLocation()
                bot:Action_UseAbilityOnLocation(blink, target_loc)
                InfoPanel.SetDecision("Blink → Eul's combo!")
            else
                bot:Action_MoveToLocation(combo_data:GetLocation())
                InfoPanel.SetDecision("Walking into Eul's range...")
            end
            return true
        end
        -- Pre-invoke Sun Strike + Meteor before starting
        StartEulsCombo(bot, combo_data)
        return TickEulsCombo(bot)

    elseif combo_data and type(combo_data) == "table" and combo_data[1] then
        TryUseBKB(bot, enemy_count)
        ExecuteCombo(bot, combo_data, target)
        return true
    end

    -- Default: right-click
    bot:Action_AttackUnit(target, true)
    InfoPanel.SetDecision("Right-clicking: " .. target:GetUnitName())
    return true
end

-------------------------------------------------------------------------------
-- Get fighting desire — ★ PvP-aware
-------------------------------------------------------------------------------
function Fighting.GetDesire(bot)
    local desire = 0.0

    local enemies = bot:GetNearbyHeroes(FIGHT_SEARCH_RADIUS, true, BOT_MODE_NONE)
    local allies  = bot:GetNearbyHeroes(FIGHT_SEARCH_RADIUS, false, BOT_MODE_NONE)

    if enemies == nil or #enemies == 0 then return 0 end

    local enemy_count = #enemies
    local ally_count  = allies and #allies or 1

    desire = 0.3 + (enemy_count * 0.15)

    if ally_count > enemy_count then
        desire = desire + 0.2
    end

    for _, e in pairs(enemies) do
        if Utils.IsValidTarget(e) and Utils.GetHPPercent(e) < 0.3 then
            desire = desire + 0.25
        end
    end

    local hp_pct = Utils.GetHPPercent(bot)
    if hp_pct < 0.3 then
        desire = desire - 0.4
    end

    local has_bkb, bkb = Utils.HasItem(bot, "item_black_king_bar")
    if has_bkb and bkb:IsFullyCastable() then desire = desire + 0.1 end

    local has_refresher, ref = Utils.HasItem(bot, "item_refresher")
    if has_refresher and ref:IsFullyCastable() then desire = desire + 0.1 end

    local mana_pct = Utils.GetManaPercent(bot)
    desire = desire + (mana_pct * 0.15)

    -- ★ Eul's combo available = want to fight
    local can_euls, _ = Spells.CanDoEulsCombo(bot)
    if can_euls then
        desire = desire + 0.25
    end

    -- ONE-SHOT available = strongly want to fight
    local can_oneshot, reason = Spells.CanDoOneShotCombo(bot)
    if can_oneshot then
        desire = desire + 0.35
        local oneshot_target = GetOneShotTarget(bot)
        if oneshot_target then
            local combo_dmg = Spells.EstimateOneShotDamage(bot)
            if oneshot_target:GetHealth() <= combo_dmg then
                desire = desire + 0.25
            end
        end
    end

    -- If any combo is active, max desire
    if oneshot_active or euls_active then
        desire = 1.0
    end

    -- ★ PvP: reduce desire if under enemy tower
    if Utils.IsUnderEnemyTower(bot, 800) then
        desire = desire - 0.25
    end

    return Utils.Clamp(desire, 0, 1)
end

return Fighting

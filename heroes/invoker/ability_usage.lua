-------------------------------------------------------------------------------
-- heroes/invoker/ability_usage.lua — Ability leveling & orb management
-- (PvP Edition)
--
-- ★ PvP Additions:
--   • Smarter orb management during fights (Wex for dodging)
--   • Pre-invoke Eul's combo setup (SS + Meteor ready)
--   • Active laning harassment with Cold Snap + Forge Spirit
--   • Better item usage: Hex before combo, Orchid to prevent escape
-------------------------------------------------------------------------------
local Utils     = require(GetScriptDirectory() .. "/lib/utils")
local Spells    = require(GetScriptDirectory() .. "/heroes/invoker/spells")
local InfoPanel = require(GetScriptDirectory() .. "/lib/info_panel")

local AbilityUsage = {}

-------------------------------------------------------------------------------
-- Ability leveling order (Exort/Quas build)
-------------------------------------------------------------------------------
local LEVEL_ORDER = {
    "E",  -- 1: Exort
    "Q",  -- 2: Quas
    "E",  -- 3: Exort
    "Q",  -- 4: Quas
    "E",  -- 5: Exort
    "R",  -- 6: Invoke (level 2)
    "E",  -- 7: Exort
    "Q",  -- 8: Quas
    "E",  -- 9: Exort
    "Q",  -- 10: Quas
    "E",  -- 11: Exort
    "R",  -- 12: Invoke
    "E",  -- 13: Exort (maxed)
    "Q",  -- 14: Quas
    "Q",  -- 15: Quas
    "Q",  -- 16: Quas (maxed)
    "W",  -- 17: Wex
    "R",  -- 18: Invoke
    "W",  -- 19: Wex
    "W",  -- 20: Wex
    "W",  -- 21: Wex
    "W",  -- 22: Wex
    "W",  -- 23: Wex
    "W",  -- 24: Wex (maxed)
    "R",  -- 25: Invoke
}

local ABILITY_MAP = {
    Q = "invoker_quas",
    W = "invoker_wex",
    E = "invoker_exort",
    R = "invoker_invoke",
}

-------------------------------------------------------------------------------
-- Level abilities
-------------------------------------------------------------------------------
function AbilityUsage.LevelAbilities(bot)
    local ability_points = bot:GetAbilityPoints()
    if ability_points <= 0 then return end

    local level = bot:GetLevel()

    for i = 1, ability_points do
        local level_index = level - ability_points + i
        if level_index >= 1 and level_index <= #LEVEL_ORDER then
            local key = LEVEL_ORDER[level_index]
            local ability_name = ABILITY_MAP[key]
            local ability = bot:GetAbilityByName(ability_name)
            if ability and ability:CanAbilityBeUpgraded() then
                bot:ActionImmediate_LevelAbility(ability_name)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Manage passive orbs — ★ PvP-improved: Wex for dodging/repositioning
-------------------------------------------------------------------------------
function AbilityUsage.ManageOrbs(bot)
    local hp_pct = Utils.GetHPPercent(bot)
    local mana_pct = Utils.GetManaPercent(bot)
    local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 1400)

    local quas = bot:GetAbilityByName("invoker_quas")
    local wex  = bot:GetAbilityByName("invoker_wex")
    local exort = bot:GetAbilityByName("invoker_exort")

    if quas == nil or exort == nil then return end
    if quas:GetLevel() == 0 and (wex == nil or wex:GetLevel() == 0) then return end

    local desired_orb = nil
    local orb_string = ""

    -- ★ PvP: More nuanced orb selection
    if hp_pct < 0.4 and enemies_near == 0 and quas:GetLevel() > 0 then
        -- Safe regen when alone
        desired_orb = quas
        orb_string = "Q-Q-Q (Regen)"

    elseif enemies_near > 0 and hp_pct < 0.3 and wex and wex:GetLevel() > 0 then
        -- ★ Running away: Wex for max speed
        desired_orb = wex
        orb_string = "W-W-W (Escape speed)"

    elseif enemies_near > 0 and hp_pct > 0.5 and exort:GetLevel() > 0 then
        -- Fighting with good HP: Exort for damage
        desired_orb = exort
        orb_string = "E-E-E (Fight damage)"

    elseif enemies_near > 0 and hp_pct < 0.5 and quas:GetLevel() > 0 then
        -- ★ Fighting but medium HP: Quas for survivability
        desired_orb = quas
        orb_string = "Q-Q-Q (Fight sustain)"

    elseif exort:GetLevel() > 0 then
        -- Default: Exort for last-hitting
        desired_orb = exort
        orb_string = "E-E-E (Damage)"

    elseif quas:GetLevel() > 0 then
        desired_orb = quas
        orb_string = "Q-Q-Q (Default)"
    end

    InfoPanel.SetOrbs(orb_string)

    if desired_orb and desired_orb:IsFullyCastable() then
        bot:Action_UseAbility(desired_orb)
    end
end

-------------------------------------------------------------------------------
-- Pre-invoke useful spells — ★ PvP: set up for Eul's combo
-------------------------------------------------------------------------------
function AbilityUsage.PreInvokeSpells(bot)
    local game_phase = Utils.GetGamePhase()
    local enemies_near = Utils.CountNearbyEnemyHeroes(bot, 2000)
    local hp_pct = Utils.GetHPPercent(bot)

    local spell_d, spell_f = Spells.GetInvokedSpellNames(bot)
    InfoPanel.SetSpells(spell_d, spell_f)

    local invoke = bot:GetAbilityByName("invoker_invoke")
    if invoke == nil or not invoke:IsFullyCastable() then return end

    -- Always have Ghost Walk ready when in danger
    if enemies_near > 0 and hp_pct < 0.35 then
        if not Spells.IsSpellReady(bot, Spells.GHOST_WALK) then
            Spells.InvokeSpell(bot, Spells.GHOST_WALK)
            return
        end
    end

    -- ★ PvP: Pre-invoke for Eul's combo if we have Eul's
    local can_euls, _ = Spells.CanDoEulsCombo(bot)
    if can_euls and enemies_near > 0 then
        -- Want Sun Strike (D) + Meteor (F) ready for instant Eul's combo
        local has_ss = Spells.IsSpellReady(bot, Spells.SUN_STRIKE)
        local has_meteor = Spells.IsSpellReady(bot, Spells.CHAOS_METEOR)

        if not has_ss and not has_meteor then
            Spells.InvokeSpell(bot, Spells.SUN_STRIKE)
            return
        end
        if has_ss and not has_meteor then
            Spells.InvokeSpell(bot, Spells.CHAOS_METEOR)
            return
        end
        -- Both ready — good to go!
        return
    end

    -- Pre-invoke based on situation
    if enemies_near > 0 then
        -- Combat: Tornado + Cold Snap ready
        if not Spells.IsSpellReady(bot, Spells.TORNADO) and
           not Spells.IsSpellReady(bot, Spells.COLD_SNAP) then
            Spells.InvokeSpell(bot, Spells.TORNADO)
        end
    else
        if game_phase ~= "late" then
            if not Spells.IsSpellReady(bot, Spells.FORGE_SPIRIT) then
                Spells.InvokeSpell(bot, Spells.FORGE_SPIRIT)
            end
        else
            if not Spells.IsSpellReady(bot, Spells.TORNADO) then
                Spells.InvokeSpell(bot, Spells.TORNADO)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- ★ Laning harassment — Cold Snap + Forge Spirit aggression
-------------------------------------------------------------------------------
local last_harass_time = -999
local HARASS_COOLDOWN = 12  -- Don't spam harass

function AbilityUsage.TryLaneHarass(bot)
    local game_time = DotaTime()
    if game_time - last_harass_time < HARASS_COOLDOWN then return false end

    local game_phase = Utils.GetGamePhase()
    if game_phase ~= "early" then return false end

    local enemies = bot:GetNearbyHeroes(900, true, BOT_MODE_NONE)
    if enemies == nil or #enemies == 0 then return false end
    if #enemies > 1 then return false end  -- Don't harass against 2+

    local target = enemies[1]
    if not Utils.IsValidTarget(target) then return false end

    local hp_pct = Utils.GetHPPercent(bot)
    local mana_pct = Utils.GetManaPercent(bot)

    -- Only harass if we have enough HP and mana
    if hp_pct < 0.5 or mana_pct < 0.45 then return false end

    -- Cold Snap + right-click
    local cold_snap = bot:GetAbilityByName("invoker_cold_snap")
    if cold_snap and cold_snap:IsFullyCastable() then
        local dist = Utils.GetDistance(bot, target)
        if dist < 1000 then
            bot:Action_UseAbilityOnEntity(cold_snap, target)
            last_harass_time = game_time
            InfoPanel.SetDecision("★ Cold Snap harass on " .. target:GetUnitName())
            return true
        end
    elseif not Spells.IsSpellReady(bot, Spells.COLD_SNAP) and mana_pct > 0.5 then
        Spells.InvokeSpell(bot, Spells.COLD_SNAP)
        return true
    end

    return false
end

-------------------------------------------------------------------------------
-- Item active usage — ★ PvP-improved ordering
-------------------------------------------------------------------------------
function AbilityUsage.UseItems(bot)
    local enemies = bot:GetNearbyHeroes(900, true, BOT_MODE_NONE)
    local hp_pct = Utils.GetHPPercent(bot)

    if enemies == nil or #enemies == 0 then return end

    -- Find best target
    local target = nil
    local lowest_hp = 999999
    for _, e in pairs(enemies) do
        if Utils.IsValidTarget(e) and e:GetHealth() < lowest_hp then
            lowest_hp = e:GetHealth()
            target = e
        end
    end

    if target == nil then return end

    -- ★ PvP: Hex FIRST (instant disable, prevents BKB/escape)
    local has_hex, hex = Utils.HasItem(bot, "item_sheepstick")
    if has_hex and hex:IsFullyCastable() then
        local dist = Utils.GetDistance(bot, target)
        if dist < 800 then
            -- ★ Don't hex if we're about to Eul's combo them
            if not Spells.CanDoEulsCombo(bot) then
                bot:Action_UseAbilityOnEntity(hex, target)
                InfoPanel.SetDecision("★ Hex → combo!")
                return
            end
        end
    end

    -- ★ PvP: Orchid/Bloodthorn to prevent escape (silence before combo)
    local has_orchid, orchid = Utils.HasItem(bot, "item_orchid")
    if not has_orchid then
        has_orchid, orchid = Utils.HasItem(bot, "item_bloodthorn")
    end
    if has_orchid and orchid:IsFullyCastable() then
        local dist = Utils.GetDistance(bot, target)
        if dist < 900 then
            bot:Action_UseAbilityOnEntity(orchid, target)
            InfoPanel.SetDecision("Silence → prevent escape!")
            return
        end
    end

    -- Blink Dagger: blink towards target
    local has_blink, blink = Utils.HasItem(bot, "item_blink")
    if has_blink and blink:IsFullyCastable() then
        local dist = Utils.GetDistance(bot, target)
        if dist > 600 and dist < 1200 then
            local target_loc = target:GetLocation()
            bot:Action_UseAbilityOnLocation(blink, target_loc)
            InfoPanel.SetDecision("Blink initiation!")
            return
        end
    end

    -- Shiva's Guard: AoE if multiple enemies close
    local has_shivas, shivas = Utils.HasItem(bot, "item_shivas_guard")
    if has_shivas and shivas:IsFullyCastable() and #enemies >= 2 then
        bot:Action_UseAbility(shivas)
        InfoPanel.SetDecision("Shiva's Guard blast!")
        return
    end

    -- ★ Eul's for offensive setup — handled by fighting.lua's Eul's combo
    -- Don't use it randomly here

    -- Defensive Eul's on self
    local has_euls, euls = Utils.HasItem(bot, "item_cyclone")
    if has_euls and euls:IsFullyCastable() then
        if hp_pct < 0.15 and #enemies > 0 then
            bot:Action_UseAbilityOnEntity(euls, bot)
            InfoPanel.SetDecision("Defensive self-Eul's!")
            return
        end
    end
end

-------------------------------------------------------------------------------
-- Main ability usage Think
-------------------------------------------------------------------------------
function AbilityUsage.Think(bot)
    AbilityUsage.LevelAbilities(bot)
    AbilityUsage.ManageOrbs(bot)
    AbilityUsage.PreInvokeSpells(bot)
    AbilityUsage.UseItems(bot)

    -- ★ Try lane harassment in early game
    local game_phase = Utils.GetGamePhase()
    if game_phase == "early" then
        AbilityUsage.TryLaneHarass(bot)
    end
end

return AbilityUsage

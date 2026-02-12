-------------------------------------------------------------------------------
-- heroes/invoker/spells.lua — Invoker spell definitions, orb recipes,
-- invocation helpers, combo sequencing with timing (PvP Edition)
--
-- ★ PvP additions:
--   • Eul's Combo (the bread-and-butter Invoker kill combo)
--   • Dynamic Tornado lift time based on actual Quas+Wex levels
--   • Cold Snap + Forge Spirit laning combo
--   • Better damage estimation with magic resistance
-------------------------------------------------------------------------------
local Spells = {}

-------------------------------------------------------------------------------
-- Ability slot indices (Invoker specific)
-------------------------------------------------------------------------------
Spells.SLOT_QUAS    = 0
Spells.SLOT_WEX     = 1
Spells.SLOT_EXORT   = 2
Spells.SLOT_INVOKE  = 5
Spells.SLOT_SPELL_D = 3
Spells.SLOT_SPELL_F = 4

-------------------------------------------------------------------------------
-- Spell definitions
-------------------------------------------------------------------------------
Spells.COLD_SNAP = {
    name     = "invoker_cold_snap",
    recipe   = { 0, 0, 0 },          -- QQQ
    target   = "unit",
    range    = 1000,
    priority = 7,
    phase    = {"early", "mid", "late"},
    mana     = 100,
}

Spells.GHOST_WALK = {
    name     = "invoker_ghost_walk",
    recipe   = { 0, 0, 1 },          -- QQW
    target   = "no_target",
    range    = 0,
    priority = 10,
    phase    = {"early", "mid", "late"},
    mana     = 200,
}

Spells.ICE_WALL = {
    name     = "invoker_ice_wall",
    recipe   = { 0, 0, 2 },          -- QQE
    target   = "no_target",
    range    = 200,
    priority = 4,
    phase    = {"mid", "late"},
    mana     = 175,
}

Spells.TORNADO = {
    name     = "invoker_tornado",
    recipe   = { 0, 1, 1 },          -- QWW
    target   = "point",
    range    = 2000,
    priority = 8,
    phase    = {"early", "mid", "late"},
    mana     = 150,
}

Spells.EMP = {
    name     = "invoker_emp",
    recipe   = { 1, 1, 1 },          -- WWW
    target   = "point",
    range    = 950,
    priority = 6,
    phase    = {"mid", "late"},
    mana     = 125,
}

Spells.ALACRITY = {
    name     = "invoker_alacrity",
    recipe   = { 1, 1, 2 },          -- WWE
    target   = "unit",
    range    = 650,
    priority = 3,
    phase    = {"early", "mid", "late"},
    mana     = 100,
}

Spells.DEAFENING_BLAST = {
    name     = "invoker_deafening_blast",
    recipe   = { 0, 1, 2 },          -- QWE
    target   = "point",
    range    = 1000,
    priority = 6,
    phase    = {"mid", "late"},
    mana     = 300,
}

Spells.FORGE_SPIRIT = {
    name     = "invoker_forge_spirit",
    recipe   = { 0, 2, 2 },          -- QEE
    target   = "no_target",
    range    = 0,
    priority = 5,
    phase    = {"early", "mid", "late"},
    mana     = 75,
}

Spells.CHAOS_METEOR = {
    name     = "invoker_chaos_meteor",
    recipe   = { 1, 2, 2 },          -- WEE
    target   = "point",
    range    = 700,
    priority = 7,
    phase    = {"mid", "late"},
    mana     = 200,
}

Spells.SUN_STRIKE = {
    name     = "invoker_sun_strike",
    recipe   = { 2, 2, 2 },          -- EEE
    target   = "point",
    range    = 99999,
    priority = 9,
    phase    = {"early", "mid", "late"},
    mana     = 175,
}

-------------------------------------------------------------------------------
-- All spells
-------------------------------------------------------------------------------
Spells.ALL = {
    Spells.COLD_SNAP,
    Spells.GHOST_WALK,
    Spells.ICE_WALL,
    Spells.TORNADO,
    Spells.EMP,
    Spells.ALACRITY,
    Spells.DEAFENING_BLAST,
    Spells.FORGE_SPIRIT,
    Spells.CHAOS_METEOR,
    Spells.SUN_STRIKE,
}

-------------------------------------------------------------------------------
-- Invoke a spell: press the 3 orbs then invoke
-------------------------------------------------------------------------------
function Spells.InvokeSpell(bot, spell_def)
    if bot == nil or spell_def == nil then return false end

    local invoke = bot:GetAbilityByName("invoker_invoke")
    if invoke == nil or not invoke:IsFullyCastable() then return false end

    for _, orb_slot in ipairs(spell_def.recipe) do
        local orb_ability = bot:GetAbilityInSlot(orb_slot)
        if orb_ability ~= nil and orb_ability:IsFullyCastable() then
            bot:Action_UseAbility(orb_ability)
        end
    end

    bot:Action_UseAbility(invoke)
    return true
end

-------------------------------------------------------------------------------
-- Check if a spell is already invoked and castable
-------------------------------------------------------------------------------
function Spells.IsSpellReady(bot, spell_def)
    if bot == nil or spell_def == nil then return false end
    local spell = bot:GetAbilityByName(spell_def.name)
    if spell ~= nil and spell:IsFullyCastable() then
        return true
    end
    return false
end

-------------------------------------------------------------------------------
-- Get the names of currently invoked spells
-------------------------------------------------------------------------------
function Spells.GetInvokedSpellNames(bot)
    local spell_d = bot:GetAbilityInSlot(Spells.SLOT_SPELL_D)
    local spell_f = bot:GetAbilityInSlot(Spells.SLOT_SPELL_F)

    local name_d = "None"
    local name_f = "None"

    if spell_d ~= nil then name_d = spell_d:GetName() end
    if spell_f ~= nil then name_f = spell_f:GetName() end

    return name_d, name_f
end

-------------------------------------------------------------------------------
-- Get readable orb string
-------------------------------------------------------------------------------
function Spells.GetOrbString(recipe)
    local map = { [0] = "Q", [1] = "W", [2] = "E" }
    local result = {}
    for _, v in ipairs(recipe) do
        table.insert(result, map[v] or "?")
    end
    return table.concat(result, "-")
end

-------------------------------------------------------------------------------
-- ★ DYNAMIC TORNADO LIFT TIME
-- Based on actual Quas + Wex levels, from the Dota 2 wiki:
-- Lift time = 0.8 + (Quas_level * 0.03 + Wex_level * 0.2) approx
-- More accurately: min 0.8s, max ~2.9s depending on levels
-- Simplified formula that's good enough for combo timing:
-------------------------------------------------------------------------------
function Spells.GetTornadoLiftTime(bot)
    if bot == nil then return 1.5 end  -- Default guess

    local quas = bot:GetAbilityByName("invoker_quas")
    local wex  = bot:GetAbilityByName("invoker_wex")

    local q_lvl = quas and quas:GetLevel() or 0
    local w_lvl = wex  and wex:GetLevel() or 0

    -- Tornado lift duration: scales with Q and W instances
    -- Base: 0.8s, per Quas instance: +0.1s, per Wex instance: +0.3s
    -- With QWW orbs: 1 Quas + 2 Wex instances
    -- So lift = 0.8 + (1 * q_scaling) + (2 * w_scaling)
    -- Approximate: level-scaled
    local lift = 0.8 + (q_lvl * 0.03) + (w_lvl * 0.25)

    -- Clamp to reasonable range
    if lift < 0.8 then lift = 0.8 end
    if lift > 2.9 then lift = 2.9 end

    return lift
end

-------------------------------------------------------------------------------
-- ★ SUN STRIKE DELAY (constant 1.7 seconds)
-------------------------------------------------------------------------------
Spells.SUN_STRIKE_DELAY = 1.7

-------------------------------------------------------------------------------
-- ★ CHAOS METEOR LANDING TIME (approximately 1.3s at close range)
-------------------------------------------------------------------------------
Spells.METEOR_LAND_TIME = 1.3

-------------------------------------------------------------------------------
-- Simple combos (no timing)
-------------------------------------------------------------------------------
Spells.COMBOS = {
    full_combo = {
        Spells.TORNADO,
        Spells.EMP,
        Spells.CHAOS_METEOR,
        Spells.DEAFENING_BLAST,
    },
    lane_harass = {
        Spells.COLD_SNAP,
        Spells.FORGE_SPIRIT,
    },
    gank = {
        Spells.TORNADO,
        Spells.CHAOS_METEOR,
        Spells.DEAFENING_BLAST,
    },
    farming = {
        Spells.ALACRITY,
        Spells.FORGE_SPIRIT,
    },
    escape = {
        Spells.GHOST_WALK,
    },
    mana_burn = {
        Spells.TORNADO,
        Spells.EMP,
    },
    snipe = {
        Spells.SUN_STRIKE,
    },
    -- ★ NEW: Cold Snap aggression for laning
    cold_snap_harass = {
        Spells.COLD_SNAP,
        Spells.FORGE_SPIRIT,
        Spells.ALACRITY,
    },
}

-------------------------------------------------------------------------------
-- ★★★ EUL'S COMBO — THE BREAD-AND-BUTTER INVOKER KILL COMBO ★★★
--
-- This is THE combo that wins mid-game fights in PvP:
--
-- Pre-setup: Have Sun Strike (D) + Meteor (F) invoked
-- Step 1:  Eul's Scepter on enemy (2.5s cyclone)
-- Step 2:  Cast Sun Strike at Eul's location (1.7s delay → lands at 2.5s)
-- Step 3:  Cast Meteor at Eul's location (1.3s landing → lands at ~2.5s)
-- Step 4:  Invoke Deafening Blast during cyclone
-- Step 5:  Cast Deafening Blast right as they land (pushes through meteor)
-- Step 6:  Invoke Cold Snap → cast on target + right-click
--
-- Timing from Eul's cast (2.5s cyclone):
--   0.0s  : Eul's target
--   0.7s  : Cast Sun Strike (delay 1.7s → lands at 0.7+1.7 = 2.4s ≈ landing)
--   1.1s  : Cast Meteor (travel 1.3s → lands at 1.1+1.3 = 2.4s ≈ landing)
--   1.3s  : Invoke Deafening Blast
--   2.4s  : Cast Deafening Blast (hits exactly as they land)
--   2.6s  : Invoke Cold Snap
--   2.8s  : Cast Cold Snap + right-click
-------------------------------------------------------------------------------

Spells.ACTION_INVOKE      = "invoke"
Spells.ACTION_CAST        = "cast"
Spells.ACTION_ITEM        = "item"
Spells.ACTION_BLINK       = "blink"
Spells.ACTION_REFRESHER   = "refresher"
Spells.ACTION_EULS        = "euls"        -- ★ NEW
Spells.ACTION_ATTACK      = "attack"      -- ★ NEW: right-click

-- ★ Eul's combo sequence (timings from Eul's cast)
Spells.EULS_COMBO = {
    { action = Spells.ACTION_EULS,    spell = nil,                    delay = 0.0  },
    { action = Spells.ACTION_CAST,    spell = Spells.SUN_STRIKE,      delay = 0.7  },
    { action = Spells.ACTION_CAST,    spell = Spells.CHAOS_METEOR,    delay = 1.1  },
    { action = Spells.ACTION_INVOKE,  spell = Spells.DEAFENING_BLAST, delay = 1.3  },
    { action = Spells.ACTION_CAST,    spell = Spells.DEAFENING_BLAST, delay = 2.4  },
    { action = Spells.ACTION_INVOKE,  spell = Spells.COLD_SNAP,       delay = 2.6  },
    { action = Spells.ACTION_CAST,    spell = Spells.COLD_SNAP,       delay = 2.8  },
    { action = Spells.ACTION_ATTACK,  spell = nil,                    delay = 3.0  },
}

-- ★ Requirements for Eul's combo
Spells.EULS_COMBO_MIN_EXORT = 3
Spells.EULS_COMBO_MIN_LEVEL = 9
Spells.EULS_RANGE           = 575

-------------------------------------------------------------------------------
-- ★ Check if bot can do the Eul's combo
-- Returns: can_do (bool), reason (string)
-------------------------------------------------------------------------------
function Spells.CanDoEulsCombo(bot)
    if bot == nil or not bot:IsAlive() then
        return false, "Dead"
    end

    -- Level check
    local level = bot:GetLevel()
    if level < Spells.EULS_COMBO_MIN_LEVEL then
        return false, "Level " .. level .. "/" .. Spells.EULS_COMBO_MIN_LEVEL
    end

    -- Exort level check
    local exort = bot:GetAbilityByName("invoker_exort")
    if exort == nil or exort:GetLevel() < Spells.EULS_COMBO_MIN_EXORT then
        local elv = exort and exort:GetLevel() or 0
        return false, "Exort " .. elv .. "/" .. Spells.EULS_COMBO_MIN_EXORT
    end

    -- Eul's check
    local has_euls = false
    for i = 0, 8 do
        local item = bot:GetItemInSlot(i)
        if item ~= nil and item:GetName() == "item_cyclone" then
            if item:IsFullyCastable() then
                has_euls = true
            else
                return false, "Eul's on cooldown"
            end
        end
    end
    if not has_euls then
        return false, "No Eul's Scepter"
    end

    -- Mana check (need ~700 for the full combo)
    local mana = bot:GetMana()
    if mana < 700 then
        return false, string.format("Mana %d/700", math.floor(mana))
    end

    -- Invoke check
    local invoke = bot:GetAbilityByName("invoker_invoke")
    if invoke == nil or not invoke:IsFullyCastable() then
        return false, "Invoke on cooldown"
    end

    return true, "EULS COMBO READY"
end

-------------------------------------------------------------------------------
-- ★ Estimate Eul's combo damage
-------------------------------------------------------------------------------
function Spells.EstimateEulsComboDAMage(bot)
    local exort = bot:GetAbilityByName("invoker_exort")
    local e_lvl = exort and exort:GetLevel() or 0

    -- Sun Strike: pure damage
    local ss_dmg = 100 + (e_lvl * 62.5)

    -- Chaos Meteor: magical damage
    local meteor_dmg = (275 + e_lvl * 57.5) * 0.75  -- 25% magic resist

    -- Deafening Blast: magical damage
    local blast_dmg = (40 + e_lvl * 40) * 0.75

    return ss_dmg + meteor_dmg + blast_dmg
end

-------------------------------------------------------------------------------
-- ONE-SHOT REFRESHER COMBO SYSTEM (unchanged timing structure)
-- Now uses dynamic tornado lift time
-------------------------------------------------------------------------------
Spells.ONESHOT_COMBO = {
    -- PHASE 1: First spell rotation
    { action = Spells.ACTION_INVOKE,    spell = Spells.TORNADO,         delay = 0.0  },
    { action = Spells.ACTION_INVOKE,    spell = Spells.CHAOS_METEOR,    delay = 0.05 },
    { action = Spells.ACTION_BLINK,     spell = nil,                    delay = 0.10 },
    { action = Spells.ACTION_CAST,      spell = Spells.TORNADO,         delay = 0.20 },
    -- Delays from step 5 onward are DYNAMIC (set at combo start based on lift time)
    { action = Spells.ACTION_INVOKE,    spell = Spells.EMP,             delay = 0.80 },
    { action = Spells.ACTION_CAST,      spell = Spells.CHAOS_METEOR,    delay = 1.00 },
    { action = Spells.ACTION_CAST,      spell = Spells.EMP,             delay = 1.10 },
    { action = Spells.ACTION_INVOKE,    spell = Spells.DEAFENING_BLAST, delay = 1.50 },
    { action = Spells.ACTION_CAST,      spell = Spells.DEAFENING_BLAST, delay = 1.80 },
    { action = Spells.ACTION_INVOKE,    spell = Spells.SUN_STRIKE,      delay = 2.10 },
    { action = Spells.ACTION_CAST,      spell = Spells.SUN_STRIKE,      delay = 2.30 },

    -- PHASE 2: Refresher → do it all again
    { action = Spells.ACTION_REFRESHER, spell = nil,                    delay = 2.60 },
    { action = Spells.ACTION_INVOKE,    spell = Spells.TORNADO,         delay = 3.10 },
    { action = Spells.ACTION_INVOKE,    spell = Spells.CHAOS_METEOR,    delay = 3.15 },
    { action = Spells.ACTION_CAST,      spell = Spells.TORNADO,         delay = 3.30 },
    { action = Spells.ACTION_INVOKE,    spell = Spells.EMP,             delay = 3.90 },
    { action = Spells.ACTION_CAST,      spell = Spells.CHAOS_METEOR,    delay = 4.10 },
    { action = Spells.ACTION_CAST,      spell = Spells.EMP,             delay = 4.20 },
    { action = Spells.ACTION_INVOKE,    spell = Spells.DEAFENING_BLAST, delay = 4.60 },
    { action = Spells.ACTION_CAST,      spell = Spells.DEAFENING_BLAST, delay = 4.90 },
    { action = Spells.ACTION_INVOKE,    spell = Spells.SUN_STRIKE,      delay = 5.20 },
    { action = Spells.ACTION_CAST,      spell = Spells.SUN_STRIKE,      delay = 5.40 },
}

-- ★ Build a dynamically-timed one-shot combo based on actual tornado lift time
function Spells.BuildOneShotCombo(bot)
    local lift_time = Spells.GetTornadoLiftTime(bot)

    -- Clone the base combo and adjust timings for steps after tornado
    local combo = {}
    for i, step in ipairs(Spells.ONESHOT_COMBO) do
        combo[i] = {
            action = step.action,
            spell  = step.spell,
            delay  = step.delay,
        }
    end

    -- Adjust Phase 1 timings based on lift time
    -- Steps 5-11 should be timed relative to when tornado lands
    local landing_time = 0.20 + lift_time  -- tornado cast + lift
    local base_landing = 0.20 + 2.0        -- what we assumed (2.0s lift)

    if math.abs(lift_time - 2.0) > 0.1 then
        local time_shift = landing_time - base_landing
        for i = 5, 11 do
            if combo[i] then
                combo[i].delay = combo[i].delay + time_shift
            end
        end
        -- Also shift Phase 2 by the same amount
        for i = 12, #combo do
            if combo[i] then
                combo[i].delay = combo[i].delay + time_shift
            end
        end
    end

    return combo
end

-- Minimum requirements for one-shot combo
Spells.ONESHOT_MIN_EXORT_LEVEL = 5
Spells.ONESHOT_MIN_LEVEL       = 15
Spells.ONESHOT_MIN_MANA        = 1600
Spells.ONESHOT_BLINK_RANGE     = 1150

-------------------------------------------------------------------------------
-- Check if the bot has everything needed for the one-shot combo
-------------------------------------------------------------------------------
function Spells.CanDoOneShotCombo(bot)
    if bot == nil or not bot:IsAlive() then
        return false, "Dead"
    end

    local level = bot:GetLevel()
    if level < Spells.ONESHOT_MIN_LEVEL then
        return false, "Level " .. level .. "/" .. Spells.ONESHOT_MIN_LEVEL
    end

    local exort = bot:GetAbilityByName("invoker_exort")
    if exort == nil or exort:GetLevel() < Spells.ONESHOT_MIN_EXORT_LEVEL then
        local elv = exort and exort:GetLevel() or 0
        return false, "Exort " .. elv .. "/" .. Spells.ONESHOT_MIN_EXORT_LEVEL
    end

    local mana = bot:GetMana()
    if mana < Spells.ONESHOT_MIN_MANA then
        return false, string.format("Mana %d/%d", math.floor(mana), Spells.ONESHOT_MIN_MANA)
    end

    -- Refresher Orb check
    local has_refresher = false
    for i = 0, 8 do
        local item = bot:GetItemInSlot(i)
        if item ~= nil and item:GetName() == "item_refresher" then
            if item:IsFullyCastable() then
                has_refresher = true
            else
                return false, "Refresher on cooldown"
            end
        end
    end
    if not has_refresher then
        return false, "No Refresher Orb"
    end

    -- Blink check
    local has_blink = false
    for i = 0, 8 do
        local item = bot:GetItemInSlot(i)
        if item ~= nil and item:GetName() == "item_blink" then
            if item:IsFullyCastable() then
                has_blink = true
            else
                return false, "Blink on cooldown"
            end
        end
    end
    if not has_blink then
        return false, "No Blink Dagger"
    end

    local invoke = bot:GetAbilityByName("invoker_invoke")
    if invoke == nil or not invoke:IsFullyCastable() then
        return false, "Invoke on cooldown"
    end

    return true, "ONE-SHOT READY"
end

-------------------------------------------------------------------------------
-- Estimate total one-shot combo damage (improved with magic resist param)
-------------------------------------------------------------------------------
function Spells.EstimateOneShotDamage(bot, target_magic_resist)
    target_magic_resist = target_magic_resist or 0.25

    local exort = bot:GetAbilityByName("invoker_exort")
    local quas  = bot:GetAbilityByName("invoker_quas")
    local wex   = bot:GetAbilityByName("invoker_wex")

    local e_lvl = exort and exort:GetLevel() or 0
    local q_lvl = quas and quas:GetLevel() or 0
    local w_lvl = wex and wex:GetLevel() or 0

    -- All x2 with refresher
    local meteor_dmg = (275 + e_lvl * 57.5) * 2
    local emp_dmg = (100 + w_lvl * 50) * 0.5 * 2
    local blast_dmg = (40 + e_lvl * 40) * 2
    local tornado_dmg = (70 + w_lvl * 20 + q_lvl * 9) * 2

    local has_aghs = false
    for i = 0, 8 do
        local item = bot:GetItemInSlot(i)
        if item and (item:GetName() == "item_ultimate_scepter"
                  or item:GetName() == "item_ultimate_scepter_2") then
            has_aghs = true
        end
    end
    local ss_dmg = (100 + e_lvl * 62.5)
    if has_aghs then ss_dmg = ss_dmg * 2 end
    ss_dmg = ss_dmg * 2

    local magic_mult = 1 - target_magic_resist
    local total_magic = (meteor_dmg + emp_dmg + blast_dmg + tornado_dmg) * magic_mult
    local total_pure = ss_dmg  -- Sun Strike is pure

    return total_magic + total_pure
end

return Spells

-------------------------------------------------------------------------------
-- heroes/invoker/item_purchase.lua — Dynamic item purchasing (PvP Edition)
--
-- ★ PvP Additions:
--   • Bottle added for mid lane sustain
--   • Eul's Scepter in core build (Eul's combo is essential)
--   • Observer wards for vision
--   • Adaptive build based on enemy lineup
--   • Better build progression
-------------------------------------------------------------------------------
local Utils = require(GetScriptDirectory() .. "/lib/utils")
local InfoPanel = require(GetScriptDirectory() .. "/lib/info_panel")

local ItemPurchase = {}

-------------------------------------------------------------------------------
-- Build sequences — ★ PvP-optimized
-------------------------------------------------------------------------------
local STARTING_ITEMS = {
    "item_tango",
    "item_mantle",
    "item_mantle",
    "item_circlet",
    "item_branches",
    "item_branches",
}

local EARLY_GAME = {
    "item_bottle",                   -- ★ Bottle for mid lane sustain
    "item_null_talisman",
    "item_null_talisman",
    "item_boots",
    "item_hand_of_midas",           -- Invoker loves XP
}

-- ★ Exort build with Eul's for the combo
local CORE_ITEMS_EXORT = {
    "item_travel_boots",
    "item_cyclone",                  -- ★ Eul's Scepter (enables kill combo)
    "item_ultimate_scepter",        -- Aghs: cataclysm
    "item_blink",                    -- Initiation
}

local CORE_ITEMS_QW = {
    "item_travel_boots",
    "item_urn_of_shadows",
    "item_spirit_vessel",
    "item_ultimate_scepter",
}

local LUXURY_OFFENSIVE = {
    "item_refresher",
    "item_octarine_core",
    "item_sheepstick",
    "item_shivas_guard",
}

local LUXURY_DEFENSIVE = {
    "item_black_king_bar",
    "item_aeon_disk",
    "item_linken_sphere",
    "item_wind_waker",
}

local SITUATIONAL = {
    bkb           = "item_black_king_bar",
    euls          = "item_cyclone",
    force_staff   = "item_force_staff",
    orchid        = "item_orchid",
    bloodthorn    = "item_bloodthorn",
    hex           = "item_sheepstick",
    linkens       = "item_linken_sphere",
    aeon          = "item_aeon_disk",
    ward          = "item_ward_observer",
}

-------------------------------------------------------------------------------
-- Current build state
-------------------------------------------------------------------------------
local purchase_queue = {}
local build_initialized = false
local current_item_index = 1
local last_ward_time = -999
local WARD_INTERVAL = 360  -- Buy wards every 6 minutes

-------------------------------------------------------------------------------
-- Analyze enemy lineup
-------------------------------------------------------------------------------
local function AnalyzeEnemies()
    local result = {
        magic_heavy = false,
        has_silence = false,
        has_stuns = 0,
        physical_heavy = false,
        total_disables = 0,
        has_invis = false,       -- ★ NEW
    }

    local enemies = GetTeamPlayers(GetOpposingTeam())
    if enemies == nil then return result end

    local magic_heroes = {
        ["npc_dota_hero_lion"] = true,
        ["npc_dota_hero_lina"] = true,
        ["npc_dota_hero_zeus"] = true,
        ["npc_dota_hero_skywrath_mage"] = true,
        ["npc_dota_hero_tinker"] = true,
        ["npc_dota_hero_storm_spirit"] = true,
        ["npc_dota_hero_queen_of_pain"] = true,
    }

    local silence_heroes = {
        ["npc_dota_hero_silencer"] = true,
        ["npc_dota_hero_death_prophet"] = true,
        ["npc_dota_hero_night_stalker"] = true,
        ["npc_dota_hero_riki"] = true,
        ["npc_dota_hero_puck"] = true,
    }

    local physical_heroes = {
        ["npc_dota_hero_phantom_assassin"] = true,
        ["npc_dota_hero_juggernaut"] = true,
        ["npc_dota_hero_anti_mage"] = true,
        ["npc_dota_hero_ursa"] = true,
        ["npc_dota_hero_sven"] = true,
        ["npc_dota_hero_troll_warlord"] = true,
    }

    -- ★ Invis heroes
    local invis_heroes = {
        ["npc_dota_hero_riki"] = true,
        ["npc_dota_hero_bounty_hunter"] = true,
        ["npc_dota_hero_nyx_assassin"] = true,
        ["npc_dota_hero_clinkz"] = true,
        ["npc_dota_hero_weaver"] = true,
    }

    local magic_count = 0
    local physical_count = 0

    for _, player_id in pairs(enemies) do
        local hero_name = GetSelectedHeroName(player_id)
        if hero_name then
            if magic_heroes[hero_name] then magic_count = magic_count + 1 end
            if physical_heroes[hero_name] then physical_count = physical_count + 1 end
            if silence_heroes[hero_name] then result.has_silence = true end
            if invis_heroes[hero_name] then result.has_invis = true end
        end
    end

    result.magic_heavy = (magic_count >= 2)
    result.physical_heavy = (physical_count >= 2)

    return result
end

-------------------------------------------------------------------------------
-- Build purchase queue
-------------------------------------------------------------------------------
local function InitializeBuild()
    purchase_queue = {}

    -- Starting items
    for _, item in ipairs(STARTING_ITEMS) do
        table.insert(purchase_queue, item)
    end

    -- Early game
    for _, item in ipairs(EARLY_GAME) do
        table.insert(purchase_queue, item)
    end

    -- Core: Exort build with Eul's
    for _, item in ipairs(CORE_ITEMS_EXORT) do
        table.insert(purchase_queue, item)
    end

    -- Analyze enemies for situational
    local enemy_info = AnalyzeEnemies()

    -- BKB if magic heavy
    if enemy_info.magic_heavy then
        table.insert(purchase_queue, SITUATIONAL.bkb)
    end

    -- ★ Extra Eul's if silences (already in core, but force-staff as alt)
    if enemy_info.has_silence then
        table.insert(purchase_queue, SITUATIONAL.force_staff)
    end

    -- Luxury items
    for _, item in ipairs(LUXURY_OFFENSIVE) do
        table.insert(purchase_queue, item)
    end

    -- ★ If no BKB yet and we're getting deep, add it
    if not enemy_info.magic_heavy then
        table.insert(purchase_queue, SITUATIONAL.bkb)
    end

    build_initialized = true
    current_item_index = 1

    print("[INVOKER] Item build initialized:")
    for i, item in ipairs(purchase_queue) do
        print("  " .. i .. ". " .. item)
    end
end

-------------------------------------------------------------------------------
-- ★ Buy observer wards periodically
-------------------------------------------------------------------------------
local function TryBuyWards(bot)
    local game_time = DotaTime()
    if game_time - last_ward_time < WARD_INTERVAL then return end
    if game_time < 120 then return end  -- Don't buy wards in first 2 min

    local gold = bot:GetGold()
    if gold < 75 then return end

    -- Only buy if we don't already have wards
    local has_ward = Utils.HasItem(bot, "item_ward_observer")
    if not has_ward then
        bot:ActionImmediate_PurchaseItem("item_ward_observer")
        last_ward_time = game_time
        InfoPanel.SetDecision("Bought observer ward!")
    end
end

-------------------------------------------------------------------------------
-- ★ Buy dust if enemy has invis heroes
-------------------------------------------------------------------------------
local function TryBuyDust(bot)
    local enemy_info = AnalyzeEnemies()
    if not enemy_info.has_invis then return end

    local game_time = DotaTime()
    if game_time < 300 then return end  -- After 5 min

    local has_dust = Utils.HasItem(bot, "item_dust")
    if not has_dust then
        local gold = bot:GetGold()
        if gold >= 80 then
            bot:ActionImmediate_PurchaseItem("item_dust")
        end
    end
end

-------------------------------------------------------------------------------
-- ItemPurchaseThink
-------------------------------------------------------------------------------
function ItemPurchase.Think(bot)
    if not build_initialized then
        InitializeBuild()
    end

    -- ★ Buy wards and dust
    TryBuyWards(bot)
    TryBuyDust(bot)

    -- Nothing left to buy
    if current_item_index > #purchase_queue then
        InfoPanel.SetNextItem("Build Complete", 0)
        return
    end

    local next_item = purchase_queue[current_item_index]
    local item_cost = GetItemCost(next_item)
    local gold = bot:GetGold()

    local pretty_name = string.gsub(next_item, "^item_", "")
    InfoPanel.SetNextItem(pretty_name, math.max(0, item_cost - gold))

    -- Check if we already have it
    local has_it, _ = Utils.HasItem(bot, next_item)
    if has_it then
        current_item_index = current_item_index + 1
        return
    end

    -- Secret shop check
    if IsItemPurchasedFromSecretShop(next_item) then
        if gold >= item_cost then
            bot:ActionImmediate_PurchaseItem(next_item)
            current_item_index = current_item_index + 1
        else
            bot:SetNextItemPurchaseValue(item_cost)
        end
        return
    end

    -- Side shop check
    if IsItemPurchasedFromSideShop and IsItemPurchasedFromSideShop(next_item) then
        if gold >= item_cost then
            bot:ActionImmediate_PurchaseItem(next_item)
            current_item_index = current_item_index + 1
        end
        return
    end

    -- Regular purchase
    if gold >= item_cost then
        bot:ActionImmediate_PurchaseItem(next_item)
        current_item_index = current_item_index + 1
    else
        bot:SetNextItemPurchaseValue(item_cost)
    end
end

function ItemPurchase.GetNextItem()
    if current_item_index <= #purchase_queue then
        return purchase_queue[current_item_index]
    end
    return nil
end

function ItemPurchase.GetQueue()
    return purchase_queue
end

return ItemPurchase

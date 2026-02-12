-------------------------------------------------------------------------------
-- hero_selection.lua — PvP-ready hero selection
--
-- ONE bot picks Invoker (mid). The remaining bot slots get a balanced team:
--   Pos 1 (Carry): Juggernaut / Wraith King
--   Pos 3 (Offlane): Tidehunter / Axe
--   Pos 4 (Soft Support): Lion / Shadow Shaman
--   Pos 5 (Hard Support): Crystal Maiden / Witch Doctor
--
-- In a lobby, human players pick their own hero — this only affects bot slots.
-------------------------------------------------------------------------------

local pick_attempted = {}
local invoker_assigned = false

-- Complementary team heroes (fallbacks for non-Invoker bot slots)
local TEAM_COMP = {
    { "npc_dota_hero_juggernaut", "npc_dota_hero_wraith_king", "npc_dota_hero_phantom_assassin" },  -- Carry
    { "npc_dota_hero_tidehunter", "npc_dota_hero_axe", "npc_dota_hero_mars" },                      -- Offlane
    { "npc_dota_hero_lion", "npc_dota_hero_shadow_shaman", "npc_dota_hero_earthshaker" },            -- Pos 4
    { "npc_dota_hero_crystal_maiden", "npc_dota_hero_witch_doctor", "npc_dota_hero_jakiro" },        -- Pos 5
}

-- Track which heroes are already picked to avoid duplicates
local heroes_picked = {}
local comp_index = 1

function Think()
    local team = GetTeam()
    local team_members = GetTeamPlayers(team)
    if team_members == nil then return end

    for _, player_id in pairs(team_members) do
        if IsPlayerBot(player_id) and not pick_attempted[player_id] then
            -- First bot slot gets Invoker
            if not invoker_assigned then
                SelectHero(player_id, "npc_dota_hero_invoker")
                invoker_assigned = true
                heroes_picked["npc_dota_hero_invoker"] = true
                pick_attempted[player_id] = true
            else
                -- Remaining slots get team comp heroes
                if comp_index <= #TEAM_COMP then
                    local role_options = TEAM_COMP[comp_index]
                    local picked = false
                    for _, hero_name in ipairs(role_options) do
                        if not heroes_picked[hero_name] then
                            SelectHero(player_id, hero_name)
                            heroes_picked[hero_name] = true
                            picked = true
                            break
                        end
                    end
                    if not picked then
                        -- All options taken, pick first available
                        SelectHero(player_id, role_options[1])
                    end
                    comp_index = comp_index + 1
                end
                pick_attempted[player_id] = true
            end
        end
    end
end

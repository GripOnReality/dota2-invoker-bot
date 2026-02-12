-------------------------------------------------------------------------------
-- bot_generic.lua — Entry point: routes to hero-specific bot logic
--
-- The Dota 2 engine calls Think() on this file for each bot.
-- We detect if the bot is Invoker and hand off to the Invoker brain.
-------------------------------------------------------------------------------

local invoker_bot = nil

function Think()
    local bot = GetBot()
    if bot == nil then return end

    local hero_name = bot:GetUnitName()

    if hero_name == "npc_dota_hero_invoker" then
        -- Lazy-load the Invoker module
        if invoker_bot == nil then
            invoker_bot = require(GetScriptDirectory() .. "/heroes/invoker/bot")
            print("[InvokerBot] Loaded Invoker bot brain!")
        end
        invoker_bot.Think(bot)
    end

    -- Other heroes use default AI (no override needed)
end

-------------------------------------------------------------------------------
-- MinionThink — controls summons (Forge Spirits)
-------------------------------------------------------------------------------
function MinionThink(minion)
    if minion == nil then return end
    if not minion:IsAlive() then return end

    -- Get the owner's attack target and follow it
    local bot = GetBot()
    if bot == nil then return end

    -- Forge Spirits: attack whatever the hero is attacking
    local mode = bot:GetActiveMode()

    if mode == BOT_MODE_ATTACK or mode == BOT_MODE_LANING or mode == BOT_MODE_FARM then
        local attack_target = bot:GetAttackTarget()
        if attack_target and attack_target:IsAlive() then
            minion:Action_AttackUnit(attack_target, true)
            return
        end

        -- Otherwise attack nearest enemy
        local enemies = minion:GetNearbyLaneCreeps(800, true)
        if enemies and #enemies > 0 then
            minion:Action_AttackUnit(enemies[1], true)
            return
        end

        local neutrals = minion:GetNearbyNeutralCreeps(800)
        if neutrals and #neutrals > 0 then
            minion:Action_AttackUnit(neutrals[1], true)
            return
        end
    end

    -- Default: follow the hero
    minion:Action_MoveToLocation(bot:GetLocation())
end

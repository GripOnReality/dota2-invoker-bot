-------------------------------------------------------------------------------
-- item_purchase_generic.lua — Entry point for item purchasing
--
-- The engine calls ItemPurchaseThink() each frame.
-- We route Invoker to the custom item logic.
-------------------------------------------------------------------------------

local invoker_items = nil

function ItemPurchaseThink()
    local bot = GetBot()
    if bot == nil then return end

    local hero_name = bot:GetUnitName()

    if hero_name == "npc_dota_hero_invoker" then
        if invoker_items == nil then
            invoker_items = require(GetScriptDirectory() .. "/heroes/invoker/item_purchase")
            print("[InvokerBot] Loaded Invoker item purchase logic!")
        end
        invoker_items.Think(bot)
    end

    -- Other heroes: engine uses default item purchasing
end

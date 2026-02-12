-------------------------------------------------------------------------------
-- ability_item_usage_generic.lua — Entry point for ability/item usage
--
-- The engine calls AbilityUsageThink() each frame.
-- We route Invoker to custom ability logic.
-- NOTE: Our main bot.lua already calls ability_usage.Think(), so this
-- file exists as a fallback / for compatibility. The primary logic lives
-- in the Think() loop in bot.lua to keep all decisions synchronized.
-------------------------------------------------------------------------------

function AbilityUsageThink()
    -- Handled inside bot_generic.lua → heroes/invoker/bot.lua
    -- This is intentionally minimal to avoid double-processing.
end

function ItemUsageThink()
    -- Handled inside bot_generic.lua → heroes/invoker/ability_usage.lua
end

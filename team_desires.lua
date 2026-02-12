-------------------------------------------------------------------------------
-- team_desires.lua — Team-level macro strategy
--
-- Controls team-wide desires:
--   • When to push each lane
--   • When to do Roshan
--   • When to defend
--   • When to group up for fights
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- Push desires per lane (0-1)
-------------------------------------------------------------------------------
function TeamThink()
    -- Let individual bots handle their own decisions mostly
    -- This provides gentle nudges for team coordination
end

function GetDesire_PushTopLane()
    return CalculatePushDesire(LANE_TOP)
end

function GetDesire_PushMidLane()
    return CalculatePushDesire(LANE_MID)
end

function GetDesire_PushBotLane()
    return CalculatePushDesire(LANE_BOT)
end

-------------------------------------------------------------------------------
-- Defend desires
-------------------------------------------------------------------------------
function GetDesire_DefendTopLane()
    return CalculateDefendDesire(LANE_TOP)
end

function GetDesire_DefendMidLane()
    return CalculateDefendDesire(LANE_MID)
end

function GetDesire_DefendBotLane()
    return CalculateDefendDesire(LANE_BOT)
end

-------------------------------------------------------------------------------
-- Roshan desire
-------------------------------------------------------------------------------
function GetDesire_Roshan()
    local game_time = DotaTime()

    -- Don't Roshan before 20 minutes
    if game_time < 1200 then return 0 end

    -- Check if we have a numbers advantage
    local alive_allies = 0
    local alive_enemies = 0

    local team = GetTeam()
    local ally_players = GetTeamPlayers(team)
    local enemy_players = GetTeamPlayers(GetOpposingTeam())

    for _, id in pairs(ally_players) do
        if IsHeroAlive(id) then alive_allies = alive_allies + 1 end
    end
    for _, id in pairs(enemy_players) do
        if IsHeroAlive(id) then alive_enemies = alive_enemies + 1 end
    end

    -- Strong advantage → Roshan
    if alive_allies >= 4 and alive_enemies <= 2 then
        return 0.7
    end

    if alive_allies == 5 and alive_enemies <= 3 then
        return 0.5
    end

    return 0
end

-------------------------------------------------------------------------------
-- Helper: Calculate push desire for a lane
-------------------------------------------------------------------------------
function CalculatePushDesire(lane)
    local game_time = DotaTime()
    local desire = 0

    -- Base desire increases over time
    if game_time > 1200 then  -- After 20 min
        desire = 0.2
    end
    if game_time > 1800 then  -- After 30 min
        desire = 0.35
    end

    -- Check tower status
    local team = GetTeam()
    local enemy_tower = GetTower(GetOpposingTeam(), lane)

    -- Higher desire if enemy tower is low
    if enemy_tower and enemy_tower:IsAlive() then
        local tower_hp_pct = enemy_tower:GetHealth() / enemy_tower:GetMaxHealth()
        if tower_hp_pct < 0.3 then
            desire = desire + 0.3
        end
    end

    -- Check how many allies are alive
    local alive_count = 0
    local ally_players = GetTeamPlayers(team)
    for _, id in pairs(ally_players) do
        if IsHeroAlive(id) then alive_count = alive_count + 1 end
    end

    -- Push more aggressively with numbers advantage
    local enemy_alive = 0
    local enemy_players = GetTeamPlayers(GetOpposingTeam())
    for _, id in pairs(enemy_players) do
        if IsHeroAlive(id) then enemy_alive = enemy_alive + 1 end
    end

    if alive_count > enemy_alive + 1 then
        desire = desire + 0.25
    end

    return math.min(desire, 1.0)
end

-------------------------------------------------------------------------------
-- Helper: Calculate defend desire for a lane
-------------------------------------------------------------------------------
function CalculateDefendDesire(lane)
    local team = GetTeam()
    local our_tower = GetTower(team, lane)

    if our_tower == nil or not our_tower:IsAlive() then
        return 0.1  -- Tower already dead, low priority
    end

    local tower_hp_pct = our_tower:GetHealth() / our_tower:GetMaxHealth()

    local desire = 0

    -- Defend if tower is taking damage
    if tower_hp_pct < 0.8 then
        desire = 0.3
    end
    if tower_hp_pct < 0.5 then
        desire = 0.6
    end
    if tower_hp_pct < 0.25 then
        desire = 0.85
    end

    return desire
end

-- gmc_safespawn: if the player ends up outside the map or below the world
-- (e.g. a bad saved position, or collision not loaded yet), put them back
-- on the ground at the downtown spawn (same as ESX Config.DefaultSpawns[1]).

local SAFE = vector4(222.2027, -864.0162, 30.2922, 1.0)

-- Rough bounds of the GTA V map (land + nearby water), with margin.
local MIN_X, MAX_X = -4500.0, 4500.0
local MIN_Y, MAX_Y = -4500.0, 8500.0
local MIN_Z = -60.0                -- nothing playable is this far underground

local function outOfWorld(c)
    return c.x < MIN_X or c.x > MAX_X or c.y < MIN_Y or c.y > MAX_Y or c.z < MIN_Z
end

local function rescue(reason)
    local ped = PlayerPedId()
    print(('[gmc_safespawn] rescuing player (%s)'):format(reason))
    DoScreenFadeOut(300)
    while not IsScreenFadedOut() do Wait(0) end

    RequestCollisionAtCoord(SAFE.x, SAFE.y, SAFE.z)
    SetEntityCoordsNoOffset(ped, SAFE.x, SAFE.y, SAFE.z, false, false, false)
    SetEntityHeading(ped, SAFE.w)
    FreezeEntityPosition(ped, true)

    -- wait (max ~5s) for the ground collision around the spawn to load
    local t = GetGameTimer()
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() - t < 5000 do
        RequestCollisionAtCoord(SAFE.x, SAFE.y, SAFE.z)
        Wait(0)
    end

    FreezeEntityPosition(ped, false)
    SetEntityVelocity(ped, 0.0, 0.0, 0.0)
    DoScreenFadeIn(500)
end

-- Death/respawn moved to gmc_law (hospital bill, prison infirmary, fines).

CreateThread(function()
    local fallingSince = nil
    while true do
        Wait(1000)
        local ped = PlayerPedId()
        if DoesEntityExist(ped) and not IsEntityDead(ped) and IsScreenFadedIn() then
            local c = GetEntityCoords(ped)

            if outOfWorld(c) then
                fallingSince = nil
                rescue(('out of world at %.0f, %.0f, %.0f'):format(c.x, c.y, c.z))
            elseif IsPedFalling(ped) and not IsPedInParachuteFreeFall(ped)
                and GetPedParachuteState(ped) == -1 and not IsPedInAnyVehicle(ped, true) then
                -- a normal fall lasts a few seconds; 12s+ means falling through the map
                fallingSince = fallingSince or GetGameTimer()
                if GetGameTimer() - fallingSince > 12000 then
                    fallingSince = nil
                    rescue('falling for over 12 seconds')
                end
            else
                fallingSince = nil
            end
        end
    end
end)

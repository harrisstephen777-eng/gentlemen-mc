-- Closed businesses: if you're inside one after hours, you're put back outside.
local lastOutside = nil -- last spot you stood outside any building

local function isOpen(b, t)
    if not t or b.open == b.close then return true end
    if b.open < b.close then return t.hour >= b.open and t.hour < b.close end
    return t.hour >= b.open or t.hour < b.close -- closes after midnight
end

local function hourText(h) return ('%02d:00'):format(h) end

local function closedHere(pos)
    for _, b in ipairs(Config.Businesses) do
        for _, s in ipairs(b.spots) do
            if #(pos - s) < b.radius then return b end
        end
    end
end

local function putOutside(b, t)
    local ped = PlayerPedId()
    DoScreenFadeOut(400)
    while not IsScreenFadedOut() do Wait(0) end
    local to = lastOutside
    if not to then
        -- no known outside spot (e.g. you logged in here): nearest safe street spot
        local p = GetEntityCoords(ped)
        local ok, safe = GetSafeCoordForPed(p.x, p.y + 15.0, p.z, false, 16)
        to = ok and safe or vector3(p.x, p.y + 15.0, p.z)
    end
    SetEntityCoords(ped, to.x, to.y, to.z, false, false, false, false)
    Wait(600)
    DoScreenFadeIn(600)
    GMC.notify(b.label, ('Closed. Opens at %s (it\'s %02d:%02d).'):format(hourText(b.open), t.hour, t.minute), 'error', 8000)
end

CreateThread(function()
    while true do
        local sleep = 1000
        local ped = PlayerPedId()
        if not IsEntityDead(ped) then
            local pos = GetEntityCoords(ped)
            if GetInteriorFromEntity(ped) == 0 then
                if not IsPedInAnyVehicle(ped, false) and not IsPedFalling(ped) then lastOutside = pos end
            else
                local b = closedHere(pos)
                if b then
                    sleep = 300
                    local t = GMC.gameTime()
                    if not isOpen(b, t) then putOutside(b, t) end
                end
            end
        end
        Wait(sleep)
    end
end)

-- Other resources can ask: exports.gmc_hours:IsOpen('Ammu-Nation')
exports('IsOpen', function(label)
    local t = GMC.gameTime()
    for _, b in ipairs(Config.Businesses) do
        if b.label == label then return isOpen(b, t) end
    end
    return true
end)

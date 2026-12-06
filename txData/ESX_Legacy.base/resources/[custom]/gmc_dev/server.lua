-- Console only (src 0 = server console / rcon).
-- gmcview x y z pitch yaw [fov] [seconds]  : show every client the view from that camera
-- gmcviewend                               : put the normal camera back
RegisterCommand('gmcview', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:view', -1, tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4]) or 0.0, tonumber(a[5]) or 0.0, tonumber(a[6]) or 50.0, tonumber(a[7]) or 20)
end, true)
RegisterCommand('gmcviewend', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:viewEnd', -1)
end, true)
RegisterNetEvent('gmc_dev:log', function(msg)
    print(('[gmc_dev] %s: %s'):format(GetPlayerName(source), tostring(msg)))
end)
-- gmcpick sx sy : what is at that point of the current gmcview picture (0..1, top-left 0,0)
RegisterCommand('gmcpick', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:pick', -1, tonumber(a[1]) or 0.5, tonumber(a[2]) or 0.5)
end, true)
RegisterCommand('gmctp', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:tp', -1, tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4]) or 0.0)
end, true)
RegisterCommand('gmcback', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:back', -1)
end, true)
RegisterCommand('gmcdeco', function(src, a)
    if src ~= 0 then return end
    if a[1] == 'list' then TriggerClientEvent('gmc_dev:decoList', -1, tonumber(a[2]) or 3)
    elseif a[1] == 'show' then TriggerClientEvent('gmc_dev:decoShow', -1, tonumber(a[2]), tonumber(a[3])) end
end, true)
RegisterNetEvent('gmc_dev:decoDump', function(character, text)
    SaveResourceFile(GetCurrentResourceName(), ('deco_%d.txt'):format(character), text, -1)
    print(('[gmc_dev] wrote deco_%d.txt'):format(character))
end)
RegisterCommand('gmccloth', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:cloth', -1, tonumber(a[1]) or 11, tonumber(a[2]) or 160)
end, true)
RegisterCommand('gmcscan', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:scan', -1, tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4]), tonumber(a[5]))
end, true)
RegisterCommand('gmcvests', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:vests', -1, a[1] == 'clear')
end, true)

-- gmccoll : print which clothing pack each Bikers-era cut drawable comes from (client log)
RegisterCommand('gmccoll', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:coll', -1)
end, true)

-- gmcbucket <playerId> [reset] : which routing bucket (world copy) a player is in; reset puts them back in the main world
RegisterCommand('gmcbucket', function(src, a)
    if src ~= 0 then return end
    local pid = tonumber(a[1])
    if not pid or not GetPlayerName(pid) then print('usage: gmcbucket <playerId> [reset]') return end
    local b = GetPlayerRoutingBucket(pid)
    print(('[gmcbucket] %s is in bucket %d (population %s)'):format(GetPlayerName(pid), b, b == 0 and 'main world' or 'PRIVATE'))
    if a[2] == 'reset' and b ~= 0 then
        SetPlayerRoutingBucket(pid, 0)
        print('[gmcbucket] moved to bucket 0')
    end
end, true)

-- gmccount : how many people and vehicles are around each player (ambient vs script-made), in the client log
RegisterCommand('gmccount', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:count', -1)
end, true)

RegisterCommand('gmcpop', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:pop', -1, math.max(0, math.min(3, tonumber(a[1]) or 3)))
end, true)

RegisterCommand('gmczones', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:zones', -1, a)
end, true)

RegisterCommand('gmczoneat', function(src, a)
    if src ~= 0 then return end
    if a[1] then
        local list = {}
        for i = 1, #a, 2 do list[#list + 1] = { a[i] .. ',' .. a[i + 1], tonumber(a[i]) + 0.0, tonumber(a[i + 1]) + 0.0, 30.0 } end
        TriggerClientEvent('gmc_dev:zoneat', -1, list)
        return
    end
    TriggerClientEvent('gmc_dev:zoneat', -1, {
        { 'rust_devils', 939.6, -1458.0, 30.45 }, { 'iron_saints', 273.3, -1825.2, 25.9 }, { 'black_vultures', 1997.5, 3060.1, 47.0 },
        { 'steel_pilgrims', 982.0, -103.5, 74.8 }, { 'coyote_kings', -1478.3, -950.4, 9.3 }, { 'compound', -455.0, -1705.0, 18.8 },
        { 'crowns', -150.0, -1620.0, 33.0 }, { 'dukes', -649.0, -839.0, 40.0 }, { 'lobos', 400.0, -1850.0, 27.5 }, { 'reapers', 850.0, -2170.0, 30.0 }, { 'hermanos', 1340.0, -1640.0, 52.0 } })
end, true)

-- gmcnear: print the models of the people right around the player (2026-12-05)
RegisterCommand('gmcnear', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:near', -1)
end, true)

-- gmcclock: the game clock and whose party night it is (2026-12-05)
RegisterCommand('gmcclock', function(src)
    if src ~= 0 then return end
    local t = GlobalState.gmcTime
    print('[gmc_dev] clock ' .. json.encode(t) .. ' partyDay=' .. tostring(GmcTime and t and GmcTime.PartyDay(t)))
end, true)
RegisterCommand('gmcgrid', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:grid', -1, tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4]))
end, true)
RegisterCommand('gmcmodels', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:models', -1, table.concat(a, ','))
end, true)

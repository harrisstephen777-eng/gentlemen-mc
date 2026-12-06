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

-- gmcobjs [radius]: objects near the player with their model names (read-only, 2026-12-06)
RegisterCommand('gmcobjs', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:objs', -1, tonumber(a[1]) or 40.0)
end, true)

-- gmchoop <cx cy floorZ half>: anything hanging 2.4-4.5 m above the floor (backboards), read-only
RegisterCommand('gmchoop', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:hoop', -1, tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4]))
end, true)

-- gmcrays <x y z len>: horizontal rays all around a point, prints hits + surface normals (read-only)
RegisterCommand('gmcrays', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:rays', -1, tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4]) or 15.0)
end, true)

-- gmcanim dict:anim dict:anim ...: do these animations exist (read-only)
RegisterCommand('gmcanim', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:anim', -1, a)
end, true)

RegisterCommand('gmcint', function(src)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:int', -1, {
        { 'weed', 1051.49, -3196.54, -39.15 }, { 'meth', 1009.5, -3196.6, -38.99 }, { 'coke', 1093.6, -3196.6, -39.0 },
        { 'cash', 1121.9, -3195.34, -40.4 }, { 'docs', 1165.0, -3196.6, -39.01 }, { 'club', -1604.664, -3012.583, -78.0 },
        { 'bunker', 892.6384, -3245.8664, -98.2645 }, { 'warehouse', 994.5925, -3002.594, -39.64699 },
        { 'apt_integrity', -35.31277, -580.4199, 88.71221 }, { 'apt_richards', -915.811, -379.432, 113.6748 }, { 'apt_delperro', -1477.14, -538.7499, 55.5264 },
        { 'clubhouse1', 1120.96, -3152.57, -37.06 }, { 'clubhouse2', 998.48, -3164.71, -38.90 },
        { 'route68_mlo', 45.83, 2784.0, 57.88 }, { 'hl6', -609.5669, 51.28212, -183.9808 },
        { 'sp_michael', -802.311, 175.056, 72.8446 }, { 'sp_franklin_aunt', -9.96562, -1438.54, 31.1015 }, { 'sp_floyd', -1150.703, -1520.713, 10.633 },
        { 'sp_trevor', 1985.48132, 3828.76757, 32.5 }, { 'sp_simeon', -47.1617, -1115.3327, 26.5 } })
end, true)

RegisterCommand('gmcintid', function(src, a)
    if src ~= 0 then return end
    local ids = {}
    for _, v in ipairs(a) do ids[#ids + 1] = tonumber(v) end
    TriggerClientEvent('gmc_dev:intid', -1, ids)
end, true)

RegisterCommand('gmcdoortest', function(src) if src == 0 then TriggerClientEvent('gmc_dev:doortest', -1) end end, true)

RegisterCommand('gmcwhere', function(src) if src == 0 then TriggerClientEvent('gmc_dev:where', -1) end end, true)

-- gmcguns: live weapons and ammo in each player's ox_inventory (read-only)
RegisterCommand('gmcguns', function(src)
    if src ~= 0 then return end
    for _, id in ipairs(GetPlayers()) do
        local items = exports.ox_inventory:GetInventoryItems(tonumber(id)) or {}
        for _, it in pairs(items) do
            local n = tostring(it.name)
            if n:find('WEAPON') or n:find('ammo') then
                print(('[gmcguns] %s: %s x%d ammo %s durability %s'):format(id, n, it.count or 0, tostring(it.metadata and it.metadata.ammo), tostring(it.metadata and it.metadata.durability)))
            end
        end
    end
    TriggerClientEvent('gmc_dev:guns', -1)
end, true)

RegisterCommand('gmcscan', function(src, a) if src == 0 then TriggerClientEvent('gmc_dev:scanAround', -1, a[1]) end end, true)

RegisterCommand('gmcprops', function(src, a) if src == 0 then TriggerClientEvent('gmc_dev:props', -1, a[1]) end end, true)

RegisterCommand('gmcpeds', function(src, a) if src == 0 then TriggerClientEvent('gmc_dev:peds', -1, a[1]) end end, true)

RegisterCommand('gmcfence', function(src) if src == 0 then TriggerClientEvent('gmc_dev:fence', -1) end end, true)

RegisterCommand('gmcat', function(src, a)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_dev:at', -1, tonumber(a[1]), tonumber(a[2]), tonumber(a[3]))
end, true)

-- gmcsv: where every player is and what they're in, read on the server (read-only)
RegisterCommand('gmcsv', function(src)
    if src ~= 0 then return end
    for _, id in ipairs(GetPlayers()) do
        local ped = GetPlayerPed(id)
        local p = GetEntityCoords(ped)
        local v = GetVehiclePedIsIn(ped, false)
        print(('[gmcsv] %s at %.1f %.1f %.1f vehicle %s'):format(GetPlayerName(id), p.x, p.y, p.z, v ~= 0 and tostring(GetEntityModel(v)) or 'none'))
    end
end, true)

-- gmcwear: what every player has on (component 11 torso, 8 undershirt, 3 arms) - read-only
RegisterCommand('gmcwear', function(src)
    if src ~= 0 then return end
    for _, id in ipairs(GetPlayers()) do TriggerClientEvent('gmc_dev:wear', tonumber(id)) end
end, true)

RegisterCommand('gmcunstick', function(src)
    if src ~= 0 then return end
    for _, id in ipairs(GetPlayers()) do TriggerClientEvent('gmc_dev:unstick', tonumber(id)) end
end, true)

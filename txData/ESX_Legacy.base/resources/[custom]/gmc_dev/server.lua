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

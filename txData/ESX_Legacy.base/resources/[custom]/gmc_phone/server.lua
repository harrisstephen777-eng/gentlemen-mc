-- Server console only (testing): gmcphone [app number 1-4 | close]
RegisterCommand('gmcphone', function(src, args)
    if src ~= 0 then return end
    TriggerClientEvent('gmc_phone:debug', -1, args[1])
end, true)

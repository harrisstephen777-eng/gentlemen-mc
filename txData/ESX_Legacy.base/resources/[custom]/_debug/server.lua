RegisterNetEvent('debug:log', function(tag, msg)
    print(('[DEBUG][%s] %s'):format(tostring(tag), tostring(msg)))
end)

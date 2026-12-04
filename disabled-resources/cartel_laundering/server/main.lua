local ESX = exports['es_extended']:getSharedObject()

-- source -> { amount = number, startedAt = number (os.time() seconds) }
-- Server-side truth for an in-progress laundering session. The client's
-- progress bar is purely visual - completion is only ever paid out based on
-- what's tracked here, re-checked against this table and real elapsed
-- server time, never the client's own timer or its "I finished" claim.
local activeSessions = {}

lib.callback.register('cartel_laundering:start', function(source)
    if activeSessions[source] then
        return false
    end

    local amount = exports.ox_inventory:GetItemCount(source, Config.LaunderItem)
    if not amount or amount <= 0 then
        TriggerClientEvent('ESX:Notify', source, 'error', 5000, 'You don\'t have any dirty money to launder.')
        return false
    end

    activeSessions[source] = {
        amount = amount,
        startedAt = os.time(),
    }

    return true
end)

RegisterNetEvent('cartel_laundering:finish', function(clientCompleted)
    local src = source
    local session = activeSessions[src]
    activeSessions[src] = nil

    if not session then
        return
    end

    if not clientCompleted then
        -- Player cancelled the progress bar - no payout, nothing removed.
        return
    end

    -- Server-authoritative time check: the client's progress bar reporting
    -- "completed" is not trusted by itself - independently verify enough
    -- real server-side time has actually elapsed. GraceMs only absorbs
    -- normal network/tick latency, it does not shorten the real wait.
    local elapsedMs = (os.time() - session.startedAt) * 1000
    if elapsedMs < (Config.DurationMs - Config.GraceMs) then
        print(('[cartel_laundering] REJECTED payout for source=%s: elapsed=%dms, required=%dms (possible client time manipulation)'):format(src, elapsedMs, Config.DurationMs))
        return
    end

    -- Re-verify the player still actually holds at least the amount
    -- recorded at session start - prevents a player who drops/sells/loses
    -- the item mid-animation from still getting paid for money they no
    -- longer have (a TOCTOU gap between session start and this completion
    -- check).
    local currentAmount = exports.ox_inventory:GetItemCount(src, Config.LaunderItem)
    local amountToLaunder = math.min(session.amount, currentAmount)

    if amountToLaunder <= 0 then
        TriggerClientEvent('ESX:Notify', src, 'error', 5000, 'You no longer have the dirty money to launder.')
        return
    end

    local removed = exports.ox_inventory:RemoveItem(src, Config.LaunderItem, amountToLaunder)
    if not removed then
        return
    end

    local xPlayer = ESX.GetPlayerFromId(src)
    if not xPlayer then
        return
    end

    local payout = math.floor(amountToLaunder * (1 - (Config.CutPercent / 100)))
    xPlayer.addAccountMoney('bank', payout, 'cartel_laundering')

    TriggerClientEvent('ESX:Notify', src, 'success', 5000, ('Laundered $%d - $%d after the %d%% cut.'):format(amountToLaunder, payout, Config.CutPercent))
end)

-- Clean up a session if the player disconnects mid-launder (no double-spend
-- risk either way since nothing is removed/paid until "finish" resolves
-- successfully, but avoids a stale table entry lingering forever).
AddEventHandler('playerDropped', function()
    activeSessions[source] = nil
end)

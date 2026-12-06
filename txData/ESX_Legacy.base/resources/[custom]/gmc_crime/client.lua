local KEY = Config.ActionKey
local busy = false
local fencePed, dealerPed = nil, nil
local drug = nil -- { dest, blip, deadline }

local function wanted(stars)
    local pid = PlayerId()
    if GetPlayerWantedLevel(pid) < stars then
        SetPlayerWantedLevel(pid, stars, false)
        SetPlayerWantedLevelNow(pid, false)
    end
end

local function progress(seconds, label, anim)
    local opts = {
        duration = seconds * 1000, label = label, canCancel = true,
        disable = { move = true, car = true },
    }
    if anim then opts.anim = anim end
    return lib.progressBar(opts)
end

local function gunOut()
    return IsPedArmed(PlayerPedId(), 4)
end

-- Holdups (store register / Fleeca vault) -------------------------------------

local function holdup(kind, index)
    busy = true
    local ok, msg = lib.callback.await('gmc_crime:begin', false, kind, index)
    if not ok then GMC.notify('Crime', msg, 'error') busy = false return end
    local cfg = kind == 'store' and Config.StoreHoldup or Config.Fleeca
    wanted(cfg.wanted)
    local secs = kind == 'store' and cfg.seconds or cfg.drillSeconds
    local label = kind == 'store' and 'Emptying the register...' or 'Drilling the vault...'
    local done = progress(secs, label, { scenario = 'PROP_HUMAN_BUM_BIN' })
    local paid, amount = lib.callback.await('gmc_crime:finish', false, done)
    if paid then
        GMC.notify('Score', ('You got $%d in dirty money. The fence (night only) will clean it.'):format(amount), 'success', 10000)
    elseif done then
        GMC.notify('Crime', 'Came up empty.', 'error')
    end
    busy = false
end

-- Car break-in --------------------------------------------------------------

local function parkedCarNearby(p)
    local best, bestDist = nil, 3.5
    for _, v in ipairs(GetGamePool('CVehicle')) do
        local d = #(p - GetEntityCoords(v))
        if d < bestDist and IsVehicleSeatFree(v, -1)
            and not IsEntityAMissionEntity(v) and GetVehicleClass(v) < 13 then
            best, bestDist = v, d
        end
    end
    return best
end

local function breakIn(veh)
    busy = true
    if not NetworkGetEntityIsNetworked(veh) then NetworkRegisterEntityAsNetworked(veh) end
    TaskTurnPedToFaceEntity(PlayerPedId(), veh, 800)
    Wait(800)
    if progress(Config.BreakIn.seconds, 'Picking the lock...', { dict = 'veh@break_in@0h@p_m_one@', clip = 'low_force_entry_ds', flag = 1 }) then
        local ok, goods, broke = lib.callback.await('gmc_crime:breakIn', false, NetworkGetNetworkIdFromEntity(veh))
        if not ok then
            GMC.notify('Break-in', goods, 'error')
        else
            SetVehicleDoorsLocked(veh, 1)
            SetVehicleNeedsToBeHotwired(veh, true)
            local msg = goods > 0 and ('You grabbed %d stolen goods. A fence will buy them after dark.'):format(goods) or 'Nothing worth taking.'
            if broke then msg = msg .. ' Your lockpick snapped.' end
            GMC.notify('Break-in', msg, 'success')
            if math.random(100) <= Config.BreakIn.alarmChance then
                SetVehicleAlarm(veh, true)
                StartVehicleAlarm(veh)
                wanted(1)
                GMC.notify('Break-in', 'The alarm went off!', 'error')
            end
        end
    end
    busy = false
end

-- Fence & drug dealer peds (night only) ---------------------------------------

local function spawnPed(def)
    if not GMC.loadModel(def.model) then return nil end
    local z = GMC.groundZ(def.coords.x, def.coords.y, def.coords.z)
    local ped = CreatePed(4, def.model, def.coords.x, def.coords.y, z, def.coords.w, false, true)
    SetEntityInvincible(ped, true)
    FreezeEntityPosition(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_SMOKING', 0, true)
    SetModelAsNoLongerNeeded(def.model)
    return ped
end

CreateThread(function()
    while true do
        Wait(2000)
        local p = GetEntityCoords(PlayerPedId())
        local night = GMC.isNight()
        for _, entry in ipairs({ { 'fence', Config.Fence }, { 'dealer', Config.DrugRun } }) do
            local name, def = entry[1], entry[2]
            local ped = name == 'fence' and fencePed or dealerPed
            local near = #(p - def.coords.xyz) < 120.0
            if night and near and not (ped and DoesEntityExist(ped)) then
                ped = spawnPed(def)
            elseif (not night or not near) and ped then
                DeleteEntity(ped)
                ped = nil
            end
            if name == 'fence' then fencePed = ped else dealerPed = ped end
        end
    end
end)

local function sellGoods()
    local ok, what, total = lib.callback.await('gmc_crime:fence', false)
    if ok then GMC.notify('Fence', ('Sold %s for $%d dirty.'):format(what, total), 'success')
    else GMC.notify('Fence', what, 'error') end
end

local function launder()
    local ok, n = lib.callback.await('gmc_crime:launderStart', false)
    if not ok then GMC.notify('Fence', n, 'error') return end
    busy = true
    local done = progress(Config.Launder.seconds, ('Cleaning $%d...'):format(n))
    busy = false
    local ok2, dirty, clean = lib.callback.await('gmc_crime:launderFinish', false, done)
    if ok2 then GMC.notify('Fence', ('$%d dirty came back as $%d in your bank.'):format(dirty, clean), 'success', 10000)
    else GMC.notify('Fence', dirty, 'error') end
end

local function sellToFence()
    local choice = GMC.choose('Fence', {
        { label = 'Sell stolen goods & jewels', value = 'sell' },
        { label = ('Clean dirty money (he keeps %d%%)'):format(Config.Launder.cutPercent), value = 'launder' },
    })
    if choice == 'sell' then sellGoods() elseif choice == 'launder' then launder() end
end

-- Drug runs -------------------------------------------------------------------

local function endDrugRun()
    if drug then GMC.removeBlip(drug.blip) end
    drug = nil
end

local function startDrugRun()
    local dest = GMC.randomRoadSpot(Config.DrugRun.coords.xyz, Config.DrugRun.minDist, Config.DrugRun.maxDist)
    local ok, seconds = lib.callback.await('gmc_crime:drugStart', false, dest)
    if not ok then GMC.notify('Dealer', seconds, 'error') return end
    drug = { dest = dest, deadline = GetGameTimer() + seconds * 1000 }
    drug.blip = GMC.blip(dest, 501, 1, 'Drop-off', true)
    GMC.notify('Dealer', ('Take this to the drop. You\'ve got %d:%02d. Don\'t get pulled over.'):format(seconds // 60, seconds % 60), 'inform', 10000)
end

CreateThread(function()
    while true do
        Wait(1000)
        if drug then
            local left = (drug.deadline - GetGameTimer()) // 1000
            if left < 0 then
                TriggerServerEvent('gmc_crime:drugFail')
                endDrugRun()
                GMC.notify('Dealer', 'Too slow. The buyer is gone. Don\'t come back for a while.', 'error')
            elseif IsEntityDead(PlayerPedId()) then
                TriggerServerEvent('gmc_crime:drugFail')
                endDrugRun()
            end
        end
    end
end)

CreateThread(function() -- countdown on screen
    while true do
        if drug then
            local left = math.max(0, (drug.deadline - GetGameTimer()) // 1000)
            SetTextFont(4) SetTextScale(0.5, 0.5) SetTextColour(255, 80, 80, 255) SetTextOutline()
            BeginTextCommandDisplayText('STRING')
            AddTextComponentSubstringPlayerName(('DROP-OFF  %d:%02d'):format(left // 60, left % 60))
            EndTextCommandDisplayText(0.45, 0.05)
            Wait(0)
        else
            Wait(1000)
        end
    end
end)

-- Prompts ---------------------------------------------------------------------

CreateThread(function()
    -- everything you can rob, marked red on the map (2026-12-05)
    for _, def in ipairs({ { Config.Fleeca.vault, 'Robbery target' }, { Config.Jewelry.entrance, 'Robbery target' } }) do
        local b = GMC.blip(def[1], 500, 1, def[2])
        SetBlipScale(b, 1.0)
        SetBlipAsShortRange(b, false)
    end
    for _, at in ipairs(Config.Stores) do
        local b = GMC.blip(at, 500, 1, 'Robbery target')
        SetBlipScale(b, 0.7)
        SetBlipAsShortRange(b, true)
    end
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        local p = GetEntityCoords(ped)
        local inVeh = IsPedInAnyVehicle(ped, false)
        local prompt, action

        if not busy and not inVeh and not IsEntityDead(ped) then
            -- store registers
            for i, s in ipairs(Config.Stores) do
                if #(p - s) < 2.0 then
                    if gunOut() then prompt, action = '[G] Rob the register', function() holdup('store', i) end
                    else prompt = 'Pull a gun to rob this register' end
                    break
                end
            end
            -- Fleeca vault
            if not prompt and #(p - Config.Fleeca.vault) < 2.0 then
                if gunOut() then prompt, action = '[G] Drill the vault', function() holdup('fleeca') end
                else prompt = 'Pull a gun to hit the vault' end
            end
            -- Vangelico cases
            if not prompt and #(p - Config.Jewelry.entrance) < 25.0 then
                for i, c in ipairs(Config.Jewelry.cases) do
                    if #(p - c) < 1.3 then
                        if gunOut() then
                            prompt = '[G] Smash the case'
                            action = function()
                                busy = true
                                wanted(Config.Jewelry.wanted)
                                if progress(Config.Jewelry.smashSeconds, 'Smashing...', { dict = 'missheist_jewel', clip = 'smash_case', flag = 1 }) then
                                    local ok, n, left = lib.callback.await('gmc_crime:smash', false, i)
                                    if ok then GMC.notify('Vangelico', ('+%d jewels. %d cases left. Sell to the fence after dark.'):format(n, left), 'success')
                                    else GMC.notify('Vangelico', n, 'error') end
                                end
                                busy = false
                            end
                        else
                            prompt = 'Pull a gun to smash the cases'
                        end
                        break
                    end
                end
            end
            -- fence
            if not prompt and fencePed and DoesEntityExist(fencePed) and #(p - GetEntityCoords(fencePed)) < 2.5 then
                prompt, action = '[G] Talk to the fence', sellToFence
            end
            -- dealer / drop-off
            if not prompt and dealerPed and DoesEntityExist(dealerPed) and not drug and #(p - GetEntityCoords(dealerPed)) < 2.5 then
                prompt, action = '[G] Ask the dealer for work', startDrugRun
            end
            if not prompt and drug and #(p - drug.dest) < 8.0 then
                prompt = '[G] Hand off the package'
                action = function()
                    local ok, amount = lib.callback.await('gmc_crime:drugDeliver', false)
                    endDrugRun()
                    if ok then
                        GMC.notify('Drop-off', ('Paid $%d dirty.'):format(amount), 'success')
                        if math.random(100) <= Config.DrugRun.wantedChance then
                            wanted(2)
                            GMC.notify('Drop-off', 'A patrol car saw the handoff. Move!', 'error')
                        end
                    else
                        GMC.notify('Drop-off', amount, 'error')
                    end
                end
            end
            -- break into a parked car: stand still next to it with a lockpick in your pockets
            if not prompt and GetEntitySpeed(ped) < 0.5 and (exports.ox_inventory:Search('count', 'lockpick') or 0) > 0 then
                local veh = parkedCarNearby(p)
                if veh then
                    prompt, action = '[G] Break into this car (needs a lockpick)', function() breakIn(veh) end
                end
            end
        end

        if prompt then
            sleep = 0
            GMC.prompt(prompt)
            if action and IsControlJustReleased(0, KEY) then GMC.prompt(nil) action() end
        else
            GMC.prompt(nil)
        end
        Wait(sleep)
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if fencePed then DeleteEntity(fencePed) end
    if dealerPed then DeleteEntity(dealerPed) end
    endDrugRun()
end)

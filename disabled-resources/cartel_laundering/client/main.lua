local ped = nil
local inRange = false
local busy = false

local function spawnPed()
    -- Bounded model-load wait, not an unbounded one - see the config.lua
    -- comment for why an unbounded RequestModel loop is a real risk in this
    -- project, not just theoretical.
    RequestModel(Config.NPCModel)
    local waited = 0
    -- Re-request while waiting: on the slow drive GTA can drop a single
    -- request (same bug that caused the character-select black screen).
    while not HasModelLoaded(Config.NPCModel) and waited < 30000 do
        Wait(200)
        waited = waited + 200
        RequestModel(Config.NPCModel)
    end
    if not HasModelLoaded(Config.NPCModel) then
        print('[cartel_laundering] ERROR: NPC model failed to load, skipping ped spawn')
        return
    end

    ped = CreatePed(4, Config.NPCModel, Config.NPCCoords.x, Config.NPCCoords.y, Config.NPCCoords.z - 1.0, Config.NPCCoords.w, false, true)
    SetEntityInvincible(ped, true)
    FreezeEntityPosition(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
    SetModelAsNoLongerNeeded(Config.NPCModel)
end

CreateThread(function()
    spawnPed()

    while true do
        Wait(500)
        local playerCoords = GetEntityCoords(PlayerPedId())
        local dist = #(playerCoords - Config.NPCCoords.xyz)

        if dist <= Config.InteractDistance then
            if not inRange then
                inRange = true
                lib.showTextUI('[E] Launder money', { position = 'left' })
            end
        elseif inRange then
            inRange = false
            lib.hideTextUI()
        end
    end
end)

CreateThread(function()
    while true do
        Wait(0)
        if inRange and not busy and IsControlJustReleased(0, 51) then -- 38 = INPUT_CONTEXT (E)
            busy = true
            lib.hideTextUI()

            -- Server decides the actual amount held and the payout - this
            -- client event only asks the server to START a session. Never
            -- send an amount from here; the server re-derives it itself
            -- (same "never trust a client-supplied amount" rule this whole
            -- project has been built on).
            local started = lib.callback.await('cartel_laundering:start', false)

            if not started then
                busy = false
            else
                local completed = lib.progressBar({
                    duration = Config.DurationMs,
                    label = 'Laundering money...',
                    canCancel = true,
                    disable = { move = true, combat = true, mouse = false },
                })

                TriggerServerEvent('cartel_laundering:finish', completed)
                busy = false
            end
        end
    end
end)

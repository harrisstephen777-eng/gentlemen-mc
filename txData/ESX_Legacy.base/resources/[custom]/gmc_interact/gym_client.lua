-- GYM: work out at Muscle Beach or any gym equipment to get stronger.
-- Strength (0-100) makes punches and melee hit harder, raises GTA's own
-- strength stat, and thickens the neck/shoulders as you get bigger.
local G = Config.Gym
local KEY = GMC.KEY or 51
local BACK = 177
local strength = 0
local working = false
local showing = false
local ESX = exports['es_extended']:getSharedObject()

local EQUIP = {}
for _, m in ipairs(G.equipment) do EQUIP[joaat(m)] = true end

-- other scripts' prompts own the button
local others, ME = {}, GetCurrentResourceName()
AddEventHandler('gmc_basics:prompt', function(res, text) if res ~= ME then others[res] = text end end)
local function otherPrompt() for _, t in pairs(others) do if t then return true end end return false end

local function load()
    local s = lib.callback.await('gmc_interact:getStrength', false)
    if s then strength = s end
end
CreateThread(function()
    while not ESX or not ESX.IsPlayerLoaded or not ESX.IsPlayerLoaded() do Wait(1000) end
    load()
end)
RegisterNetEvent('esx:playerLoaded', function() SetTimeout(3000, load) end)

-- Apply strength to the character every couple of seconds (skin reloads reset the neck)
CreateThread(function()
    while true do
        Wait(2000)
        local pid, ped = PlayerId(), PlayerPedId()
        SetPlayerMeleeWeaponDamageModifier(pid, 1.0 + (strength / G.max) * G.meleeBonus)
        StatSetInt(`MP0_STRENGTH`, strength, true)
        if strength >= 10 then
            SetPedFaceFeature(ped, 19, math.min(1.0, strength / G.max)) -- neck thickness
        end
    end
end)

exports('GetStrength', function() return strength end)
function GymWorking() return working end

local BARS = { [joaat('prop_beach_bars_01')] = true, [joaat('prop_beach_bars_02')] = true, [joaat('prop_pris_bars_01')] = true, [joaat('prop_muscle_bench_05')] = true }

-- returns place label, and whether a chin-up bar is right there
local function nearGym()
    local p = GetEntityCoords(PlayerPedId())
    local label, bar = nil, false
    for _, z in ipairs(G.zones) do
        if #(p - z.center) < z.radius then label = z.label end
    end
    for _, obj in ipairs(GetGamePool('CObject')) do
        local m = GetEntityModel(obj)
        if EQUIP[m] and #(GetEntityCoords(obj) - p) < 2.5 then
            label = label or 'Gym equipment'
            if BARS[m] then bar = true end
        end
    end
    return label, bar
end

local function workout(ex)
    working = true
    local ped = PlayerPedId()
    ClearPedTasks(ped)
    TaskStartScenarioInPlace(ped, ex.scenario, 0, true)
    local t0, quit, sets = GetGameTimer(), false, 0
    while not quit do
        Wait(0)
        local left = G.setSeconds - math.floor((GetGameTimer() - t0) / 1000)
        GMC.prompt(('%s - set %d: %ds left   [B] stop'):format(ex.label, sets + 1, math.max(0, left)))
        DisableControlAction(0, BACK, true)
        if IsDisabledControlJustReleased(0, BACK) or IsEntityDead(ped) or IsPedRagdoll(ped) then quit = true end
        if left <= 0 then
            local ok, newS, msg = lib.callback.await('gmc_interact:workoutSet', false)
            if ok then
                strength = newS
                sets = sets + 1
                GMC.notify('Workout', ('Strength %d/%d - punches hit %d%% harder.'):format(strength, G.max, math.floor((strength / G.max) * G.meleeBonus * 100 + 0.5)), 'success', 4500)
            else
                GMC.notify('Workout', msg or 'You\'re worn out.', 'warning', 7000)
                quit = true
            end
            t0 = GetGameTimer()
        end
    end
    GMC.prompt(nil)
    ClearPedTasks(ped)
    working = false
end

CreateThread(function()
    while true do
        local sleep = 500
        local ped = PlayerPedId()
        if not working and not IsPedInAnyVehicle(ped, false) and not IsEntityDead(ped) then
            local where, bar = nearGym()
            if where and not otherPrompt() and not InteractBusy() and not GMC.isMenuOpen() and not IsPauseMenuActive() then
                sleep = 0
                showing = true
                GMC.prompt(('[E] Work out (strength %d/%d)'):format(strength, G.max))
                if IsControlJustReleased(0, KEY) then
                    GMC.prompt(nil)
                    local choices = {}
                    for _, ex in ipairs(G.exercises) do
                        if not ex.needBar or bar then choices[#choices + 1] = { label = ex.label, value = ex } end
                    end
                    CreateThread(function()
                        working = true
                        local ex = GMC.choose(where, choices, ('Each %ds set makes you stronger. Keep going set after set; B stops.'):format(G.setSeconds))
                        if ex then workout(ex) else working = false end
                    end)
                    Wait(300)
                end
            elseif showing then
                GMC.prompt(nil)
                showing = false
            end
        end
        Wait(sleep)
    end
end)

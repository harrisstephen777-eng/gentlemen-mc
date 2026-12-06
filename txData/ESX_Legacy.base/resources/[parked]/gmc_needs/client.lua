-- gmc_needs (2026-12-06, user: "The game should tell me when I need to eat and sleep. If I
-- don't sleep then I pass out and wake up in the doctor's bed with the nurse. If I'm wanted
-- by the police for any reason then the hospital releases me straight to the police").
--  * Food: 100 = full. Empty in about an hour of play. Eat or drink anything (ox_inventory
--    food from 24/7 stores etc. sends esx_status:add). Starving slowly hurts.
--  * Rest: 100 = slept. Empty in about 50 min awake (~25 game hours). Sleep in your bed
--    (a home, phone > Places). At 0 you pass out -> hospital bed (gmc_law PassOut), and if
--    you're wanted the cop by your bed takes you in.
--  * Both are saved on this PC (resource KVP) and shown as two small bars bottom-left.
local FOOD_EMPTY_S, REST_EMPTY_S = 3600, 3000
local food = GetResourceKvpFloat('food') if food == 0.0 and GetResourceKvpInt('set') == 0 then food = 85.0 end
local rest = GetResourceKvpFloat('rest') if rest == 0.0 and GetResourceKvpInt('set') == 0 then rest = 90.0 end
SetResourceKvpInt('set', 1)
local warned = { food = 100, rest = 100 }
local passing = false

local function save() SetResourceKvpFloat('food', food) SetResourceKvpFloat('rest', rest) end
local function clamp(v) return math.max(0.0, math.min(100.0, v)) end
local function paused()
    if IsEntityDead(PlayerPedId()) or IsScreenFadedOut() then return true end
    if GetResourceState('gmc_law') == 'started' then
        local ok, j = pcall(function() return exports.gmc_law:InJail() end)
        if ok and j then return 'jail' end -- three meals and a bunk: inside, the state feeds you
    end
    return false
end

-- ox_inventory (ESX bridge) food & drink
AddEventHandler('esx_status:add', function(name, value)
    if name == 'hunger' then food = clamp(food + (value or 0) / 10000)
    elseif name == 'thirst' then food = clamp(food + (value or 0) / 20000) end
    if food > 35 then warned.food = 100 end
    save()
end)
-- other scripts: a meal, a drink, a nap
AddEventHandler('gmc_needs:ate', function(n) food = clamp(food + (n or 40)) warned.food = 100 save() end)
AddEventHandler('gmc_needs:slept', function() rest = 100.0 warned.rest = 100 save() ClearTimecycleModifier() end)
exports('Get', function() return { food = food, rest = rest } end)

local function tell(kind, level)
    if kind == 'food' then
        if level <= 0 then GMC.notify('Starving', 'You\'re starving and getting weaker. Eat something now - a 24/7 or any food you carry.', 'error', 12000)
        elseif level <= 12 then GMC.notify('Starving', 'Your stomach is eating itself. Get food soon or you start losing health.', 'error', 10000)
        else GMC.notify('Hungry', 'You\'re getting hungry. Grab something to eat - 24/7 stores sell burgers and drinks.', 'warning', 9000) end
    else
        if level <= 8 then GMC.notify('Exhausted', 'You can barely keep your eyes open. Sleep NOW or you\'ll pass out wherever you are.', 'error', 12000)
        elseif level <= 15 then GMC.notify('Exhausted', 'You\'re running on fumes. Get to a bed (a home - phone > Places) and sleep.', 'error', 10000)
        else GMC.notify('Tired', 'You\'re getting tired. Get some sleep in a bed soon (a home - phone > Places).', 'warning', 9000) end
    end
end

CreateThread(function()
    local tick = 0
    while true do
        Wait(5000)
        tick = tick + 1
        local p = paused()
        if p == 'jail' then
            food = clamp(food + 0.5) rest = clamp(rest + 0.4) -- meals and a bunk
        elseif not p and not passing then
            food = clamp(food - 100.0 * 5 / FOOD_EMPTY_S)
            rest = clamp(rest - 100.0 * 5 / REST_EMPTY_S)
            for _, k in ipairs({ 'food', 'rest' }) do
                local v = k == 'food' and food or rest
                for _, at in ipairs({ 30, 15, 8, 0 }) do
                    if v <= at and warned[k] > at then warned[k] = at tell(k, v) break end
                end
            end
            local me = PlayerPedId()
            if food <= 0 and tick % 3 == 0 then SetEntityHealth(me, math.max(102, GetEntityHealth(me) - 4)) end
            if rest <= 15 then SetTimecycleModifier('drug_flying_base') SetTimecycleModifierStrength((15 - rest) / 25) end
            if rest <= 0 and not IsPedInAnyVehicle(me, false) then
                passing = true
                GMC.notify('Exhausted', 'Your legs give out...', 'error', 5000)
                SetPedToRagdoll(me, 6000, 6000, 0, false, false, false)
                Wait(4000)
                ClearTimecycleModifier()
                rest = 60.0 warned.rest = 100
                save()
                if GetResourceState('gmc_law') == 'started' then exports.gmc_law:PassOut() end
                passing = false
            elseif rest <= 0 and IsPedInAnyVehicle(me, false) and tick % 4 == 0 then
                GMC.notify('Exhausted', 'You\'re nodding off at the wheel. Pull over and get out - you\'re about to pass out.', 'error', 6000)
            end
        end
        if tick % 6 == 0 then save() end
    end
end)

-- two thin bars bottom-left above the map: food (orange) and rest (blue); only when low-ish
CreateThread(function()
    while true do
        if (food < 50 or rest < 50) and not IsPauseMenuActive() and not IsEntityDead(PlayerPedId()) then
            local x, y, w, h = 0.0155, 0.775, 0.07, 0.008
            DrawRect(x + w / 2, y, w, h, 0, 0, 0, 150)
            DrawRect(x + (w * food / 100) / 2, y, w * food / 100, h, 230, 140, 40, 220)
            DrawRect(x + w / 2, y + 0.013, w, h, 0, 0, 0, 150)
            DrawRect(x + (w * rest / 100) / 2, y + 0.013, w * rest / 100, h, 70, 150, 230, 220)
            SetTextFont(4) SetTextScale(0.0, 0.28) SetTextOutline()
            BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName('FOOD') EndTextCommandDisplayText(x + w + 0.003, y - 0.009)
            SetTextFont(4) SetTextScale(0.0, 0.28) SetTextOutline()
            BeginTextCommandDisplayText('STRING') AddTextComponentSubstringPlayerName('SLEEP') EndTextCommandDisplayText(x + w + 0.003, y + 0.004)
            Wait(0)
        else
            Wait(1000)
        end
    end
end)

RegisterCommand('needs', function()
    GMC.notify('How you\'re doing', ('Food %d%%  -  Sleep %d%%'):format(math.floor(food), math.floor(rest)), 'inform', 6000)
end, false)

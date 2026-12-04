-- Tattoos: bought at the Patch Maker, saved on the server, re-applied whenever
-- your character (re)loads. Open with exports.gmc_tattoo:OpenShop().
local owned = {}          -- { {collection, overlay} }
local lastPed, lastModel = 0, 0

local function sex()
    return GetEntityModel(PlayerPedId()) == `mp_f_freemode_01` and 'F' or 'M'
end

local function applyAll(extra)
    local ped = PlayerPedId()
    ClearPedDecorations(ped)
    for _, t in ipairs(owned) do
        AddPedDecorationFromHashes(ped, joaat(t.collection), joaat(t.overlay))
    end
    if extra then AddPedDecorationFromHashes(ped, joaat(extra.collection), joaat(extra.overlay)) end
end

local function reload()
    owned = lib.callback.await('gmc_tattoo:mine', false) or {}
    applyAll()
end

RegisterNetEvent('esx:playerLoaded', function() SetTimeout(5000, function() CreateThread(reload) end) end)
CreateThread(function() Wait(8000) reload() end)

-- Changing character model (skin menu, respawn) wipes tattoos: put them back.
CreateThread(function()
    while true do
        Wait(3000)
        local ped = PlayerPedId()
        local model = GetEntityModel(ped)
        if ped ~= lastPed or model ~= lastModel then
            lastPed, lastModel = ped, model
            if #owned > 0 then applyAll() end
        end
    end
end)

-- Only show designs this game build actually has (if the game can tell us).
local function available()
    local list = TattooList(sex())
    local character = sex() == 'F' and 4 or 3
    local kept, anyValid = {}, false
    for _, t in ipairs(list) do
        local ok, idx = pcall(Citizen.InvokeNative, 0x10144267DD22866C, joaat(t.overlay), 0, character, Citizen.ResultAsInteger())
        if ok and idx and idx >= 0 then
            kept[#kept + 1] = t
            anyValid = true
        end
    end
    if not anyValid then return list end -- the check isn't supported: show everything
    return kept
end

local function hasIt(t)
    for _, o in ipairs(owned) do
        if o.collection == t.collection and o.overlay == t.overlay then return true end
    end
    return false
end

local function drawLine(text, y, scale)
    SetTextFont(4)
    SetTextScale(scale, scale)
    SetTextColour(255, 255, 255, 255)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.5, y)
end

local function browse()
    local list = available()
    if #list == 0 then GMC.notify('Patch Maker', 'Out of ink today.', 'error') return end
    local ped = PlayerPedId()
    -- shirt off so you can see the work (men's character only; women's keeps her top)
    local saved = {}
    if sex() == 'M' then
        for _, c in ipairs({ 3, 8, 11 }) do saved[c] = { GetPedDrawableVariation(ped, c), GetPedTextureVariation(ped, c) } end
        SetPedComponentVariation(ped, 3, 15, 0, 2)
        SetPedComponentVariation(ped, 8, 15, 0, 2)
        SetPedComponentVariation(ped, 11, 15, 0, 2)
    end
    local i = 1
    local keys = { 172, 173, 174, 175, 176, 177, 205, 206, 27, 37, 44, 51, 24, 25, 140, 141, 142, 143 }
    Wait(200)
    applyAll(list[i])
    while true do
        for _, k in ipairs(keys) do DisableControlAction(0, k, true) end
        local t = list[i]
        DrawRect(0.5, 0.86, 0.5, 0.1, 0, 0, 0, 190)
        drawLine(('%s tattoo  %d / %d  -  %s'):format(t.set, i, #list, hasIt(t) and 'YOU HAVE THIS' or ('$' .. Config.Price)), 0.818, 0.5)
        drawLine('D-pad Left/Right: next   LB/RB: jump 10   A: get this one   B: done', 0.856, 0.36)
        local moved = false
        if IsDisabledControlJustPressed(0, 175) then i = i % #list + 1 moved = true
        elseif IsDisabledControlJustPressed(0, 174) then i = (i - 2) % #list + 1 moved = true
        elseif IsDisabledControlJustPressed(0, 206) then i = (i + 9) % #list + 1 moved = true
        elseif IsDisabledControlJustPressed(0, 205) then i = (i - 11) % #list + 1 moved = true
        elseif IsDisabledControlJustPressed(0, 176) then
            if hasIt(t) then
                GMC.notify('Patch Maker', 'You already wear that one.', 'inform')
            else
                local ok, msg = lib.callback.await('gmc_tattoo:buy', false, t.collection, t.overlay)
                if ok then
                    owned[#owned + 1] = { collection = t.collection, overlay = t.overlay }
                    PlaySoundFrontend(-1, 'PURCHASE', 'HUD_LIQUOR_STORE_SOUNDSET', true)
                    GMC.notify('Patch Maker', ('Done. That\'ll be $%d. Wear it proud.'):format(Config.Price), 'success')
                else
                    GMC.notify('Patch Maker', msg or 'Not now.', 'error')
                end
            end
        elseif IsDisabledControlJustPressed(0, 177) then
            break
        end
        if moved then applyAll(list[i]) end
        Wait(0)
    end
    applyAll()
    for c, v in pairs(saved) do SetPedComponentVariation(ped, c, v[1], v[2], 2) end
end

local function removeAll()
    local a = lib.alertDialog({
        header = 'Laser removal',
        content = ('Take off ALL your tattoos for $%d? This can\'t be undone.'):format(Config.RemovePrice),
        centered = true, cancel = true, labels = { confirm = 'Burn them off', cancel = 'Keep them' },
    })
    if a ~= 'confirm' then return end
    local ok, msg = lib.callback.await('gmc_tattoo:removeAll', false)
    if ok then
        owned = {}
        applyAll()
        GMC.notify('Patch Maker', 'Clean skin. Hope it was worth it.', 'success')
    else
        GMC.notify('Patch Maker', msg or 'Not now.', 'error')
    end
end

exports('OpenShop', function()
    reload()
    local c = GMC.choose('Patch Maker - Tattoos', {
        { label = ('Browse tattoos ($%d each)'):format(Config.Price), value = 'browse', description = ('You have %d. Flip through designs and see them on you before you pay.'):format(#owned) },
        { label = ('Laser off all my tattoos ($%d)'):format(Config.RemovePrice), value = 'remove' },
        { label = 'Never mind', value = 'bye' },
    })
    if c == 'browse' then browse() elseif c == 'remove' then removeAll() end
end)

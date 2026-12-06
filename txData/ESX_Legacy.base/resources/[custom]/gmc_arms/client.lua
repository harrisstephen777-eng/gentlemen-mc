-- gmc_arms (2026-12-06, user: "I should be able to go to Ammu-Nation and buy everything like
-- in GTA 6"). Walk up to the counter, press A: guns by category, ammo for what you carry,
-- body armor. Cash first, then the bank.
local function atStore()
    local p = GetEntityCoords(PlayerPedId())
    for _, s in ipairs(Config.Stores) do if #(p - s) < Config.Range then return true end end
    return false
end
local function labelOf(name)
    local ok, it = pcall(function() return exports.ox_inventory:Items(name) end)
    return ok and it and it.label or name:gsub('WEAPON_', ''):lower()
end
local function owned(name)
    local ok, n = pcall(function() return exports.ox_inventory:Search('count', name) end)
    return ok and (n or 0) > 0
end

local function buyGun(cat)
    while true do
        local rows = {}
        for _, it in ipairs(cat.items) do
            local have = owned(it[1])
            rows[#rows + 1] = { label = ('%s  -  $%d%s'):format(labelOf(it[1]), it[2], have and '  (owned)' or ''), value = it,
                description = it[3] and ('Comes with %d rounds.'):format(it[4]) or nil }
        end
        local it = GMC.choose(cat.cat, rows, 'A to buy, B to go back.')
        if not it then return end
        local ok, msg = lib.callback.await('gmc_arms:buy', false, 'gun', it[1])
        if ok then
            PlaySoundFrontend(-1, 'WEAPON_PURCHASE', 'HUD_AMMO_SHOP_SOUNDSET', true)
            GMC.notify('Ammu-Nation', ('%s - $%d. It\'s in your pockets.'):format(labelOf(it[1]), msg), 'success')
        else GMC.notify('Ammu-Nation', msg, 'error') end
    end
end

local function buyAmmo()
    while true do
        local rows = {}
        for _, a in ipairs(Config.Ammo) do
            local mine = false
            local ok, inv = pcall(function() return exports.ox_inventory:GetPlayerItems() end)
            for _, it in pairs(ok and inv or {}) do
                if type(it) == 'table' and it.name and it.name:sub(1, 7) == 'WEAPON_' then
                    local okI, def = pcall(function() return exports.ox_inventory:Items(it.name) end)
                    if okI and def and def.ammoname == a[1] then mine = true end
                end
            end
            rows[#rows + 1] = { label = ('%s%s  -  %d for $%d'):format(mine and '* ' or '', a[2], a[3], a[4]), value = a,
                description = mine and 'Fits a gun you carry.' or nil }
        end
        local a = GMC.choose('Ammo', rows, '* = fits a gun you carry')
        if not a then return end
        local n = GMC.choose(a[2], { { label = ('1 box (%d) - $%d'):format(a[3], a[4]), value = 1 }, { label = ('5 boxes (%d) - $%d'):format(a[3] * 5, a[4] * 5), value = 5 },
            { label = ('10 boxes (%d) - $%d'):format(a[3] * 10, a[4] * 10), value = 10 } })
        if n then
            local ok, price, count = lib.callback.await('gmc_arms:buy', false, 'ammo', a[1], n)
            if ok then
                PlaySoundFrontend(-1, 'WEAPON_AMMO_PURCHASE', 'HUD_AMMO_SHOP_SOUNDSET', true)
                GMC.notify('Ammu-Nation', ('%d rounds of %s - $%d.'):format(count, a[2], price), 'success')
            else GMC.notify('Ammu-Nation', price, 'error') end
        end
    end
end

local function buyArmor()
    local rows = {}
    for i, a in ipairs(Config.Armor) do rows[#rows + 1] = { label = ('%s  -  $%d'):format(a.label, a.price), value = i } end
    local i = GMC.choose('Body armor', rows, 'You put it on right here.')
    if not i then return end
    local ok, price, amount = lib.callback.await('gmc_arms:buy', false, 'armor', i)
    if ok then
        local me = PlayerPedId()
        SetPedArmour(me, math.max(GetPedArmour(me), amount))
        GMC.notify('Ammu-Nation', ('Vest on. $%d.'):format(price), 'success')
    else GMC.notify('Ammu-Nation', price, 'error') end
end

local function shop()
    if GetPlayerWantedLevel(PlayerId()) > 0 then GMC.notify('Ammu-Nation', '"Not with the cops on you. Get out of here."', 'error') return end
    while true do
        local rows = {}
        for _, c in ipairs(Config.Catalog) do rows[#rows + 1] = { label = c.cat, value = c } end
        rows[#rows + 1] = { label = 'Ammo', value = 'ammo' }
        rows[#rows + 1] = { label = 'Body armor', value = 'armor' }
        local v = GMC.choose('Ammu-Nation', rows, 'Pick a section. Cash first, then your bank.')
        if not v then return end
        if v == 'ammo' then buyAmmo() elseif v == 'armor' then buyArmor() else buyGun(v) end
    end
end

AddEventHandler('gmc_basics:interact', function()
    if GMC.isMenuOpen() or not atStore() or IsPedInAnyVehicle(PlayerPedId(), false) then return end
    CreateThread(shop)
end)

CreateThread(function()
    for _, s in ipairs(Config.Stores) do GMC.blip(s, 110, 69, 'Ammu-Nation') end
    while true do
        local sleep = 1000
        if atStore() and not GMC.isMenuOpen() and not IsPedInAnyVehicle(PlayerPedId(), false) then
            sleep = 0
            BeginTextCommandDisplayHelp('STRING')
            AddTextComponentSubstringPlayerName('Ammu-Nation. Press ~b~X~s~ / ~b~E~s~ to shop.')
            EndTextCommandDisplayHelp(0, false, false, -1)
        end
        Wait(sleep)
    end
end)

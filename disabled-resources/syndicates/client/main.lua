local capturing = false

local function createTurfBlips()
    for i = 1, #Config.Syndicates do
        local syndicate = Config.Syndicates[i]
        local turf = syndicate.turf

        local radiusBlip = AddBlipForRadius(turf.coords.x, turf.coords.y, turf.coords.z, turf.radius)
        SetBlipColour(radiusBlip, turf.blipColor)
        SetBlipAlpha(radiusBlip, 128)
        SetBlipDisplay(radiusBlip, 4) -- show on both minimap and the full pause-menu map

        local marker = AddBlipForCoord(turf.coords.x, turf.coords.y, turf.coords.z)
        SetBlipSprite(marker, 84)
        SetBlipColour(marker, turf.blipColor)
        SetBlipDisplay(marker, 4)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentString(syndicate.label .. ' Turf')
        EndTextCommandSetBlipName(marker)

        local hq = syndicate.hq
        local hqBlip = AddBlipForCoord(hq.coords.x, hq.coords.y, hq.coords.z)
        SetBlipSprite(hqBlip, 475) -- briefcase
        SetBlipColour(hqBlip, turf.blipColor)
        SetBlipDisplay(hqBlip, 4)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentString(syndicate.label .. ' HQ')
        EndTextCommandSetBlipName(hqBlip)
    end
end

CreateThread(createTurfBlips)

-- TEMP: on-screen coordinate readout so real HQ/turf spots can be reported
-- back without needing chat/console at all - just read it off your own
-- screen. Remove once the placeholder coords in config.lua are corrected.
CreateThread(function()
    while true do
        Wait(0)
        local coords = GetEntityCoords(PlayerPedId())
        SetTextFont(4)
        SetTextScale(0.35, 0.35)
        SetTextColour(255, 255, 255, 215)
        SetTextOutline()
        SetTextEntry("STRING")
        AddTextComponentString(('Your coords: %.1f, %.1f, %.1f'):format(coords.x, coords.y, coords.z))
        DrawText(0.5, 0.02)
    end
end)

-- Horizontal distance + a separate, generous vertical tolerance rather than
-- plain 3D distance - a placeholder coordinate being a few meters off in
-- height (stairs, a boardwalk, a slope) would otherwise make a small-radius
-- zone like the HQ (2.5m) permanently unreachable even while standing right
-- on top of it, which is exactly what happened here.
local function isNearPoint(coords, point)
    local dx = coords.x - point.coords.x
    local dy = coords.y - point.coords.y
    local dz = coords.z - point.coords.z
    return (dx * dx + dy * dy) <= (point.radius * point.radius) and math.abs(dz) <= 8.0
end

local function findNearbySyndicateByPoint(field)
    local coords = GetEntityCoords(PlayerPedId())
    for i = 1, #Config.Syndicates do
        local syndicate = Config.Syndicates[i]
        local point = syndicate[field]
        if isNearPoint(coords, point) then
            return syndicate
        end
    end
    return nil
end

-- HQ is checked before turf on purpose. The two zones aren't guaranteed to
-- be spatially separate (these are still unverified placeholder
-- coordinates), so if a player is standing somewhere both zones cover,
-- exactly one interaction should ever fire - never both racing off the same
-- E-press. HQ wins ties since it's the smaller, more specific zone.
local ESX = exports['es_extended']:getSharedObject()

-- Only syndicate members get the HQ / capture-turf prompts (GMC 2026-12-03:
-- they used to show for everyone, including story players with no gang).
local function inASyndicate()
    local job = ESX.PlayerData and ESX.PlayerData.job and ESX.PlayerData.job.name
    if not job then return false end
    for i = 1, #Config.Syndicates do
        if Config.Syndicates[i].name == job then return true end
    end
    return false
end

local function getNearbyInteraction()
    if not inASyndicate() then
        return nil, nil
    end

    local hqSyndicate = findNearbySyndicateByPoint('hq')
    if hqSyndicate then
        return 'hq', hqSyndicate
    end

    local turfSyndicate = findNearbySyndicateByPoint('turf')
    if turfSyndicate then
        return 'turf', turfSyndicate
    end

    return nil, nil
end

CreateThread(function()
    local shownPrompt = nil
    while true do
        Wait(500)
        local kind = getNearbyInteraction()

        if kind ~= shownPrompt then
            shownPrompt = kind
            if kind == 'hq' then
                lib.showTextUI('[E] Syndicate Management', { position = 'left' })
            elseif kind == 'turf' then
                lib.showTextUI('[E] Capture this turf for your syndicate', { position = 'left' })
            else
                lib.hideTextUI()
            end
        end
    end
end)

-- Recruited NPCs. Client-owned and client-spawned (not synced through a DB
-- table) - see the comment on Config.NpcTypes in config.lua for why. Cleaned
-- up on resource stop so a restart doesn't leave orphaned peds behind.
local recruitedPeds = { follower = {}, guard = {}, flavor = {} }

local function loadModel(model)
    RequestModel(model)
    local waited = 0
    while not HasModelLoaded(model) and waited < 5000 do
        Wait(10)
        waited = waited + 10
    end
    return HasModelLoaded(model)
end

local function spawnFollower()
    local model = Config.NpcTypes.follower.model
    if not loadModel(model) then return end

    local playerPed = PlayerPedId()
    local coords = GetOffsetFromEntityInWorldCoords(playerPed, 1.0, 1.0, 0.0)
    local ped = CreatePed(4, model, coords.x, coords.y, coords.z, GetEntityHeading(playerPed), true, true)
    SetModelAsNoLongerNeeded(model)

    GiveWeaponToPed(ped, `WEAPON_PISTOL`, 250, false, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedAsGroupMember(ped, GetPlayerGroup(PlayerId()))

    table.insert(recruitedPeds.follower, ped)
end

local function spawnGuard(turf)
    local model = Config.NpcTypes.guard.model
    if not loadModel(model) then return end

    local ped = CreatePed(4, model, turf.coords.x, turf.coords.y, turf.coords.z - 1.0, 0.0, true, true)
    SetModelAsNoLongerNeeded(model)

    GiveWeaponToPed(ped, `WEAPON_PISTOL`, 250, false, true)
    SetPedFleeAttributes(ped, 0, false)
    SetBlockingOfNonTemporaryEvents(ped, false)
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_GUARD_STAND', 0, true)

    table.insert(recruitedPeds.guard, ped)
end

local function spawnFlavor(turf)
    local model = Config.NpcTypes.flavor.model
    if not loadModel(model) then return end

    local offsetX = (math.random(-100, 100) / 100.0) * 10.0
    local offsetY = (math.random(-100, 100) / 100.0) * 10.0
    local ped = CreatePed(4, model, turf.coords.x + offsetX, turf.coords.y + offsetY, turf.coords.z - 1.0, 0.0, true, true)
    SetModelAsNoLongerNeeded(model)

    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)

    table.insert(recruitedPeds.flavor, ped)
end

local npcSpawners = {
    follower = function(turf) spawnFollower() end,
    guard = spawnGuard,
    flavor = spawnFlavor,
}

AddEventHandler('onResourceStop', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end

    for _, list in pairs(recruitedPeds) do
        for _, ped in ipairs(list) do
            if DoesEntityExist(ped) then
                DeletePed(ped)
            end
        end
    end
end)

RegisterNetEvent('syndicates:captureInterrupted', function()
    if capturing then
        lib.cancelProgress()
        lib.notify({ description = 'Capture cancelled - you left the turf zone or lost syndicate membership.', type = 'error' })
    end
end)

local function tryStartCapture(syndicate)
    -- Server decides eligibility (job membership, actual position,
    -- current owner) - this only asks it to start a session, same
    -- rule this whole project has followed since cartel_laundering.
    local started = lib.callback.await('syndicates:startCapture', false, syndicate.turf.id)

    if started then
        capturing = true
        lib.hideTextUI()

        local completed = lib.progressBar({
            duration = Config.CaptureMs,
            label = ('Capturing turf for %s...'):format(syndicate.label),
            canCancel = true,
            disable = { move = false, combat = true, mouse = false },
        })

        TriggerServerEvent('syndicates:finishCapture', completed)
        capturing = false
    end
end

-- Boss menu - deliberately built on ox_lib's NUI-only context menu, not
-- esx_menu_default. Every documented freeze tonight traced back to
-- esx_menu_default's companion native camera (esx_skin's Camera:Create/
-- PositionLoop); ox_lib's menu has no native camera involved at all.
local function openMembersMenu(data)
    local options = {}

    for _, member in ipairs(data.members) do
        local name = ('%s %s'):format(member.firstname or '?', member.lastname or '?')
        local menuId = 'syndicate_member_' .. member.identifier

        options[#options + 1] = {
            title = name,
            description = ('Grade: %s'):format(member.job_grade),
            menu = menuId,
        }

        local memberOptions = {}
        for grade, gdata in pairs(data.grades) do
            memberOptions[#memberOptions + 1] = {
                title = ('Set grade: %s'):format(gdata.label),
                onSelect = function()
                    local ok = lib.callback.await('syndicates:setMemberGrade', false, member.identifier, grade)
                    lib.notify({ description = ok and 'Grade updated.' or 'Failed to update grade.', type = ok and 'success' or 'error' })
                end,
            }
        end
        memberOptions[#memberOptions + 1] = {
            title = 'Kick from syndicate',
            onSelect = function()
                local ok = lib.callback.await('syndicates:kickMember', false, member.identifier)
                lib.notify({ description = ok and 'Member kicked.' or 'Failed to kick member.', type = ok and 'success' or 'error' })
            end,
        }

        lib.registerContext({
            id = menuId,
            title = name,
            menu = 'syndicate_boss_members',
            options = memberOptions,
        })
    end

    lib.registerContext({
        id = 'syndicate_boss_members',
        title = 'Members',
        menu = 'syndicate_menu',
        options = options,
    })

    lib.showContext('syndicate_boss_members')
end

local function openRecruitMenu(data, syndicate)
    local options = {}

    for npcType, typeConfig in pairs(data.npcTypes) do
        local current = data.npcCounts[npcType] or 0
        options[#options + 1] = {
            title = ('Recruit %s - $%d'):format(typeConfig.label, typeConfig.cost),
            description = ('%d / %d recruited - %s'):format(current, typeConfig.max,
                npcType == 'follower' and 'follows you, fights with you' or
                npcType == 'guard' and 'stationed at the turf' or 'ambient, near the turf'),
            disabled = current >= typeConfig.max,
            onSelect = function()
                local result = lib.callback.await('syndicates:recruitNpc', false, npcType)
                if result then
                    lib.notify({ description = ('%s recruited.'):format(result.label), type = 'success' })
                    local spawner = npcSpawners[npcType]
                    if spawner then spawner(result.turf) end
                end
            end,
        }
    end

    lib.registerContext({
        id = 'syndicate_recruit',
        title = 'Recruit NPCs',
        menu = 'syndicate_menu',
        options = options,
    })

    lib.showContext('syndicate_recruit')
end

local function openSyndicateMenu(data, syndicate)
    local options = {}

    if data.isBoss then
        options[#options + 1] = {
            title = 'Members',
            description = ('%d member(s)'):format(#data.members),
            onSelect = function()
                openMembersMenu(data)
            end,
        }
        options[#options + 1] = {
            title = ('Syndicate balance: $%d'):format(data.balance),
            description = 'Withdraw funds to your personal bank account',
            onSelect = function()
                local input = lib.inputDialog('Withdraw funds', {
                    { type = 'number', label = 'Amount', min = 1, max = data.balance },
                })
                if not input or not input[1] then return end

                local ok = lib.callback.await('syndicates:withdraw', false, input[1])
                lib.notify({ description = ok and 'Withdrawal successful.' or 'Withdrawal failed.', type = ok and 'success' or 'error' })
            end,
        }
    else
        options[#options + 1] = {
            title = ('Syndicate balance: $%d'):format(data.balance),
            description = 'Only the boss can withdraw funds',
        }
    end

    options[#options + 1] = {
        title = 'Recruit NPCs',
        description = 'Spend syndicate funds on backup, guards, or ambient crew',
        onSelect = function()
            openRecruitMenu(data, syndicate)
        end,
    }

    options[#options + 1] = {
        title = 'Turf status',
        description = data.turfOwned and 'Your syndicate controls its turf' or 'Your syndicate does not control its turf',
    }

    lib.registerContext({
        id = 'syndicate_menu',
        title = data.syndicateLabel,
        options = options,
    })

    lib.showContext('syndicate_menu')
end

-- No chat command here on purpose - typing /syndicate is unusable on a
-- controller. Same proximity + E-press pattern as the turf capture and
-- cartel_laundering's NPC, which is confirmed to work on both keyboard and
-- controller since it's just polling the native INPUT_CONTEXT control, not
-- reading chat input.
local function tryInteractHq(syndicate)
    local result = lib.callback.await('syndicates:interactHq', false, syndicate.name)

    if result.action == 'menu' then
        openSyndicateMenu(result.data, syndicate)
    elseif result.action == 'joined_as_boss' then
        lib.notify({ description = ('You founded %s and are its boss.'):format(result.label), type = 'success' })
    elseif result.action == 'joined' then
        lib.notify({ description = ('You joined %s.'):format(result.label), type = 'success' })
    elseif result.action == 'already_in_other' then
        lib.notify({ description = 'You are already in a syndicate.', type = 'error' })
    end
end

CreateThread(function()
    while true do
        Wait(0)
        if not capturing and IsControlJustReleased(0, 38) then -- 38 = INPUT_CONTEXT (E)
            local kind, syndicate = getNearbyInteraction()

            if kind == 'hq' then
                tryInteractHq(syndicate)
            elseif kind == 'turf' then
                tryStartCapture(syndicate)
            end
        end
    end
end)

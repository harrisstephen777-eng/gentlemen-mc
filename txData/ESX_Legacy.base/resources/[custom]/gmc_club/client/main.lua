-- Read-only copy of this player's club standing, pushed by the server.
local me = false
local clubhouse = nil
local blip = nil

local function notify(text, kind)
    lib.notify({ title = Config.ClubName, description = text, type = kind or 'inform' })
end

local function refreshBlip()
    if blip then
        RemoveBlip(blip)
        blip = nil
    end
    if me and clubhouse then
        blip = AddBlipForCoord(clubhouse.x, clubhouse.y, clubhouse.z)
        SetBlipSprite(blip, Config.Blip.sprite)
        SetBlipColour(blip, Config.Blip.colour)
        SetBlipScale(blip, Config.Blip.scale)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(Config.ClubName .. ' Clubhouse')
        EndTextCommandSetBlipName(blip)
    end
end

RegisterNetEvent('gmc_club:update', function(view, house)
    me = view
    clubhouse = house
    refreshBlip()
end)

RegisterNetEvent('gmc_club:clubhouse', function(house)
    clubhouse = house
    refreshBlip()
end)

RegisterNetEvent('esx:playerLoaded', function()
    TriggerServerEvent('gmc_club:requestSync')
end)

CreateThread(function()
    Wait(1500) -- covers a resource restart while already in game
    TriggerServerEvent('gmc_club:requestSync')
end)

local openRoster

local function manageMember(member, actorRank)
    local options = {}
    if member.rank + 1 < actorRank then
        options[#options + 1] = {
            title = 'Promote to ' .. Config.Ranks[member.rank + 1].label,
            icon = 'arrow-up',
            onSelect = function()
                local ok, msg = lib.callback.await('gmc_club:setRank', false, member.identifier, member.rank + 1)
                notify(msg, ok and 'success' or 'error')
                openRoster()
            end,
        }
    end
    if member.rank > 0 then
        options[#options + 1] = {
            title = 'Demote to ' .. Config.Ranks[member.rank - 1].label,
            icon = 'arrow-down',
            onSelect = function()
                local ok, msg = lib.callback.await('gmc_club:setRank', false, member.identifier, member.rank - 1)
                notify(msg, ok and 'success' or 'error')
                openRoster()
            end,
        }
    end
    options[#options + 1] = {
        title = 'Remove from the club',
        icon = 'user-xmark',
        onSelect = function()
            local answer = lib.alertDialog({
                header = 'Remove ' .. member.name .. '?',
                content = 'They lose their rank and rep.',
                centered = true,
                cancel = true,
            })
            if answer == 'confirm' then
                local ok, msg = lib.callback.await('gmc_club:setRank', false, member.identifier, -1)
                notify(msg, ok and 'success' or 'error')
            end
            openRoster()
        end,
    }
    lib.registerContext({ id = 'gmc_manage', title = member.name, menu = 'gmc_roster', options = options })
    lib.showContext('gmc_manage')
end

openRoster = function()
    local data = lib.callback.await('gmc_club:getRoster', false)
    if not data then return notify('You are not with the club.', 'error') end
    local options = {}
    for _, member in ipairs(data.list) do
        local canManage = data.actorRank >= Config.Permissions.manage and member.rank < data.actorRank
        options[#options + 1] = {
            title = member.name,
            description = ('%s  ·  %d rep'):format(member.rankLabel, member.rep),
            icon = member.rank >= Config.PatchedRank and 'shield' or 'user',
            arrow = canManage,
            onSelect = canManage and function() manageMember(member, data.actorRank) end or nil,
        }
    end
    lib.registerContext({ id = 'gmc_roster', title = Config.ClubName .. ' Roster', menu = 'gmc_main', options = options })
    lib.showContext('gmc_roster')
end

local function inviteNearest()
    local playerId = lib.getClosestPlayer(GetEntityCoords(cache.ped), 3.0, false)
    if not playerId then return notify('Stand next to the person you want to bring in.', 'error') end
    local ok, msg = lib.callback.await('gmc_club:invite', false, GetPlayerServerId(playerId))
    notify(msg, ok and 'success' or 'error')
end

local function nearClubhouse()
    return clubhouse and #(GetEntityCoords(cache.ped) - vector3(clubhouse.x, clubhouse.y, clubhouse.z)) <= Config.ClubhouseRadius
end

local function openClubMenu()
    if not me then return notify('You are not with the club.', 'error') end
    local options = {
        {
            title = me.rankLabel,
            description = ('%d rep%s'):format(me.rep,
                me.rank < Config.PatchedRank and (' · patch at %d'):format(Config.PatchRepRequired) or ''),
            icon = me.rank >= Config.PatchedRank and 'shield' or 'user',
            readOnly = true,
        },
        { title = 'Roster', icon = 'users', arrow = true, onSelect = openRoster },
    }
    if me.rank >= Config.Permissions.invite then
        options[#options + 1] = { title = 'Bring in the nearest person', description = 'Makes them a hang-around', icon = 'user-plus', onSelect = inviteNearest }
    end
    if nearClubhouse() then
        options[#options + 1] = {
            title = 'Club stash',
            description = (me.rank < Config.StashMinRank) and 'Patched members only' or 'Shared club storage',
            icon = 'box-archive',
            disabled = me.rank < Config.StashMinRank,
            onSelect = function() exports.ox_inventory:openInventory('stash', Config.Stash.id) end,
        }
    elseif not clubhouse then
        options[#options + 1] = { title = 'No clubhouse yet', description = 'An admin sets it with /gmcsetclubhouse', icon = 'house', readOnly = true }
    end
    lib.registerContext({ id = 'gmc_main', title = Config.ClubName, options = options })
    lib.showContext('gmc_main')
end

RegisterCommand('club', openClubMenu, false)
TriggerEvent('chat:addSuggestion', '/club', 'Open the ' .. Config.ClubName .. ' menu')

-- Clubhouse marker and [E] prompt for members.
CreateThread(function()
    local shown = false
    while true do
        local sleep = 1000
        if me and clubhouse then
            local spot = vector3(clubhouse.x, clubhouse.y, clubhouse.z)
            local dist = #(GetEntityCoords(cache.ped) - spot)
            if dist < 25.0 then
                sleep = 0
                DrawMarker(1, spot.x, spot.y, spot.z - 0.98, 0, 0, 0, 0, 0, 0, 1.2, 1.2, 0.4, 170, 20, 20, 140, false, false, 2, false, nil, nil, false)
                if dist <= Config.ClubhouseRadius then
                    if not shown then
                        lib.showTextUI('[E] Clubhouse', { position = 'left-center' })
                        shown = true
                    end
                    if IsControlJustReleased(0, 51) then openClubMenu() end
                elseif shown then
                    lib.hideTextUI()
                    shown = false
                end
            elseif shown then
                lib.hideTextUI()
                shown = false
            end
        elseif shown then
            lib.hideTextUI()
            shown = false
        end
        Wait(sleep)
    end
end)

-- For the main menu: only show the club menu to members.
exports('IsMember', function() return me ~= nil and me ~= false end)

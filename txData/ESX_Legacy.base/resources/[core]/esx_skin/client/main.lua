Skin = {}
Skin._index = Skin

Skin.firstSpawn = true
Skin.zoomOffset = 0.0
Skin.camOffset = 0.0
Skin.heading = 90.0
Skin.customPI = math.pi / 180.0

function Skin:CalcualteHeading(angle)
    if angle > 360 then
        angle = angle - 360
    elseif angle < 0 then
        angle = angle + 360
    end
    angle = angle * self.customPI
    return angle
end

function Skin:CalcuatePosition(coords)

    local angle = self.heading * self.customPI
    local theta = {
        x = math.cos(angle),
        y = math.sin(angle),
    }

    local pos = {
        x = coords.x + (self.zoomOffset * theta.x),
        y = coords.y + (self.zoomOffset * theta.y),
    }

    local angleToLook = self:CalcualteHeading(self.heading - 140.0)

    local thetaToLook = {
        x = math.cos(angleToLook),
        y = math.sin(angleToLook),
    }

    local posToLook = {
        x = coords.x + (self.zoomOffset * thetaToLook.x),
        y = coords.y + (self.zoomOffset * thetaToLook.y),
    }
    return pos, posToLook
end

AddEventHandler("esx_skin:resetFirstSpawn", function()
    Skin.firstSpawn = true
    ESX.PlayerLoaded = false
end)

AddEventHandler("esx_skin:playerRegistered", function()
    TriggerServerEvent('debug:log', 'skin', 'playerRegistered fired, waiting for ESX.PlayerLoaded')
    CreateThread(function()
        local waited = 0
        while not ESX.PlayerLoaded do
            Wait(100)
            waited = waited + 100
            if waited == 5000 then
                TriggerServerEvent('debug:log', 'skin', 'STILL waiting on ESX.PlayerLoaded after 5s - esx:playerLoaded may never have fired')
            end
        end
        TriggerServerEvent('debug:log', 'skin', ('ESX.PlayerLoaded true after %dms, firstSpawn=%s'):format(waited, tostring(Skin.firstSpawn)))

        if Skin.firstSpawn then
            ESX.TriggerServerCallback("esx_skin:getPlayerSkin", function(skin)
                TriggerServerEvent('debug:log', 'skin', ('getPlayerSkin callback: skin=%s'):format(skin == nil and 'nil' or 'table'))
                if skin == nil then
                    -- Deliberately NOT calling Menu:Saveable() here - see the
                    -- comment on esx_skin:openSaveableMenu below for why
                    -- (native menu is keyboard-only, unusable on a
                    -- controller). esx_multicharacter's LoadSkinCreator
                    -- already runs the same "new character" flow through
                    -- that event for actual character creation - this
                    -- getPlayerSkin path is a fallback for players who
                    -- somehow have no skin row at all, so it just needs a
                    -- safe default, not its own menu trigger.
                    exports["skinchanger"]:LoadSkin({ sex = 0 })
                else
                    exports["skinchanger"]:LoadSkin(skin)
                end
            end)

            Skin.firstSpawn = false
        end
    end)
end)

RegisterNetEvent("esx:playerLoaded", function(_, _, skin)
    ESX.PlayerLoaded = true
    TriggerServerEvent("esx_skin:setWeight", skin)
end)

RegisterNetEvent("esx_skin:openMenu", function(submitCb, cancelCb)
    Menu:Open(submitCb, cancelCb, nil)
end)

RegisterNetEvent("esx_skin:openRestrictedMenu", function(submitCb, cancelCb, restrict)
    Menu:Open(submitCb, cancelCb, restrict)
end)

RegisterNetEvent("esx_skin:openSaveableMenu", function(submitCb, cancelCb)
    -- Menu:Saveable() opens esx_menu_default's NATIVE menu, which is
    -- keyboard-only by design (ESX.RegisterInput binds its controls to
    -- "KEYBOARD" specifically, not "PAD") - confirmed unusable on a
    -- controller. This is the menu esx_multicharacter triggers automatically
    -- for every new character, and it's the only thing standing between
    -- ESX.SpawnPlayer ever being called (multicharacter.lua waits on
    -- self.finishedCreation, which only becomes true from this menu's submit
    -- callback) - so on a controller, new characters could never finish
    -- creation, never spawn, and everything downstream of spawning (HUD/
    -- radar restore, etc.) would silently hang forever. Skipping the native
    -- menu and applying a default skin immediately guarantees every
    -- character can actually finish creation and spawn, regardless of input
    -- device. Real character customization can be rebuilt later on an
    -- ox_lib menu instead, same as syndicates' boss menu.
    exports["skinchanger"]:LoadSkin({ sex = 0 })
    if submitCb then submitCb() end
end)

RegisterNetEvent("esx_skin:openSaveableRestrictedMenu", function(submitCb, cancelCb, restrict)
    Menu:Saveable(submitCb, cancelCb, restrict)
end)

AddEventHandler("esx_skin:getLastSkin", function(cb)
    cb(Skin.Last)
end)

AddEventHandler("esx_skin:setLastSkin", function(skin)
    Skin.Last = skin
end)

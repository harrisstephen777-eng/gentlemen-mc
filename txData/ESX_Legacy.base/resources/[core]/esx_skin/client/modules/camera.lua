Camera = {}
Camera._index = Camera

function Camera:AngleLoop()
    CreateThread(function()
        local angle = 90

        while self.cam do
            if IsDisabledControlPressed(0, 44) then
                angle = angle - 1
            elseif IsDisabledControlPressed(0, 38) then
                angle = angle + 1
            end

            if angle > 360 then
                angle = angle - 360
            elseif angle < 0 then
                angle = angle + 360
            end

            Skin.heading = angle + 0.0
            Wait(0)
        end
    end)
end

function Camera:DisableContols()
    local controls = {30, 31, 32, 33, 34, 35, 25, 24}
    for i=1 , #controls do
        DisableControlAction(2, controls[i], true)
    end
end

function Camera:PositionLoop()
    CreateThread(function()
        while self.cam do
            self:DisableContols()

            local ped = PlayerPedId()
            local coords = GetEntityCoords(ped)

            local pos, posToLook = Skin:CalcuatePosition(coords)

            SetCamCoord(self.cam, pos.x, pos.y, coords.z + Skin.camOffset)
            PointCamAtCoord(self.cam, posToLook.x, posToLook.y, coords.z + Skin.camOffset)
            Wait(0)
        end
    end)
end

function Camera:StartLoops()
    ESX.TextUI(Translate('use_rotate_view', "Q", "E"))
    self:AngleLoop()
    self:PositionLoop()
end

function Camera:Create()
    -- Neutered: every documented freeze happened while this ran. The
    -- suspect isn't the one-time CreateCam call but PositionLoop/AngleLoop
    -- below - both run a native call every single tick (Wait(0)) for as
    -- long as the menu stays open, unlike anything else in this project.
    -- Skipping camera setup entirely means self.cam stays nil, which makes
    -- Destroy() (already guarded on self.cam) and StartLoops' while-self.cam
    -- loops no-op safely on their own - the character menu still opens via
    -- NUI, just viewed from the default game camera instead of the custom
    -- close-up angle.
    return
end

function Camera:Destroy()
    if not self.cam then
        return
    end

    ESX.HideUI()
    RenderScriptCams(false, true, 500, true, true)
    DestroyCam(self.cam, true)
    self.cam = nil
end

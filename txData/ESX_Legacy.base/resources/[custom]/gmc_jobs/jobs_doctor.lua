-- ===========================================================================
-- DOCTOR (2026-12-05): work the ER at any hospital. Patients walk up to you;
-- listen, examine, pick the treatment.
-- ===========================================================================
local A = function() return JOBS_API end
local PATIENTS = { `a_m_m_salton_01`, `a_f_y_hipster_01`, `a_m_y_skater_01`, `a_m_m_genfat_01`, `a_f_m_fatwhite_01`, `a_m_y_stwhi_01`, `a_f_y_eastsa_01`, `a_m_m_tramp_01` }

local function nearestHospital(p)
    local best, bd = nil, 1e9
    for _, h in ipairs(Config.Hospitals) do local d = #(p - h.at) if d < bd then best, bd = h, d end end
    return best, bd
end

local function sendOff(ped)
    if not DoesEntityExist(ped) then return end
    TaskWanderStandard(ped, 10.0, 10)
    SetTimeout(20000, function() if DoesEntityExist(ped) then DeleteEntity(ped) end end)
end

local function seePatient(shift)
    local d = shift.d
    local job = shift.job
    TaskTurnPedToFaceEntity(PlayerPedId(), d.ped, 800)
    Wait(800)
    local ok, says, signs, list = lib.callback.await('gmc_jobs:doctorPatient', false)
    if not ok then GMC.notify('ER', 'You have to be at the hospital.', 'error') return end
    GMC.notify('Patient', ('"%s"'):format(says), 'inform', 6000)
    if not A().progress(job.checkMs, 'Examining the patient...', 'CODE_HUMAN_MEDIC_TIME_OF_DEATH') then return end
    local pick = GMC.choose('Treatment', list, ('They say: "%s"  You find: %s.'):format(says, table.concat(signs, '. ')))
    if not pick then GMC.notify('ER', 'Take your time - they\'re not going anywhere. Talk to them again when you\'re ready.', 'inform') return end
    if not A().progress(job.treatMs, 'Treating...', 'CODE_HUMAN_MEDIC_KNEEL') then return end
    local ok2, right, amount, should = lib.callback.await('gmc_jobs:doctorTreat', false, pick)
    if not ok2 then GMC.notify('ER', 'Hold on - one patient at a time.', 'error') return end
    if right then
        GMC.notify('ER', ('They\'re going to be fine. +$%d.'):format(amount), 'success')
    else
        GMC.notify('ER', ('Wrong call - they needed: %s. The attending fixed it. +$%d.'):format(should, amount), 'error', 9000)
    end
    sendOff(d.ped)
    shift.d = { nextAt = GetGameTimer() + math.random(8000, 20000) }
end

EXTRA.doctor = {
    start = function(shift)
        GMC.notify('Job Center', 'Head to any hospital - Pillbox Hill, Sandy Shores or Paleto Bay. Patients will come to you at the front doors.', 'inform', 10000)
    end,
    next = function(shift)
        local h = nearestHospital(GetEntityCoords(PlayerPedId()))
        A().setTarget(h.at, ('%s (your shift)'):format(h.label))
        shift.d = { nextAt = 0 }
    end,
    tick = function(shift, p, ped, inVeh, driving)
        local d = shift.d
        if not d then return end
        local h, dist = nearestHospital(p)
        if dist > shift.job.workRadius then
            if d.ped and DoesEntityExist(d.ped) then DeleteEntity(d.ped) d.ped = nil end
            return
        end
        A().clearTarget()
        if not d.ped and GetGameTimer() > (d.nextAt or 0) and not inVeh then
            local model = PATIENTS[math.random(#PATIENTS)]
            if GMC.loadModel(model) then
                local ok, safe = GetSafeCoordForPed(p.x + math.random(-12, 12), p.y + math.random(-12, 12), p.z, true, 16)
                local at = ok and safe or (p + vector3(6.0, 0.0, 0.0))
                d.ped = CreatePed(4, model, at.x, at.y, at.z, 0.0, false, true)
                SetModelAsNoLongerNeeded(model)
                SetEntityAsMissionEntity(d.ped, true, true)
                SetBlockingOfNonTemporaryEvents(d.ped, true)
                RequestAnimSet('move_m@injured') SetPedMovementClipset(d.ped, 'move_m@injured', 1.0)
                TaskGoToEntity(d.ped, ped, -1, 1.5, 1.0, 0, 0)
                GMC.notify('ER', 'A patient is coming in.', 'inform')
            end
        end
        if d.ped and DoesEntityExist(d.ped) and not inVeh and #(p - GetEntityCoords(d.ped)) < 2.5 then
            return '[G] See the patient', function() seePatient(shift) end
        end
    end,
    stop = function(shift)
        if shift.d and shift.d.ped and DoesEntityExist(shift.d.ped) then DeleteEntity(shift.d.ped) end
        shift.d = nil
    end,
}

-- Service & breakdowns on the client: the OBD scanner page, the service and jump-start jobs (through
-- Work(), timed and checked by the server) and the breakdown effects. The server decides every breakdown;
-- this file only enforces what it published on the car (Entity(veh).state.mechBreakdown) while you drive
-- it, and runs the one-off effects (a flat, overheating) the server sends to the car's owner.

local S = Config.Service

local function control(vehicle)
    if NetworkHasControlOfEntity(vehicle) then return true end
    local timeout = GetGameTimer() + 1000
    NetworkRequestControlOfEntity(vehicle)
    while not NetworkHasControlOfEntity(vehicle) and GetGameTimer() < timeout do
        Wait(10)
        NetworkRequestControlOfEntity(vehicle)
    end
    return NetworkHasControlOfEntity(vehicle)
end

local function partLabel(name) return Lang:t(('service.part_%s'):format(name)) end

-- ── Jobs ───────────────────────────────────────────────────────────────────

--- Replaces a part on `vehicle` (the server checks the job, skill, item, distance and timing).
local function servicePart(vehicle, name)
    local part = S.Parts[name]
    if not part or not vehicle or not DoesEntityExist(vehicle) then return end
    if IsPedInAnyVehicle(PlayerPedId(), false) then return Util.Notify(Lang:t('service.get_out'), 'error') end
    local wheel = part.at == 'wheel'
    if wheel then
        if not GetClosestWheel(vehicle) then return Util.Notify(Lang:t('error.near_wheel'), 'error') end
    elseif not IsNearBone(vehicle, 'engine') then
        return Util.Notify(Lang:t('error.near_engine'), 'error')
    end
    Work('service', vehicle, { part = name }, {
        label = Lang:t('service.servicing', { part = partLabel(name) }),
        anim = wheel and 'tire' or 'hood',
        hood = not wheel,
    })
end

RegisterNetEvent('vanta-mechanicjob:client:servicePart', function(name)
    if not S.Parts[name] then return end
    servicePart(ClosestVehicle(), name)
end)

RegisterNetEvent('vanta-mechanicjob:client:jumpStart', function()
    if IsPedInAnyVehicle(PlayerPedId(), false) then return Util.Notify(Lang:t('service.get_out'), 'error') end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    if not IsNearBone(vehicle, 'engine') then return Util.Notify(Lang:t('error.near_engine'), 'error') end
    Work('jumpstart', vehicle, {}, { label = Lang:t('service.jumping'), anim = 'hood', hood = true })
end)

-- ── OBD scanner ────────────────────────────────────────────────────────────

local scanned = nil -- the vehicle the open page is about

local function pageText()
    return {
        odometer = Lang:t('service.odometer'),
        parts = Lang:t('service.parts'),
        faults = Lang:t('service.faults'),
        none = Lang:t('service.no_faults'),
        check = Lang:t('service.check_engine'),
        ok = Lang:t('service.all_good'),
        replace = Lang:t('service.replace'),
        good = Lang:t('service.good'),
        worn = Lang:t('service.worn'),
        bad = Lang:t('service.bad'),
    }
end

RegisterNetEvent('vanta-mechanicjob:client:obdScan', function()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 then vehicle = ClosestVehicle() end
    if not vehicle or vehicle == 0 then return end
    Util.Progress({ name = 'vanta_mechanic_obd', label = Lang:t('service.scanning'), duration = 2000 }, function()
        local report = Core.Functions.TriggerCallback('vanta-mechanicjob:server:ObdScan', NetworkGetNetworkIdFromEntity(vehicle))
        if not report then return end
        scanned = vehicle
        report.title = Lang:t('service.title')
        report.text = pageText()
        report.km = Lang:t('service.km', { km = report.km })
        Util.OpenModule('service', report, function() scanned = nil end)
    end)
end)

RegisterNUICallback('service:replace', function(data, cb)
    cb('ok')
    local vehicle = scanned
    scanned = nil
    Util.CloseModule('service')
    local name = type(data) == 'table' and data.part
    if vehicle and type(name) == 'string' and S.Parts[name] then
        CreateThread(function() servicePart(vehicle, name) end)
    end
end)

-- ── One-off effects (sent to the car's owner by the server) ────────────────

RegisterNetEvent('vanta-mechanicjob:client:ServiceEffect', function(netId, kind, data)
    if not NetworkDoesEntityExistWithNetworkId(netId) then return end
    local vehicle = NetToVeh(netId)
    if vehicle == 0 or not control(vehicle) then return end
    data = type(data) == 'table' and data or {}
    if kind == 'flat' then
        SetVehicleTyreBurst(vehicle, tonumber(data.wheel) or 0, false, 1000.0)
    elseif kind == 'overheat' then
        SetVehicleEngineHealth(vehicle, math.min(GetVehicleEngineHealth(vehicle), tonumber(data.engine) or 350.0))
        SetVehicleEngineOn(vehicle, false, true, true)
    elseif kind == 'dead' then
        SetVehicleEngineOn(vehicle, false, true, true)
    elseif kind == 'tyres' then
        for i = 0, 7 do SetVehicleTyreFixed(vehicle, i) end
    end
end)

-- ── Breakdowns in force while you drive (published by the server) ──────────

local told = {} -- [kind] = vehicle we already told the driver about

CreateThread(function()
    local limited, stalled = 0, 0 -- the vehicle we capped the speed of / kept the engine off in
    local misfireAt, misfireUntil = 0, 0
    while true do
        local ped = PlayerPedId()
        local vehicle = GetVehiclePedIsIn(ped, false)
        local down = nil
        if vehicle ~= 0 and GetPedInVehicleSeat(vehicle, -1) == ped then
            local bag = Entity(vehicle).state.mechBreakdown
            down = type(bag) == 'table' and bag or nil
        end
        down = down or {}

        -- dead battery / overheating: the engine stays off
        local noStart = down.battery or down.overheat
        if noStart then
            if GetIsVehicleEngineRunning(vehicle) then SetVehicleEngineOn(vehicle, false, true, true) end
            stalled = vehicle
        elseif stalled ~= 0 then
            -- fixed (or out of the car): let the engine start normally again
            if DoesEntityExist(stalled) then SetVehicleEngineOn(stalled, GetIsVehicleEngineRunning(stalled), true, false) end
            stalled = 0
        end

        -- limp mode: capped top speed (0.0 resets the cap)
        if limited ~= 0 and (not down.limp or limited ~= vehicle) then
            if DoesEntityExist(limited) then SetVehicleMaxSpeed(limited, 0.0) end
            limited = 0
        end
        if down.limp and limited ~= vehicle then
            SetVehicleMaxSpeed(vehicle, S.Limp.speed)
            limited = vehicle
        end

        for _, kind in ipairs({ 'battery', 'overheat', 'limp', 'misfire' }) do
            if down[kind] and told[kind] ~= vehicle then
                told[kind] = vehicle
                Util.Notify(Lang:t(('service.down_%s'):format(kind)), 'error')
            elseif not down[kind] then
                told[kind] = nil
            end
        end

        -- less power (and the odd stumble) needs a call every frame
        if down.limp or down.misfire then
            local torque = 1.0
            if down.limp then torque = torque * S.Limp.torque end
            if down.misfire then
                torque = torque * S.Misfire.torque
                local now = GetGameTimer()
                if now > misfireAt then misfireAt, misfireUntil = now + math.random(3000, 8000), now + 250 end
                if now < misfireUntil then torque = torque * 0.1 end
            end
            SetVehicleEngineTorqueMultiplier(vehicle, torque)
            Wait(0)
        else
            Wait(noStart and 250 or 500)
        end
    end
end)

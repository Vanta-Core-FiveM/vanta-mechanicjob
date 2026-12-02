-- The tuner chip (tunerlaptop): edits the handling of the vehicle you're driving. Handling changes only
-- live on this client (they aren't synced or saved), so they're a driving feel, not a stored upgrade.
-- The server checks the job and that you're driving before this opens, and marks the plate as chipped.

local initialData = {}

-- Handling fields the page can edit (the vector fields vecCentreOfMassOffset / vecInertiaMultiplier are
-- left out: they aren't floats, so reading them as one gave nonsense)
local FIELDS = {
    'fMass', 'fInitialDragCoeff', 'fDownforceModifier', 'nInitialDriveGears', 'fInitialDriveForce', 'fDriveInertia',
    'fDriveBiasFront', 'fInitialDriveMaxFlatVel', 'fClutchChangeRateScaleUpShift', 'fClutchChangeRateScaleDownShift',
    'fSteeringLock', 'fBrakeForce', 'fBrakeBiasFront', 'fHandBrakeForce', 'fTractionCurveMax', 'fTractionCurveMin',
    'fTractionCurveLateral', 'fTractionSpringDeltaMax', 'fLowSpeedTractionLossMult', 'fTractionBiasFront',
    'fCamberStiffnesss', 'fTractionLossMult', 'fSuspensionForce', 'fSuspensionCompDamp', 'fSuspensionReboundDamp',
    'fSuspensionUpperLimit', 'fSuspensionLowerLimit', 'fSuspensionRaise', 'fSuspensionBiasFront', 'fAntiRollBarForce',
    'fAntiRollBarBiasFront', 'fRollCentreHeightFront', 'fRollCentreHeightRear', 'fPercentSubmerged',
    'fCollisionDamageMult', 'fDeformationDamageMult', 'fWeaponDamageMult', 'fEngineDamageMult', 'fPetrolTankVolume',
    'fOilVolume', 'nMonetaryValue',
}
local ALLOWED = {}
for _, k in ipairs(FIELDS) do ALLOWED[k] = true end

local function isInt(k) return k == 'nInitialDriveGears' or k == 'nMonetaryValue' end

local function drivenVehicle()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 or GetPedInVehicleSeat(vehicle, -1) ~= ped then return nil end
    return vehicle
end

local function readStats(vehicle)
    local stats = {}
    for _, k in ipairs(FIELDS) do
        stats[k] = isInt(k) and GetVehicleHandlingInt(vehicle, 'CHandlingData', k) or GetVehicleHandlingFloat(vehicle, 'CHandlingData', k)
    end
    local plate = Core.Functions.GetPlate(vehicle)
    if plate and not initialData[plate] then initialData[plate] = stats end
    return stats
end

local function write(vehicle, data)
    for k, v in pairs(data) do
        local value = tonumber(v)
        if ALLOWED[k] and value and value == value and math.abs(value) < 1e7 then
            if isInt(k) then
                SetVehicleHandlingInt(vehicle, 'CHandlingData', k, math.floor(value))
            else
                SetVehicleHandlingFloat(vehicle, 'CHandlingData', k, value + 0.0)
            end
        end
    end
end

local function close()
    SetNuiFocus(false, false)
    Util.Ui('tuner', { show = false })
end

RegisterNUICallback('saveTune', function(data, cb)
    local vehicle = drivenVehicle()
    if vehicle and type(data) == 'table' then
        write(vehicle, data)
        Util.Notify(Lang:t('success.tuned'), 'success')
    end
    cb('ok')
end)

RegisterNUICallback('resetTune', function(_, cb)
    local vehicle = drivenVehicle()
    local plate = vehicle and Core.Functions.GetPlate(vehicle)
    if plate and initialData[plate] then
        write(vehicle, initialData[plate]) -- (qb reset from the whole table instead of this plate's values)
        Util.Ui('tuner', { show = true, stats = readStats(vehicle) })
    end
    cb('ok')
end)

RegisterNUICallback('closeTuner', function(_, cb)
    close()
    cb('ok')
end)

RegisterNetEvent('vanta-mechanicjob:client:openChip', function()
    local vehicle = drivenVehicle()
    if not vehicle or Config.IgnoreClasses[GetVehicleClass(vehicle)] then return end
    Util.Progress({ name = 'vanta_mechanic_tuner', label = Lang:t('progress.tuner_chip'), duration = 2000, disableCarMovement = true }, function()
        if drivenVehicle() ~= vehicle then return end
        SetNuiFocus(true, true)
        Util.Ui('tuner', { show = true, stats = readStats(vehicle) })
    end)
end)

-- Anyone can check whether the vehicle next to them has been chipped (police use this)
local function checkTune()
    local vehicle, distance = Core.Functions.GetClosestVehicle()
    if not vehicle or vehicle == 0 or distance > 5.0 then return end
    local tuned = Core.Functions.TriggerCallback('vanta-mechanicjob:server:checkTune', NetworkGetNetworkIdFromEntity(vehicle))
    if tuned then
        Util.Notify(Lang:t('success.is_tuned'), 'success')
    else
        Util.Notify(Lang:t('warning.not_tuned'), 'error')
    end
end
RegisterNetEvent('vanta-mechanicjob:client:checkTune', checkTune)
RegisterNetEvent('qb-mechanicjob:client:checkTune', checkTune)

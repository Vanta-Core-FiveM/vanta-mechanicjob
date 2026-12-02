-- Nitrous. Installing a bottle goes through the server (it takes the item and fills the plate's bottle).
-- Boosting: the server is told when it starts and stops, counts the time and empties the bottle itself;
-- this file only plays the boost and keeps its own copy of the level for the HUD.

local vehicle, netId = nil, nil
local level = 0
local active = false

local function hud(value, has) TriggerEvent('hud:client:UpdateNitrous', value, has) end

local function stop()
    if not active then return end
    active = false
    AnimpostfxStop('RaceTurbo')
    if vehicle then SetVehicleBoostActive(vehicle, false) end
    TriggerServerEvent('vanta-mechanicjob:server:Nitrous', netId, false)
end

local function listen()
    CreateThread(function()
        while vehicle do
            Wait(0)
            local ped = PlayerPedId()
            if not DoesEntityExist(vehicle) or GetPedInVehicleSeat(vehicle, -1) ~= ped then break end
            if IsControlJustPressed(0, 155) and level > 0 and not active then
                active = true
                AnimpostfxPlay('RaceTurbo', 0, true)
                TriggerServerEvent('vanta-mechanicjob:server:Nitrous', netId, true)
            end
            if active then
                SetVehicleBoostActive(vehicle, true)
                SetVehicleCheatPowerIncrease(vehicle, Config.NitrousBoost)
                level = math.max(0, level - Config.NitrousPerSecond * GetFrameTime())
                hud(level, level > 0)
                if IsControlJustReleased(0, 155) or level <= 0 then stop() end
            end
        end
        stop()
        hud(0, false)
        vehicle, netId = nil, nil
    end)
end

AddEventHandler('gameEventTriggered', function(event)
    if event ~= 'CEventNetworkPlayerEnteredVehicle' then return end
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped or vehicle == veh then return end
    vehicle, netId = veh, NetworkGetNetworkIdFromEntity(veh)
    level = Core.Functions.TriggerCallback('vanta-mechanicjob:server:GetNitrous', netId) or 0
    if level > 0 then
        hud(level, true)
        listen()
    else
        vehicle, netId = nil, nil
    end
end)

-- The server's count after a boost
RegisterNetEvent('vanta-mechanicjob:client:NitrousLevel', function(value)
    level = tonumber(value) or 0
    hud(level, level > 0)
end)

RegisterNetEvent('vanta-mechanicjob:client:NitrousFlames', function(net, toggle)
    if not NetworkDoesEntityExistWithNetworkId(net) then return end
    SetVehicleNitroEnabled(NetworkGetEntityFromNetworkId(net), toggle == true)
end)

RegisterNetEvent('vanta-mechanicjob:client:installNitrous', function()
    if IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local veh = ClosestVehicle()
    if not veh then return end
    if not IsNearBone(veh, 'engine') then return Util.Notify(Lang:t('error.near_engine'), 'error') end
    Work('nitrous', veh, {}, { label = Lang:t('progress.nitrous'), anim = 'hood', hood = true })
end)

CreateThread(function()
    RequestNamedPtfxAsset('veh_xs_vehicle_mods')
    local timeout = GetGameTimer() + 10000
    while not HasNamedPtfxAssetLoaded('veh_xs_vehicle_mods') and GetGameTimer() < timeout do Wait(50) end
end)

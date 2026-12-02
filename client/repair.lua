-- Repair kits, the toolbox (vehicle health, worn parts, billing) and what worn parts do while driving.
-- The server picks the vehicle's health and parts, takes the items and applies the repair.

local KITS = {
    repairkit = { label = 'progress.repair_vehicle', anim = 'hood', hood = true, engine = true },
    advancedrepairkit = { label = 'progress.repair_vehicle', anim = 'hood', hood = true, engine = true },
    tirerepairkit = { label = 'progress.repair_tire', anim = 'tire' },
    cleaningkit = { label = 'progress.cleaning', anim = 'clean' },
}

RegisterNetEvent('vanta-mechanicjob:client:UseKit', function(item)
    local kit = KITS[item]
    if not kit or IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    local data = {}
    if item == 'tirerepairkit' then
        data.wheel = GetClosestWheel(vehicle)
        if not data.wheel then return Util.Notify(Lang:t('error.near_wheel'), 'error') end
    elseif kit.engine and not IsNearBone(vehicle, 'engine') then
        return Util.Notify(Lang:t('error.near_engine'), 'error')
    end
    Work(item, vehicle, data, { label = Lang:t(kit.label), anim = kit.anim, hood = kit.hood })
end)

-- ── Toolbox ────────────────────────────────────────────────────────────────

local function percent(value, max) return math.max(0, math.ceil((value / max) * 100)) end

local function billCustomer()
    local _, serverId = Util.ClosestPlayer(Config.Billing.Distance)
    if not serverId then return Util.Notify(Lang:t('error.no_player'), 'error') end
    TriggerServerEvent('vanta-mechanicjob:server:Bill', serverId)
end

RegisterNetEvent('vanta-mechanicjob:client:PartsMenu', function()
    if IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    if not IsNearBone(vehicle, 'engine') then return Util.Notify(Lang:t('error.near_engine'), 'error') end
    local status = Core.Functions.TriggerCallback('vanta-mechanicjob:server:GetStatus', NetworkGetNetworkIdFromEntity(vehicle))
    if not status then return end

    local items, actions = {}, {}
    local function add(label, sub, action, disabled)
        items[#items + 1] = { label = label, sub = sub, disabled = disabled }
        actions[#items] = action
    end
    add(Lang:t('menu.engine_health'), percent(status.engine, 1000) .. '%', nil, true)
    add(Lang:t('menu.body_health'), percent(status.body, 1000) .. '%', nil, true)
    add(Lang:t('menu.fuel_health'), percent(status.tank, 1000) .. '%', nil, true)
    add(Lang:t('menu.distance'), ('%.1f km'):format(status.distance / 1000), nil, true)

    local names = {}
    for part in pairs(status.parts or {}) do if Config.WearableParts[part] then names[#names + 1] = part end end
    table.sort(names)
    for _, part in ipairs(names) do
        local cfg = Config.WearableParts[part]
        local value = status.parts[part]
        local state = value <= Config.DamageThreshold and Lang:t('menu.bad') or (value <= Config.WarningThreshold and Lang:t('menu.worn') or Lang:t('menu.good'))
        local needs = {}
        for item, amount in pairs(cfg.repair) do
            local info = Core.Shared.Items[item]
            needs[#needs + 1] = ('%dx %s'):format(amount, info and info.label or item)
        end
        add(cfg.label, ('%d%% · %s · %s'):format(percent(value, cfg.maxValue), state, table.concat(needs, ', ')), function()
            Work('part', vehicle, { part = part }, { label = Lang:t('progress.repairing', { part = cfg.label }), anim = 'hood', hood = true })
        end, value >= cfg.maxValue)
    end

    if Config.Billing.Enabled then
        local open = Core.Functions.TriggerCallback('vanta-mechanicjob:server:OpenWork') or 0
        add(Lang:t('menu.bill'), Lang:t('menu.bill_sub', { amount = open }), billCustomer, open <= 0)
    end

    OpenMenu(Lang:t('menu.vehicle_stats') .. ' · ' .. status.plate, items, function(index)
        if actions[index] then actions[index]() end
    end)
end)

-- ── Wear while driving (the server decides when; this only plays the effect) ──

local function currentVehicle()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 or GetPedInVehicleSeat(vehicle, -1) ~= ped then return nil end
    return vehicle
end

RegisterNetEvent('vanta-mechanicjob:client:EngineWear', function(damage)
    local vehicle = currentVehicle()
    if not vehicle then return end
    SetVehicleEngineHealth(vehicle, math.max(0.0, GetVehicleEngineHealth(vehicle) - (tonumber(damage) or 0)))
end)

RegisterNetEvent('vanta-mechanicjob:client:PartEffect', function(part)
    local vehicle = currentVehicle()
    if not vehicle then return end
    if part == 'radiator' then
        SetVehicleEngineHealth(vehicle, math.max(0.0, GetVehicleEngineHealth(vehicle) - 50))
    elseif part == 'axle' then
        for i = 0, 360 do
            Wait(15)
            SetVehicleSteeringScale(vehicle, i)
        end
    elseif part == 'brakes' then
        SetVehicleHandbrake(vehicle, true)
        Wait(5000)
        SetVehicleHandbrake(vehicle, false)
    elseif part == 'clutch' then
        SetVehicleEngineOn(vehicle, false, false, true)
        SetVehicleUndriveable(vehicle, true)
        Wait(5000)
        SetVehicleEngineOn(vehicle, true, false, true)
        SetVehicleUndriveable(vehicle, false)
    elseif part == 'fuel' and GetResourceState(Config.FuelResource) == 'started' then
        pcall(function()
            local fuel = exports[Config.FuelResource]:GetFuel(vehicle)
            exports[Config.FuelResource]:SetFuel(vehicle, math.max(0.0, fuel - 10))
        end)
    end
end)

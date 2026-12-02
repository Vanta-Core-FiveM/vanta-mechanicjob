-- Performance parts (veh_engine, veh_brakes, veh_transmission, veh_suspension, veh_armor, veh_turbo).
-- Using one lists the levels this vehicle has; the server checks the level, takes the part and installs it.

local UNDER = { armor = true, brakes = true, suspension = true } -- done from a wheel, the rest under the hood

local function install(vehicle, mod, data)
    local label = Lang:t('work.' .. mod)
    Work('performance', vehicle, data, {
        label = Lang:t('progress.installing', { part = label }),
        anim = UNDER[mod] and 'under' or 'hood',
        hood = not UNDER[mod],
    })
end

RegisterNetEvent('vanta-mechanicjob:client:installPart', function(mod)
    local slot = Config.PerformanceMods[mod]
    if not slot or IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    if UNDER[mod] then
        if not GetClosestWheel(vehicle) then return Util.Notify(Lang:t('error.near_wheel'), 'error') end
    elseif not IsNearBone(vehicle, 'engine') then
        return Util.Notify(Lang:t('error.near_engine'), 'error')
    end
    SetVehicleModKit(vehicle, 0)

    if mod == 'turbo' then
        local on = IsToggleModOn(vehicle, 18)
        OpenMenu(Lang:t('menu.turbo'), { { label = on and Lang:t('menu.uninstall_turbo') or Lang:t('menu.install_turbo') } }, function()
            install(vehicle, mod, { mod = mod, on = not on })
        end)
        return
    end

    local current = GetVehicleMod(vehicle, slot)
    local items, levels = {}, {}
    for level = -1, GetNumVehicleMods(vehicle, slot) - 1 do
        items[#items + 1] = {
            label = Lang:t('menu.level', { part = Lang:t('work.' .. mod), level = level >= 0 and (level + 1) or Lang:t('menu.stock') }),
            sub = level == current and Lang:t('menu.installed') or nil,
            disabled = level == current,
        }
        levels[#items] = level
    end
    OpenMenu(Lang:t('work.' .. mod), items, function(index)
        if levels[index] then install(vehicle, mod, { mod = mod, level = levels[index] }) end
    end)
end)

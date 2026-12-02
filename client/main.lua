-- The mechanic job on the client: job state, helpers shared by the other client files, the page's menus
-- and forms, the shops (blips, duty, stash, paint booth, garage) and applying the changes the server sends.
-- Nothing here changes a vehicle on its own: every job goes through Work() (server Start / Finish).

PlayerJob = {}
OnDuty = false

local function refreshJob()
    local data = Core.Functions.GetPlayerData() or {}
    PlayerJob = data.job or {}
    OnDuty = PlayerJob.onduty == true
end

RegisterNetEvent('Vanta:Client:OnPlayerLoaded', function() SetTimeout(1000, refreshJob) end)
RegisterNetEvent('Vanta:Client:OnPlayerUnload', function() PlayerJob, OnDuty = {}, false end)
RegisterNetEvent('Vanta:Client:OnJobUpdate', function(job) PlayerJob = job or {} OnDuty = PlayerJob.onduty == true end)
RegisterNetEvent('Vanta:Client:SetDuty', function(duty) OnDuty = duty == true end)
AddEventHandler('onClientResourceStart', function(resource)
    if resource == GetCurrentResourceName() and LocalPlayer.state.isLoggedIn then refreshJob() end
end)

function IsMechanic()
    return PlayerJob and (PlayerJob.type == 'mechanic' or Config.Shops[PlayerJob.name] ~= nil)
end

--- May the player use this shop? (The server checks again.)
function HasShop(shopName)
    local shop = Config.Shops[shopName]
    if not shop or not IsMechanic() or not OnDuty then return false end
    return not shop.managed or PlayerJob.name == shopName
end

-- ── Vehicle helpers ────────────────────────────────────────────────────────

function ToggleHood(vehicle)
    if GetVehicleDoorAngleRatio(vehicle, 4) > 0.0 then
        SetVehicleDoorShut(vehicle, 4, false)
    else
        SetVehicleDoorOpen(vehicle, 4, false, false)
    end
end

function IsNearBone(vehicle, bone)
    local index = GetEntityBoneIndexByName(vehicle, bone)
    if index == -1 then return true end -- no such bone on this model: don't block the job
    return #(GetEntityCoords(PlayerPedId()) - GetWorldPositionOfEntityBone(vehicle, index)) <= 2.0
end

function GetClosestWheel(vehicle)
    local here = GetEntityCoords(PlayerPedId())
    for wheelIndex, wheelBone in pairs(Config.WheelBones) do
        local index = GetEntityBoneIndexByName(vehicle, wheelBone)
        if index ~= -1 and #(here - GetWorldPositionOfEntityBone(vehicle, index)) <= 1.5 then
            return wheelIndex
        end
    end
end

--- The closest vehicle within `maxDist` (default 5 m) that isn't a bike, boat or aircraft, or nil.
function ClosestVehicle(maxDist)
    local vehicle, distance = Core.Functions.GetClosestVehicle()
    if not vehicle or vehicle == 0 or distance > (maxDist or 5.0) then
        Util.Notify(Lang:t('error.no_vehicle'), 'error')
        return nil
    end
    if Config.IgnoreClasses[GetVehicleClass(vehicle)] then
        Util.Notify(Lang:t('error.cant_do'), 'error')
        return nil
    end
    return vehicle
end

local WRENCH = { model = 'imp_prop_impexp_span_03', bone = 28422, coords = vec3(0.06, 0.01, -0.02), rotation = vec3(0.0, 0.0, 0.0) }
Anims = {
    hood = { anim = { dict = 'mini@repair', clip = 'fixing_a_player', flags = 1 }, prop = WRENCH },
    under = { anim = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer', flags = 1 }, prop = WRENCH },
    tire = { anim = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer', flags = 1 },
        prop = { model = 'prop_wheel_tyre', bone = 60309, coords = vec3(-0.05, 0.16, 0.32), rotation = vec3(-130.0, -55.0, 150.0) } },
    clean = { anim = { dict = 'amb@world_human_maid_clean@', clip = 'base', flags = 1 },
        prop = { model = 'prop_sponge_01', bone = 28422, coords = vec3(0.0, 0.0, -0.01), rotation = vec3(90.0, 0.0, 0.0) } },
    laptop = {},
}

-- Feature modules can swap in a tool animation: hook(kind, vehicle, data, opts) returns an Anims key or nil.
WorkAnimHooks = {}

--- Asks the server to start a job on `vehicle`, plays the progress bar for as long as the server says,
--- then asks it to finish. opts: label, anim (a key of Anims), hood (open the hood meanwhile).
function Work(kind, vehicle, data, opts, onDone)
    local duration = Core.Functions.TriggerCallback('vanta-mechanicjob:server:Start', kind, NetworkGetNetworkIdFromEntity(vehicle), data or {})
    if not duration then return end
    local animName = opts.anim or 'hood'
    for _, hook in ipairs(WorkAnimHooks) do animName = hook(kind, vehicle, data or {}, opts) or animName end
    local anim = Anims[animName] or {}
    if opts.hood then ToggleHood(vehicle) end
    Util.Progress({
        name = 'vanta_mechanic_' .. kind,
        label = opts.label,
        duration = duration,
        anim = anim.anim,
        prop = anim.prop,
        disableMovement = true,
        disableCarMovement = true,
    }, function()
        if opts.hood then ToggleHood(vehicle) end
        TriggerServerEvent('vanta-mechanicjob:server:Finish', kind)
        if onDone then onDone() end
    end, function()
        if opts.hood then ToggleHood(vehicle) end
        TriggerServerEvent('vanta-mechanicjob:server:Cancel')
    end)
end

-- ── Applying what the server decided (sent to the client that owns the vehicle) ──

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

local function setFuel(vehicle, amount)
    if GetResourceState(Config.FuelResource) == 'started' then
        pcall(function() exports[Config.FuelResource]:SetFuel(vehicle, amount) end)
    end
end

RegisterNetEvent('vanta-mechanicjob:client:Apply', function(netId, payload)
    if type(payload) ~= 'table' or not NetworkDoesEntityExistWithNetworkId(netId) then return end
    local vehicle = NetToVeh(netId)
    if vehicle == 0 or not control(vehicle) then return end
    SetVehicleModKit(vehicle, 0)
    if payload.finish then -- metallic / matte / chrome under a custom colour
        local primary, secondary = GetVehicleColours(vehicle)
        if payload.finish.section == 'primary' then
            SetVehicleColours(vehicle, payload.finish.index, secondary)
        else
            SetVehicleColours(vehicle, primary, payload.finish.index)
        end
    end
    if payload.props then Core.Functions.SetVehicleProperties(vehicle, payload.props) end
    -- SetVehicleProperties skips toggles that are being switched off, so do those here
    for slot, on in pairs(payload.toggles or {}) do ToggleVehicleMod(vehicle, tonumber(slot), on) end
    if payload.repair == 'full' or payload.repair == 'everything' then
        SetVehicleFixed(vehicle)
        SetVehicleDeformationFixed(vehicle)
        SetVehicleEngineHealth(vehicle, 1000.0)
        SetVehicleBodyHealth(vehicle, 1000.0)
        SetVehiclePetrolTankHealth(vehicle, 1000.0)
        SetVehicleUndriveable(vehicle, false)
        if payload.repair == 'everything' then
            WashDecalsFromVehicle(vehicle, 1.0)
            SetVehicleDirtLevel(vehicle, 0.0)
            for i = 0, 5 do SetVehicleTyreFixed(vehicle, i) end
            for i = 0, 7 do FixVehicleWindow(vehicle, i) end
            setFuel(vehicle, 100.0)
        end
    elseif payload.repair == 'tire' then
        SetVehicleTyreFixed(vehicle, tonumber(payload.wheel) or 0)
    end
end)

-- ── Menus and forms (drawn by the page) ────────────────────────────────────

local menuSelect, menuClose, formSubmit = nil, nil, nil

--- Opens a list menu. items = { { label, sub, disabled } }; onSelect(index) runs when one is picked.
function OpenMenu(title, items, onSelect, onClose)
    menuSelect, menuClose, formSubmit = onSelect, onClose, nil
    SetNuiFocus(true, true)
    Util.Ui('menu', { show = true, title = title, items = items })
end

--- Opens a form. fields = { { name, label, type = 'select'|'radio'|'color'|'text'|'check', options = { { value, text } }, value } }
function OpenForm(title, fields, onSubmit, onClose)
    menuSelect, menuClose, formSubmit = nil, onClose, onSubmit
    SetNuiFocus(true, true)
    Util.Ui('form', { show = true, title = title, fields = fields, submit = Lang:t('menu.submit') })
end

function CloseUi()
    SetNuiFocus(false, false)
    Util.Ui('menu', { show = false })
    Util.Ui('form', { show = false })
end

RegisterNUICallback('menuSelect', function(data, cb)
    local fn = menuSelect
    CloseUi()
    cb('ok')
    if fn and type(data) == 'table' and tonumber(data.index) then CreateThread(function() fn(tonumber(data.index)) end) end
end)

RegisterNUICallback('formSubmit', function(data, cb)
    local fn = formSubmit
    CloseUi()
    cb('ok')
    if fn and type(data) == 'table' and type(data.values) == 'table' then CreateThread(function() fn(data.values) end) end
end)

RegisterNUICallback('menuClose', function(_, cb)
    local fn = menuClose
    menuSelect, menuClose, formSubmit = nil, nil, nil
    CloseUi()
    cb('ok')
    if fn then CreateThread(fn) end
end)

-- ── Shops ──────────────────────────────────────────────────────────────────

local function vehicleList(shopName)
    local garage = Config.Shops[shopName].vehicles
    local items = {}
    for i, model in ipairs(garage.list) do
        local info = Core.Shared.Vehicles[model]
        items[i] = { label = info and info.name or model, sub = model }
    end
    OpenMenu(Lang:t('menu.vehicle_list'), items, function(index)
        local model = garage.list[index]
        local netId = model and Core.Functions.TriggerCallback('vanta-mechanicjob:server:TakeVehicle', shopName, model)
        if not netId then return end
        local timeout = GetGameTimer() + 5000
        while not NetworkDoesNetworkIdExist(netId) and GetGameTimer() < timeout do Wait(10) end
        local vehicle = NetToVeh(netId)
        if vehicle ~= 0 then
            setFuel(vehicle, 100.0)
            SetVehicleEngineOn(vehicle, true, true, false)
        end
    end)
end

local function garage(shopName)
    if IsPedInAnyVehicle(PlayerPedId(), false) then
        TriggerServerEvent('vanta-mechanicjob:server:StoreVehicle', shopName)
    else
        vehicleList(shopName)
    end
end

local prompt = nil

CreateThread(function()
    while true do
        if prompt then
            if IsControlJustPressed(0, 38) then CreateThread(prompt) end
            Wait(0)
        else
            Wait(250)
        end
    end
end)

local function zone(center, size, shopName, text, action, needShop)
    Zones.AddBox(center, size, size, { minZ = center.z - 2, maxZ = center.z + 2 }, function()
        if needShop and not HasShop(shopName) then return end
        if not needShop and not IsMechanic() then return end
        prompt = action
        exports['vanta-core']:DrawText(type(text) == 'function' and text() or text, 'left')
    end, function()
        prompt = nil
        exports['vanta-core']:HideText()
    end)
end

local function target(name, center, size, shopName, label, icon, action, needShop, distance)
    exports['vanta-target']:AddBoxZone(name, vector3(center.x, center.y, center.z), size, size, { name = name, heading = 0, minZ = center.z - 2, maxZ = center.z + 2 }, {
        options = { {
            icon = icon,
            label = label,
            action = function() CreateThread(action) end,
            canInteract = function()
                if needShop then return HasShop(shopName) end
                local shop = Config.Shops[shopName]
                return IsMechanic() and (not shop.managed or PlayerJob.name == shopName)
            end,
        } },
        distance = distance or 2.0,
    })
end

CreateThread(function()
    for _, shop in pairs(Config.Shops) do
        if shop.showBlip then
            local blip = AddBlipForCoord(shop.blipCoords.x, shop.blipCoords.y, shop.blipCoords.z)
            SetBlipSprite(blip, shop.blipSprite)
            SetBlipDisplay(blip, 4)
            SetBlipScale(blip, 0.6)
            SetBlipColour(blip, shop.blipColor)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentString(shop.shopLabel)
            EndTextCommandSetBlipName(blip)
        end
    end

    if Config.UseTarget then while GetResourceState('vanta-target') ~= 'started' do Wait(100) end end -- target points need it running
    for name, shop in pairs(Config.Shops) do
        local duty = function() TriggerServerEvent('Vanta:ToggleDuty') end
        local stash = function() TriggerServerEvent('vanta-mechanicjob:server:OpenStash', name) end
        local paint = function() PaintCategories(name) end
        if Config.UseTarget then
            target('vanta_mech_duty_' .. name, shop.duty, 1.0, name, Lang:t('target.duty'), 'fas fa-user-clock', duty, false)
            target('vanta_mech_stash_' .. name, shop.stash, 1.0, name, Lang:t('target.stash'), 'fas fa-box-open', stash, true)
            target('vanta_mech_paint_' .. name, shop.paint, 1.5, name, Lang:t('target.paint'), 'fas fa-fill-drip', paint, true)
            if shop.vehicles then
                target('vanta_mech_garage_' .. name, shop.vehicles.withdraw, 4.0, name, Lang:t('target.garage'), 'fas fa-car', function() garage(name) end, true, 5.0)
            end
        else
            zone(shop.duty, 1.5, name, function() return OnDuty and Lang:t('text.offduty') or Lang:t('text.onduty') end, duty, false)
            zone(shop.stash, 1.5, name, Lang:t('text.stash'), stash, true)
            zone(shop.paint, 2.0, name, Lang:t('text.paint'), paint, true)
            if shop.vehicles then
                zone(shop.vehicles.withdraw, 5.0, name, Lang:t('text.garage'), function() garage(name) end, true)
            end
        end
    end
end)

-- Workshop on the client: the mechanic tablet (calls, work orders, parts), the customer's quote, calling a
-- mechanic, GPS routes to calls, roadside repairs, the flatbed and the tow rope. The server decides all of
-- it; this file only asks and shows the result.

local C = Config.Workshop
local tabletOpen = false
local callBlips = {}   -- [call id] = blip
local ropeVisuals = {} -- [tower net id] = rope handle

local function tabletCall(action, data)
    return Core.Functions.TriggerCallback('vanta-mechanicjob:server:Workshop', action, data or {})
end

local function text()
    local t = {}
    for _, key in ipairs({ 'tablet', 'tab_calls', 'tab_orders', 'tab_quote', 'tab_parts', 'accept', 'decline', 'route', 'close',
        'start', 'complete', 'cancel', 'send_quote', 'order', 'customer', 'total', 'balance', 'deliveries', 'no_calls',
        'no_orders', 'no_customers' }) do
        t[key] = Lang:t('workshop.' .. key)
    end
    return t
end

-- ── Tablet ─────────────────────────────────────────────────────────────────

local function refresh()
    if not tabletOpen then return end
    local r = tabletCall('tablet')
    if r and r.tablet then Util.ModuleUi('workshop', 'update', { tablet = r.tablet }) end
end

local function openTablet()
    if tabletOpen then return end
    local r = tabletCall('tablet')
    if not r or not r.tablet then return Util.Notify(Lang:t('error.not_mechanic'), 'error') end
    tabletOpen = true
    local t = text()
    t.commission = Lang:t('workshop.commission_rate', { percent = r.tablet.me.commission or 0 })
    Util.OpenModule('workshop', { view = 'tablet', tablet = r.tablet, text = t }, function() tabletOpen = false end)
end

-- item, /mechtablet and the radial menu
RegisterNetEvent('vanta-mechanicjob:client:OpenTablet', function()
    CreateThread(openTablet)
end)

-- Every tablet button: ask the server, then show the fresh tablet it sends back
for _, action in ipairs({ 'tablet', 'acceptCall', 'route', 'closeCall', 'quote', 'startOrder', 'completeOrder', 'cancelOrder', 'orderParts' }) do
    RegisterNUICallback('workshop:' .. action, function(data, cb)
        cb('ok')
        CreateThread(function()
            local r = tabletCall(action, type(data) == 'table' and data or {})
            if r and r.tablet and tabletOpen then Util.ModuleUi('workshop', 'update', { tablet = r.tablet }) end
        end)
    end)
end

-- ── The customer's quote ───────────────────────────────────────────────────

RegisterNetEvent('vanta-mechanicjob:client:Quote', function(quote)
    if type(quote) ~= 'table' or tabletOpen then return end
    local t = text()
    t.title = Lang:t('workshop.quote_title', { shop = tostring(quote.shop or '') })
    t.by = Lang:t('workshop.quote_by', { name = tostring(quote.mechanic or '') })
    Util.OpenModule('workshop', { view = 'quote', quote = quote, text = t })
end)

RegisterNUICallback('workshop:respond', function(data, cb)
    cb('ok')
    Util.CloseModule('workshop')
    if type(data) ~= 'table' then return end
    TriggerServerEvent('vanta-mechanicjob:server:RespondQuote', { id = tonumber(data.id), accept = data.accept == true })
end)

-- ── Calls ──────────────────────────────────────────────────────────────────

local function removeBlip(id)
    if callBlips[id] then RemoveBlip(callBlips[id]) end
    callBlips[id] = nil
end

local function clearBlips()
    for id in pairs(callBlips) do removeBlip(id) end
end

-- Other resources (radial menu, phone) trigger this; with no message it asks for one
RegisterNetEvent('vanta-mechanicjob:client:CallMechanic', function(message)
    if type(message) == 'string' and message ~= '' then
        return TriggerServerEvent('vanta-mechanicjob:server:CallMechanic', message:sub(1, C.Calls.MaxMessage))
    end
    OpenForm(Lang:t('workshop.call_title'), {
        { name = 'message', label = Lang:t('workshop.call_message'), type = 'text', value = '' },
    }, function(values)
        TriggerServerEvent('vanta-mechanicjob:server:CallMechanic', tostring(values.message or ''):sub(1, C.Calls.MaxMessage))
    end)
end)

RegisterNetEvent('vanta-mechanicjob:client:NewCall', function(call)
    if type(call) ~= 'table' then return end
    Util.Notify(Lang:t('workshop.call_new', { id = call.id, message = tostring(call.message or '') }), 'primary', 7000)
    PlaySoundFrontend(-1, 'Event_Start_Text', 'GTAO_FM_Events_Soundset', false)
    refresh()
end)

RegisterNetEvent('vanta-mechanicjob:client:CallTaken', function()
    refresh()
end)

RegisterNetEvent('vanta-mechanicjob:client:CallRoute', function(id, coords)
    if type(coords) ~= 'table' or not coords.x then return end
    removeBlip(id)
    local blip = AddBlipForCoord(coords.x + 0.0, coords.y + 0.0, coords.z + 0.0)
    SetBlipSprite(blip, 446)
    SetBlipColour(blip, 5)
    SetBlipScale(blip, 0.9)
    SetBlipRoute(blip, true)
    SetBlipRouteColour(blip, 5)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString(('Mechanic call #%s'):format(tostring(id)))
    EndTextCommandSetBlipName(blip)
    callBlips[id] = blip
    SetNewWaypoint(coords.x + 0.0, coords.y + 0.0)
    Util.Notify(Lang:t('workshop.call_route', { id = id }), 'success')
end)

RegisterNetEvent('vanta-mechanicjob:client:CallClosed', function(id)
    removeBlip(id)
    refresh()
end)

RegisterNetEvent('Vanta:Client:SetDuty', function(duty) if not duty then clearBlips() end end)
RegisterNetEvent('Vanta:Client:OnPlayerUnload', clearBlips)

-- ── Roadside repair ────────────────────────────────────────────────────────

RegisterNetEvent('vanta-mechanicjob:client:Roadside', function()
    if IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    Work('roadside', vehicle, {}, { label = Lang:t('workshop.roadside_label'), anim = 'hood', hood = true })
end)

-- ── Flatbed ────────────────────────────────────────────────────────────────

local function control(entity)
    if NetworkHasControlOfEntity(entity) then return true end
    local timeout = GetGameTimer() + 1500
    NetworkRequestControlOfEntity(entity)
    while not NetworkHasControlOfEntity(entity) and GetGameTimer() < timeout do
        Wait(10)
        NetworkRequestControlOfEntity(entity)
    end
    return NetworkHasControlOfEntity(entity)
end

local function isFlatbed(veh)
    local model = GetEntityModel(veh)
    for name in pairs(C.Tow.Flatbeds) do
        if model == joaat(name) then return true end
    end
    return false
end

--- The closest vehicle to the player that passes `ok`, within maxDist.
local function closest(maxDist, ok)
    local here = GetEntityCoords(PlayerPedId())
    local best, bestDist = nil, maxDist
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        local d = #(here - GetEntityCoords(veh))
        if d <= bestDist and ok(veh) then best, bestDist = veh, d end
    end
    return best
end

local function tow()
    if IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local flat = closest(C.Tow.LoadDistance + Config.WorkDistance, isFlatbed)
    if not flat then return Util.Notify(Lang:t('workshop.tow_no_flatbed'), 'error') end
    if Core.Functions.TriggerCallback('vanta-mechanicjob:server:FlatbedLoaded', VehToNet(flat)) then
        Work('unload', flat, {}, { label = Lang:t('workshop.tow_unload'), anim = 'hood' })
        return
    end
    local target = closest(5.0, function(veh) return veh ~= flat and not isFlatbed(veh) and GetEntityAttachedTo(veh) == 0 end)
    if not target then return Util.Notify(Lang:t('error.no_vehicle'), 'error') end
    Work('tow', target, { flatbed = VehToNet(flat) }, { label = Lang:t('workshop.tow_load'), anim = 'hood' })
end

RegisterNetEvent('vanta-mechanicjob:client:Tow', function()
    CreateThread(tow)
end)

-- Sent by the server to the client that owns the car (attachments only stick from the owner)
RegisterNetEvent('vanta-mechanicjob:client:TowAttach', function(targetNet, flatNet, cfg)
    if not NetworkDoesEntityExistWithNetworkId(targetNet) or not NetworkDoesEntityExistWithNetworkId(flatNet) then return end
    local target, flat = NetToVeh(targetNet), NetToVeh(flatNet)
    if target == 0 or flat == 0 or not control(target) then return end
    local o = type(cfg) == 'table' and type(cfg.offset) == 'table' and cfg.offset or { 0.0, -2.35, 1.15 }
    local bone = GetEntityBoneIndexByName(flat, type(cfg) == 'table' and cfg.bone or 'bodyshell')
    AttachEntityToEntity(target, flat, bone, o[1] + 0.0, o[2] + 0.0, o[3] + 0.0, 0.0, 0.0, 0.0, true, true, false, true, 0, true)
end)

RegisterNetEvent('vanta-mechanicjob:client:TowDetach', function(targetNet, flatNet)
    if not NetworkDoesEntityExistWithNetworkId(targetNet) then return end
    local target = NetToVeh(targetNet)
    if target == 0 or not control(target) then return end
    DetachEntity(target, true, true)
    local flat = NetworkDoesEntityExistWithNetworkId(flatNet) and NetToVeh(flatNet) or 0
    if flat ~= 0 then
        local behind = GetOffsetFromEntityInWorldCoords(flat, 0.0, -9.0, 0.0)
        SetEntityCoords(target, behind.x, behind.y, behind.z, false, false, false, false)
    end
    SetVehicleOnGroundProperly(target)
end)

-- ── Tow rope ───────────────────────────────────────────────────────────────

-- Using the item: you drive the towing car; the car tied on is the closest one behind you
RegisterNetEvent('vanta-mechanicjob:client:UseTowRope', function()
    local ped = PlayerPedId()
    local tower = GetVehiclePedIsIn(ped, false)
    if tower == 0 or GetPedInVehicleSeat(tower, -1) ~= ped then return Util.Notify(Lang:t('workshop.rope_drive'), 'error') end
    local origin, forward = GetEntityCoords(tower), GetEntityForwardVector(tower)
    local target = closest(C.Rope.Distance + 4.0, function(veh)
        if veh == tower then return false end
        local d = GetEntityCoords(veh) - origin
        return d.x * forward.x + d.y * forward.y < 0.0 -- behind
    end)
    TriggerServerEvent('vanta-mechanicjob:server:Rope', target and VehToNet(target) or nil)
end)

-- The car follows the towing car through a physical attachment (synced like any attachment)
RegisterNetEvent('vanta-mechanicjob:client:RopeAttach', function(targetNet, towerNet, length)
    if not NetworkDoesEntityExistWithNetworkId(targetNet) or not NetworkDoesEntityExistWithNetworkId(towerNet) then return end
    local target, tower = NetToVeh(targetNet), NetToVeh(towerNet)
    if target == 0 or tower == 0 or not control(target) then return end
    local towerMin = GetModelDimensions(GetEntityModel(tower))
    local _, targetMax = GetModelDimensions(GetEntityModel(target))
    length = tonumber(length) or 6.0
    AttachEntityToEntityPhysically(target, tower, 0, 0, 0.0, towerMin.y - length, 0.0, 0.0, targetMax.y, 0.0,
        0.0, 0.0, 0.0, 100000.0, false, false, true, false, 2)
end)

RegisterNetEvent('vanta-mechanicjob:client:RopeDetach', function(targetNet)
    if not NetworkDoesEntityExistWithNetworkId(targetNet) then return end
    local target = NetToVeh(targetNet)
    if target ~= 0 and control(target) then DetachEntity(target, true, true) end
end)

-- The rope itself is only drawn (ropes aren't networked): every player close by draws their own
RegisterNetEvent('vanta-mechanicjob:client:RopeVisual', function(towerNet, targetNet, on, length)
    if ropeVisuals[towerNet] then
        DeleteRope(ropeVisuals[towerNet])
        ropeVisuals[towerNet] = nil
    end
    if not on or not NetworkDoesEntityExistWithNetworkId(towerNet) or not NetworkDoesEntityExistWithNetworkId(targetNet) then return end
    local tower, target = NetToVeh(towerNet), NetToVeh(targetNet)
    if tower == 0 or target == 0 then return end
    RopeLoadTextures()
    local timeout = GetGameTimer() + 3000
    while not RopeAreTexturesLoaded() and GetGameTimer() < timeout do Wait(10) end
    length = (tonumber(length) or 6.0) + 1.0
    local a = GetEntityCoords(tower)
    local rope = AddRope(a.x, a.y, a.z, 0.0, 0.0, 0.0, length, 4, length, 0.5, 0.5, false, false, false, 1.0, false, 0)
    local towerMin = GetModelDimensions(GetEntityModel(tower))
    local _, targetMax = GetModelDimensions(GetEntityModel(target))
    local p1 = GetOffsetFromEntityInWorldCoords(tower, 0.0, towerMin.y, 0.0)
    local p2 = GetOffsetFromEntityInWorldCoords(target, 0.0, targetMax.y, 0.0)
    AttachEntitiesToRope(rope, tower, target, p1.x, p1.y, p1.z, p2.x, p2.y, p2.z, length, false, false, nil, nil)
    ropeVisuals[towerNet] = rope
end)

-- ── vanta-target on the flatbed ────────────────────────────────────────────

CreateThread(function()
    if not Config.UseTarget then return end -- /tow and the radial menu still work
    while GetResourceState('vanta-target') ~= 'started' do Wait(100) end
    local models = {}
    for name in pairs(C.Tow.Flatbeds) do models[#models + 1] = name end
    exports['vanta-target']:AddTargetModel(models, {
        options = { {
            icon = 'fas fa-truck-ramp-box',
            label = Lang:t('commands.tow'),
            action = function() CreateThread(tow) end,
            canInteract = function() return IsMechanic() and OnDuty end,
        } },
        distance = 4.0,
    })
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    clearBlips()
    for _, rope in pairs(ropeVisuals) do DeleteRope(rope) end
end)

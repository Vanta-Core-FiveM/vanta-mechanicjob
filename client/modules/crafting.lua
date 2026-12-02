-- Parts crafting and shop equipment on the client: the bench page, the lift controls, the car jack and
-- the engine hoist, plus the tool animations other Work() jobs get when they're done on that equipment.
-- The client only asks and draws: the server picks recipes, times, lift heights and who may do what.

-- ── Tool animations (picked through WorkAnimHooks in client/main.lua's Work()) ──
local WRENCH = { model = 'prop_tool_wrench', bone = 28422, coords = vec3(0.06, 0.01, -0.02), rotation = vec3(0.0, 0.0, 0.0) }
Anims.overhead = { anim = { dict = 'amb@prop_human_movie_bulb@base', clip = 'base', flags = 1 }, prop = WRENCH }
Anims.hoist = { anim = { dict = 'mini@repair', clip = 'fixing_a_ped', flags = 1 }, prop = WRENCH }
Anims.jack = { anim = { dict = 'amb@medic@standing@tendtodead@base', clip = 'base', flags = 1 } }
Anims.impact = { anim = { dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@', clip = 'machinic_loop_mechandplayer', flags = 1 },
    prop = { model = 'prop_tool_drill', bone = 57005, coords = vec3(0.12, 0.03, -0.02), rotation = vec3(-90.0, 0.0, 0.0) } }
Anims.weld = { anim = { dict = 'amb@world_human_welding@male@base', clip = 'base', flags = 1 },
    prop = { model = 'prop_weld_torch', bone = 28422, coords = vec3(0.0, 0.0, 0.0), rotation = vec3(0.0, 0.0, 0.0) } }

local function liftState(id) return GlobalState['mechLift:' .. id] end

--- The lift id a vehicle is up on (all the way), if any.
local function raisedLift(vehicle)
    local netId = NetworkGetNetworkIdFromEntity(vehicle)
    for shop, eq in pairs(Config.ShopEquipment) do
        for i in ipairs(eq.lifts or {}) do
            local s = liftState(('%s:%d'):format(shop, i))
            if s and s.state == 'up' and s.netId == netId then return true end
        end
    end
    return false
end

local function nearHoist(vehicle)
    local here = GetEntityCoords(vehicle)
    for _, eq in pairs(Config.ShopEquipment) do
        if eq.hoist and #(here - vector3(eq.hoist.x, eq.hoist.y, eq.hoist.z)) <= Config.Hoist.Radius then return true end
    end
    return false
end

WorkAnimHooks[#WorkAnimHooks + 1] = function(kind, vehicle, data, opts)
    if kind == 'jack' or kind == 'unjack' then return 'jack' end
    local anim = opts.anim
    if (anim == 'under' or anim == 'tire') and raisedLift(vehicle) then return 'overhead' end
    if kind == 'tier' and data.part == 'engine' and nearHoist(vehicle) then return 'hoist' end
    if anim == 'tire' and Entity(vehicle).state.mechJack ~= nil then return 'impact' end
end

-- ── Props: benches and hoists (local objects; every client draws its own) ──

local objects = {}

local function spawnProp(model, spot, offsetZ)
    if not model or not IsModelInCdimage(joaat(model)) then return nil end
    local hash = Util.LoadModel(model)
    if not hash then return nil end
    local obj = CreateObject(hash, spot.x, spot.y, spot.z + (offsetZ or 0.0), false, false, false)
    SetEntityHeading(obj, spot.w or 0.0)
    if not offsetZ then PlaceObjectOnGroundProperly(obj) end
    FreezeEntityPosition(obj, true)
    SetModelAsNoLongerNeeded(hash)
    objects[#objects + 1] = obj
    return obj
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, obj in ipairs(objects) do if DoesEntityExist(obj) then DeleteEntity(obj) end end
end)

-- ── The bench ──────────────────────────────────────────────────────────────

local benchShop = nil -- the shop whose bench page is open

local function canUseShop(shop)
    if Config.Crafting.RequireJob then return HasShop(shop) end
    return true
end

local function openBench(shop)
    local info = Core.Functions.TriggerCallback('vanta-mechanicjob:server:CraftingInfo', shop)
    if not info then return Util.Notify(Lang:t('error.cant_do'), 'error') end
    benchShop = shop
    Util.OpenModule('crafting', {
        title = Lang:t('crafting.bench'),
        recipes = info.recipes,
        skill = info.skill,
        maxAmount = info.maxAmount,
        toolkit = info.toolkit,
        text = {
            all = Lang:t('crafting.all'),
            tier = Lang:t('crafting.tier_parts'),
            service = Lang:t('crafting.service_parts'),
            tools = Lang:t('crafting.tools'),
            materials = Lang:t('crafting.materials_tab'),
            needs = Lang:t('crafting.materials'),
            time = Lang:t('crafting.time'),
            amount = Lang:t('crafting.amount'),
            craft = Lang:t('crafting.craft'),
            empty = Lang:t('crafting.empty'),
            level = Lang:t('crafting.level', { level = '%LEVEL%' }),
            locked = Lang:t('crafting.locked', { level = '%LEVEL%' }),
            xp = Lang:t('crafting.xp', { xp = '%XP%' }),
            yours = Lang:t('crafting.your_level', { level = (info.skill or {}).level or 0 }),
            noToolkit = not info.toolkit and Lang:t('crafting.no_toolkit') or nil,
        },
    }, function() benchShop = nil end)
end

RegisterNUICallback('crafting:craft', function(data, cb)
    cb('ok')
    local shop = benchShop
    benchShop = nil
    Util.CloseModule('crafting')
    if not shop or type(data) ~= 'table' then return end
    CreateThread(function()
        local job = Core.Functions.TriggerCallback('vanta-mechanicjob:server:CraftStart', shop, data.id, data.amount)
        if type(job) ~= 'table' or not tonumber(job.duration) then return end
        Util.Progress({
            name = 'vanta_mechanic_craft',
            label = Lang:t('crafting.crafting', { amount = job.amount, item = job.label }),
            duration = tonumber(job.duration),
            anim = Anims.weld.anim,
            prop = Anims.weld.prop,
            disableMovement = true,
            disableCarMovement = true,
        }, function()
            TriggerServerEvent('vanta-mechanicjob:server:CraftFinish')
        end, function()
            TriggerServerEvent('vanta-mechanicjob:server:CraftCancel')
        end)
    end)
end)

-- ── Lifts ──────────────────────────────────────────────────────────────────

local function toggleLift(id)
    local s = liftState(id)
    if s and (s.state == 'raising' or s.state == 'lowering') then return Util.Notify(Lang:t('crafting.lift_moving'), 'error') end
    TriggerServerEvent('vanta-mechanicjob:server:Lift', id, not s or s.state ~= 'up')
end

-- Platform props follow the server's lift height (smoothed locally between the server's updates).
local liftProps = {} -- [id] = { obj, spot, seq, startedAt }
CreateThread(function()
    if not Config.Lift.Model then return end
    for shop, eq in pairs(Config.ShopEquipment) do
        for i, spot in ipairs(eq.lifts or {}) do
            local obj = spawnProp(Config.Lift.Model, spot, 0.0)
            if obj then liftProps[('%s:%d'):format(shop, i)] = { obj = obj, spot = spot, seq = -1 } end
        end
    end
    while true do
        local busy = false
        for id, p in pairs(liftProps) do
            local s = liftState(id)
            if s then
                if s.seq ~= p.seq then p.seq, p.startedAt = s.seq, GetGameTimer() end
                local h = s.height or 0.0
                if (s.state == 'raising' or s.state == 'lowering') and (s.time or 0) > 0 then
                    local t = math.min(1.0, (GetGameTimer() - p.startedAt) / s.time)
                    h = s.from + (s.to - s.from) * t
                    busy = true
                end
                SetEntityCoords(p.obj, p.spot.x, p.spot.y, p.spot.z + h, false, false, false, false)
            end
        end
        Wait(busy and 0 or 250)
    end
end)

-- ── Car jack ───────────────────────────────────────────────────────────────

local function lowerJack(vehicle)
    if not vehicle or vehicle == 0 or Entity(vehicle).state.mechJack == nil then return end
    Work('unjack', vehicle, {}, { label = Lang:t('crafting.unjack'), anim = 'jack' })
end

RegisterNetEvent('vanta-mechanicjob:client:useJack', function()
    if IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    if Entity(vehicle).state.mechJack ~= nil then return lowerJack(vehicle) end
    local wheel = GetClosestWheel(vehicle)
    if not wheel then return Util.Notify(Lang:t('error.near_wheel'), 'error') end
    Work('jack', vehicle, { wheel = wheel }, { label = Lang:t('crafting.jack'), anim = 'jack' })
end)

-- Everyone draws the jack under a jacked wheel; the client that owns the car tilts it (that syncs).
local jackProps = {} -- [vehicle] = { obj, wheel }
local tilted = {}    -- [vehicle] = wheel, on the owner

local function tilt(vehicle, wheel)
    local left = wheel % 2 == 0            -- 0, 2, 4 are the left wheels
    local front = wheel <= 1               -- 0, 1 are the front
    local rot = GetEntityRotation(vehicle, 2)
    local d = Config.Jack.Tilt
    local pos = GetEntityCoords(vehicle)
    SetEntityCoordsNoOffset(vehicle, pos.x, pos.y, pos.z + Config.Jack.Lift / 2, false, false, false)
    SetEntityRotation(vehicle, rot.x + (front and d or -d), rot.y + (left and -d or d), rot.z, 2, true)
end

CreateThread(function()
    while true do
        local here = GetEntityCoords(PlayerPedId())
        local seen = {}
        for _, vehicle in ipairs(GetGamePool('CVehicle')) do
            local wheel = #(here - GetEntityCoords(vehicle)) < 60.0 and Entity(vehicle).state.mechJack or nil
            if wheel ~= nil then
                seen[vehicle] = true
                local p = jackProps[vehicle]
                if not p or p.wheel ~= wheel then
                    if p and DoesEntityExist(p.obj) then DeleteEntity(p.obj) end
                    local bone = GetEntityBoneIndexByName(vehicle, Config.WheelBones[wheel] or '')
                    local at = bone ~= -1 and GetWorldPositionOfEntityBone(vehicle, bone) or GetEntityCoords(vehicle)
                    local hash = Config.Jack.Model and IsModelInCdimage(joaat(Config.Jack.Model)) and Util.LoadModel(Config.Jack.Model)
                    local obj = hash and CreateObject(hash, at.x, at.y, at.z - 0.3, false, false, false) or 0
                    if obj ~= 0 then
                        PlaceObjectOnGroundProperly(obj)
                        FreezeEntityPosition(obj, true)
                        SetModelAsNoLongerNeeded(hash)
                    end
                    jackProps[vehicle] = { obj = obj, wheel = wheel }
                end
                if NetworkHasControlOfEntity(vehicle) and tilted[vehicle] ~= wheel then
                    tilted[vehicle] = wheel
                    tilt(vehicle, wheel)
                end
            end
        end
        for vehicle, p in pairs(jackProps) do
            if not seen[vehicle] then
                if DoesEntityExist(p.obj) then DeleteEntity(p.obj) end
                jackProps[vehicle] = nil
                if tilted[vehicle] and DoesEntityExist(vehicle) and NetworkHasControlOfEntity(vehicle) then
                    SetVehicleOnGroundProperly(vehicle)
                end
                tilted[vehicle] = nil
            end
        end
        Wait(500)
    end
end)

-- [E] prompt to lower a jacked car you're next to (the jack isn't in your pockets while it's under a car)
local nearJacked = nil
CreateThread(function()
    while true do
        local ped = PlayerPedId()
        local found = nil
        if not IsPedInAnyVehicle(ped, false) then
            local here = GetEntityCoords(ped)
            for vehicle in pairs(jackProps) do
                if DoesEntityExist(vehicle) and #(here - GetEntityCoords(vehicle)) < 3.0 then found = vehicle break end
            end
        end
        if found ~= nearJacked then
            nearJacked = found
            if found and not Config.UseTarget then exports['vanta-core']:DrawText(Lang:t('crafting.text_unjack'), 'left')
            elseif not Config.UseTarget then exports['vanta-core']:HideText() end
        end
        if nearJacked and not Config.UseTarget then
            if IsControlJustPressed(0, 38) then
                local v = nearJacked
                CreateThread(function() lowerJack(v) end)
            end
            Wait(0)
        else
            Wait(nearJacked and 0 or 500)
        end
    end
end)

-- ── Shop points: bench and lift controls (target, or [E] prompts) ──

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

local function zone(center, size, shop, text, action)
    Zones.AddBox(vector3(center.x, center.y, center.z), size, size, { minZ = center.z - 2, maxZ = center.z + 2 }, function()
        if not canUseShop(shop) then return end
        prompt = action
        exports['vanta-core']:DrawText(text, 'left')
    end, function()
        prompt = nil
        exports['vanta-core']:HideText()
    end)
end

local targets = {}
local function target(name, center, size, shop, options, distance)
    for _, o in ipairs(options) do
        local extra = o.canInteract
        o.canInteract = function() return canUseShop(shop) and (not extra or extra()) end
        local fn = o.run
        o.action = function() CreateThread(fn) end
        o.run = nil
    end
    exports['vanta-target']:AddBoxZone(name, vector3(center.x, center.y, center.z), size, size,
        { name = name, heading = center.w or 0.0, minZ = center.z - 2, maxZ = center.z + 2 }, { options = options, distance = distance or 2.0 })
    targets[#targets + 1] = name
end

CreateThread(function()
    for _, eq in pairs(Config.ShopEquipment) do
        if eq.bench then spawnProp(Config.Crafting.BenchModel, eq.bench) end
        if eq.hoist then spawnProp(Config.Hoist.Model, eq.hoist) end
    end

    if Config.UseTarget then while GetResourceState('vanta-target') ~= 'started' do Wait(100) end end
    for shop, eq in pairs(Config.ShopEquipment) do
        if Config.Shops[shop] then
            if eq.bench then
                local open = function() openBench(shop) end
                if Config.UseTarget then
                    target('vanta_mech_bench_' .. shop, eq.bench, 1.5, shop, { { icon = 'fas fa-screwdriver-wrench', label = Lang:t('crafting.open_bench'), run = open } })
                else
                    zone(eq.bench, 2.0, shop, Lang:t('crafting.text_bench'), open)
                end
            end
            for i, spot in ipairs(eq.lifts or {}) do
                local id = ('%s:%d'):format(shop, i)
                local run = function() toggleLift(id) end
                local isUp = function() local s = liftState(id) return s ~= nil and s.state == 'up' end
                if Config.UseTarget then
                    target('vanta_mech_lift_' .. id, spot, 4.0, shop, {
                        { icon = 'fas fa-arrow-up', label = Lang:t('crafting.raise'), run = run, canInteract = function() return not isUp() end },
                        { icon = 'fas fa-arrow-down', label = Lang:t('crafting.lower'), run = run, canInteract = isUp },
                    }, Config.Lift.ControlDistance)
                else
                    zone(spot, 5.0, shop, Lang:t('crafting.text_lift'), run)
                end
            end
        end
    end

    if Config.UseTarget then
        pcall(function()
            exports['vanta-target']:AddGlobalVehicle({
                options = { {
                    icon = 'fas fa-car-side',
                    label = Lang:t('crafting.unjack'),
                    action = function(entity) CreateThread(function() lowerJack(entity) end) end,
                    canInteract = function(entity) return Entity(entity).state.mechJack ~= nil end,
                } },
                distance = 3.0,
            })
        end)
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not Config.UseTarget then return end
    pcall(function()
        for _, name in ipairs(targets) do exports['vanta-target']:RemoveZone(name) end
        exports['vanta-target']:RemoveGlobalVehicle(Lang:t('crafting.unjack'))
    end)
end)

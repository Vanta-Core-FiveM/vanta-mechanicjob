-- Customs on the client: the customs menu (live preview on your own car while you browse, put back when
-- you close it), the mechanic's install, dyno runs and stance. Nothing here is kept: the preview is only
-- local, and the real changes come from the server (Apply event / the 'mechStance' state bag).

local C = Config.Customs
local P = C.Prices

local function byLabel(list, label)
    for _, v in ipairs(list) do if v.label == label then return v end end
end

local function driven()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 or GetPedInVehicleSeat(vehicle, -1) ~= ped then return nil end
    return vehicle
end

local function modLabel(vehicle, slot, index)
    if index == -1 then return Lang:t('customs.stock') end
    if slot == 14 then return Config.HornLabels[index] or ('%s %d'):format(Lang:t('menu.option'), index + 1) end
    local text = GetModTextLabel(vehicle, slot, index)
    local label = text and GetLabelText(text)
    if not label or label == 'NULL' or label == '' then return ('%s %d'):format(Lang:t('menu.option'), index + 1) end
    return label
end

-- ── Live preview ───────────────────────────────────────────────────────────

local FINISHES = { metallic = 0, matte = 12, chrome = 120 }

local function hexRgb(hex)
    if type(hex) ~= 'string' or not hex:match('^%x%x%x%x%x%x$') then return nil end
    return tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
end

local function paintSection(vehicle, section, entry)
    local primary, secondary = GetVehicleColours(vehicle)
    local pearl, wheel = GetVehicleExtraColours(vehicle)
    if section == 'primary' or section == 'secondary' then
        local r, g, b = hexRgb(entry.hex)
        if entry.id then
            if section == 'primary' then ClearVehicleCustomPrimaryColour(vehicle) SetVehicleColours(vehicle, entry.id, secondary)
            else ClearVehicleCustomSecondaryColour(vehicle) SetVehicleColours(vehicle, primary, entry.id) end
        elseif r then
            if section == 'primary' then SetVehicleCustomPrimaryColour(vehicle, r, g, b) else SetVehicleCustomSecondaryColour(vehicle, r, g, b) end
        end
    elseif entry.id and section == 'pearlescent' then SetVehicleExtraColours(vehicle, entry.id, wheel)
    elseif entry.id and section == 'wheel' then SetVehicleExtraColours(vehicle, pearl, entry.id) end
end

--- Shows one option on the car (locally). Same shapes the server checks.
local function previewChange(vehicle, change)
    local d = type(change) == 'table' and type(change.data) == 'table' and change.data or {}
    local cat = change and change.cat
    if cat == 'exterior' or cat == 'interior' then
        SetVehicleMod(vehicle, tonumber(d.modType) or 0, tonumber(d.index) or -1, false)
    elseif cat == 'wheels' then
        SetVehicleWheelType(vehicle, tonumber(d.wheelType) or 0)
        SetVehicleMod(vehicle, 23, tonumber(d.index) or -1, false)
        if tonumber(d.wheelType) == 6 then SetVehicleMod(vehicle, 24, tonumber(d.index) or -1, false) end
    elseif cat == 'smoke' then
        ToggleVehicleMod(vehicle, 20, d.enabled ~= false)
        local s = byLabel(Config.TyreSmoke, d.preset)
        if s then SetVehicleTyreSmokeColor(vehicle, s.r, s.g, s.b) end
    elseif cat == 'neons' then
        local color = byLabel(Config.NeonColors, d.color)
        if color then SetVehicleNeonLightsColour(vehicle, color.r, color.g, color.b) end
        SetVehicleNeonLightEnabled(vehicle, 0, d.left == true)
        SetVehicleNeonLightEnabled(vehicle, 1, d.right == true)
        SetVehicleNeonLightEnabled(vehicle, 2, d.front == true)
        SetVehicleNeonLightEnabled(vehicle, 3, d.back == true)
    elseif cat == 'xenons' then
        ToggleVehicleMod(vehicle, 22, d.enabled ~= false)
        if d.enabled ~= false then SetVehicleXenonLightsColor(vehicle, (tonumber(d.id) or -1) == -1 and 255 or tonumber(d.id)) end
    elseif cat == 'tint' then
        SetVehicleWindowTint(vehicle, tonumber(d.id) or 0)
    elseif cat == 'plate' then
        SetVehicleNumberPlateTextIndex(vehicle, tonumber(d.id) or 0)
    elseif cat == 'paint' then
        if d.mode == 'custom' and type(d.color) == 'table' then
            local r, g, b = tonumber(d.color.r) or 0, tonumber(d.color.g) or 0, tonumber(d.color.b) or 0
            local primary, secondary = GetVehicleColours(vehicle)
            local finish = FINISHES[d.finish] or 0
            if d.section == 'primary' then
                SetVehicleColours(vehicle, finish, secondary)
                SetVehicleCustomPrimaryColour(vehicle, r, g, b)
            else
                SetVehicleColours(vehicle, primary, finish)
                SetVehicleCustomSecondaryColour(vehicle, r, g, b)
            end
        else
            local list = Config.Paints[d.category] or {}
            for _, section in ipairs({ 'primary', 'secondary', 'pearlescent', 'wheel' }) do
                local entry = list[tonumber(d[section]) or 0]
                if entry then paintSection(vehicle, section, entry) end
            end
        end
    end
end

-- ── The customs menu ───────────────────────────────────────────────────────

local session = nil -- { vehicle, snapshot }

--- Puts the car back the way it was before browsing.
local function revert()
    local s = session
    if not s or not DoesEntityExist(s.vehicle) then return end
    local props = s.snapshot
    if type(props.color1) == 'number' then ClearVehicleCustomPrimaryColour(s.vehicle) end
    if type(props.color2) == 'number' then ClearVehicleCustomSecondaryColour(s.vehicle) end
    Core.Functions.SetVehicleProperties(s.vehicle, props)
    -- SetVehicleProperties skips toggles that are off
    ToggleVehicleMod(s.vehicle, 20, props.modSmokeEnabled == true)
    ToggleVehicleMod(s.vehicle, 22, props.modXenon == true)
end

local function endSession()
    revert()
    if session then FreezeEntityPosition(session.vehicle, false) end
    session = nil
    TriggerServerEvent('vanta-mechanicjob:server:CustomsClose')
end

local function countMods(vehicle)
    local counts = { mods = {}, wheels = {} }
    for _, list in ipairs({ Config.ExteriorCategories, Config.InteriorCategories }) do
        for _, cat in ipairs(list) do counts.mods[cat.id] = GetNumVehicleMods(vehicle, cat.id) end
    end
    local wheelType = GetVehicleWheelType(vehicle)
    for _, w in ipairs(Config.WheelCategories) do
        SetVehicleWheelType(vehicle, w.id)
        counts.wheels[w.id] = GetNumVehicleMods(vehicle, 23)
    end
    SetVehicleWheelType(vehicle, wheelType)
    return counts
end

local function option(label, price, cat, data, installed)
    return { label = label, price = price, change = { cat = cat, data = data }, installed = installed or nil }
end

local function modGroups(vehicle, list, kind, counts)
    local groups = {}
    for _, cat in ipairs(list) do
        local n = counts.mods[cat.id] or 0
        if n > 0 then
            local current = GetVehicleMod(vehicle, cat.id)
            local price = P.slots[cat.id] or P[kind]
            local options = {}
            for index = -1, n - 1 do
                options[#options + 1] = option(modLabel(vehicle, cat.id, index), price, kind, { modType = cat.id, index = index }, index == current)
            end
            groups[#groups + 1] = { key = 'mod:' .. cat.id, label = cat.label, options = options }
        end
    end
    return groups
end

local function wheelGroups(vehicle, counts)
    local groups = {}
    local wheelType, current = GetVehicleWheelType(vehicle), GetVehicleMod(vehicle, 23)
    for _, w in ipairs(Config.WheelCategories) do
        local n = counts.wheels[w.id] or 0
        if n > 0 then
            SetVehicleWheelType(vehicle, w.id) -- (the rim names depend on the type)
            local options = {}
            for index = -1, n - 1 do
                options[#options + 1] = option(modLabel(vehicle, 23, index), P.wheels, 'wheels', { wheelType = w.id, index = index }, w.id == wheelType and index == current)
            end
            groups[#groups + 1] = { key = 'wheels', label = w.label, options = options }
        end
    end
    SetVehicleWheelType(vehicle, wheelType)
    local smoke = { option(Lang:t('customs.off'), P.smoke, 'smoke', { enabled = false }) }
    for _, s in ipairs(Config.TyreSmoke) do smoke[#smoke + 1] = option(s.label, P.smoke, 'smoke', { enabled = true, preset = s.label }) end
    groups[#groups + 1] = { key = 'smoke', label = Lang:t('customs.smoke'), options = smoke }
    return groups
end

local function lightGroups(vehicle)
    local neons = { option(Lang:t('customs.off'), P.neons, 'neons', { color = Config.NeonColors[1].label, left = false, right = false, front = false, back = false }) }
    for _, c in ipairs(Config.NeonColors) do
        neons[#neons + 1] = option(c.label, P.neons, 'neons', { color = c.label, left = true, right = true, front = true, back = true })
    end
    local xenons = { option(Lang:t('customs.off'), P.xenons, 'xenons', { enabled = false }) }
    for _, x in ipairs(Config.Xenon) do xenons[#xenons + 1] = option(x.label, P.xenons, 'xenons', { enabled = true, id = x.id }) end
    local tint, current = {}, GetVehicleWindowTint(vehicle)
    for _, t in ipairs(Config.WindowTints) do tint[#tint + 1] = option(t.label, P.tint, 'tint', { id = t.id }, t.id == current) end
    local plates, plate = {}, GetVehicleNumberPlateTextIndex(vehicle)
    for _, p in ipairs(Config.PlateIndexes) do plates[#plates + 1] = option(p.label, P.plate, 'plate', { id = p.id }, p.id == plate) end
    return {
        { key = 'neons', label = Lang:t('customs.neons'), options = neons },
        { key = 'xenons', label = Lang:t('customs.xenons'), options = xenons },
        { key = 'tint', label = Lang:t('customs.tint'), options = tint },
        { key = 'plate', label = Lang:t('customs.plate'), options = plates },
    }
end

local SECTIONS = { primary = 'customs.primary', secondary = 'customs.secondary', pearlescent = 'customs.pearlescent', wheel = 'customs.wheel_color' }

local function paintGroups()
    local names = {}
    for name in pairs(Config.Paints) do names[#names + 1] = name end
    table.sort(names)
    local groups = {}
    for _, section in ipairs({ 'primary', 'secondary', 'pearlescent', 'wheel' }) do
        local sectionLabel = Lang:t(SECTIONS[section])
        if section == 'primary' or section == 'secondary' then
            groups[#groups + 1] = { key = 'paint:' .. section, label = sectionLabel .. ' · ' .. Lang:t('customs.custom'), custom = section, price = P.paint }
        end
        for _, name in ipairs(names) do
            local options = {}
            for i, entry in ipairs(Config.Paints[name]) do
                -- pearlescent and wheel colours can only be paint indexes (the server refuses the others)
                if entry.id or section == 'primary' or section == 'secondary' then
                    options[#options + 1] = option(entry.label, P.paint, 'paint', { mode = 'preset', category = name, [section] = i })
                    options[#options].hex = entry.hex
                end
            end
            if #options > 0 then groups[#groups + 1] = { key = 'paint:' .. section, label = sectionLabel .. ' · ' .. name, options = options } end
        end
    end
    return groups
end

local function categories(vehicle, counts)
    local list = {
        { id = 'exterior', label = Lang:t('customs.exterior'), groups = modGroups(vehicle, Config.ExteriorCategories, 'exterior', counts) },
        { id = 'interior', label = Lang:t('customs.interior'), groups = modGroups(vehicle, Config.InteriorCategories, 'interior', counts) },
        { id = 'wheels', label = Lang:t('customs.wheels'), groups = wheelGroups(vehicle, counts) },
        { id = 'paint', label = Lang:t('customs.paint'), groups = paintGroups() },
        { id = 'lights', label = Lang:t('customs.neons') .. ' / ' .. Lang:t('customs.tint'), groups = lightGroups(vehicle) },
    }
    local out = {}
    for _, cat in ipairs(list) do if #cat.groups > 0 then out[#out + 1] = cat end end
    return out
end

local function texts(keys)
    local t = {}
    for _, k in ipairs(keys) do t[k] = Lang:t('customs.' .. k) end
    return t
end

local MENU_TEXT = { 'cart', 'empty', 'total', 'quote', 'quote_note', 'accept', 'pay_bank', 'pay_invoice', 'cancel', 'reset', 'use',
    'installed', 'accel', 'top', 'dyno_before', 'dyno_after', 'dyno_latest', 'dyno_none', 'order_title', 'install' }

local function openCustoms(vehicle)
    if session then return end
    SetVehicleModKit(vehicle, 0)
    local snapshot = Core.Functions.GetVehicleProperties(vehicle)
    local counts = countMods(vehicle)
    local info = Core.Functions.TriggerCallback('vanta-mechanicjob:server:CustomsOpen', NetworkGetNetworkIdFromEntity(vehicle), counts)
    if not info then return end
    session = { vehicle = vehicle, snapshot = snapshot }
    FreezeEntityPosition(vehicle, true)
    Util.OpenModule('customs', {
        view = 'menu',
        title = Lang:t('customs.title'),
        plate = info.plate,
        dyno = info.dyno,
        order = info.order,
        payment = C.Payment,
        categories = categories(vehicle, counts),
        text = texts(MENU_TEXT),
    }, endSession)
end

local function changesOf(data)
    local list = type(data) == 'table' and type(data.changes) == 'table' and data.changes or {}
    local out = {}
    for i = 1, math.min(#list, C.MaxChanges) do
        if type(list[i]) == 'table' then out[#out + 1] = list[i] end
    end
    return out
end

RegisterNUICallback('customs:preview', function(data, cb)
    cb('ok')
    if not session or not DoesEntityExist(session.vehicle) then return end
    revert()
    for _, change in ipairs(changesOf(data)) do previewChange(session.vehicle, change) end
end)

RegisterNUICallback('customs:quote', function(data, cb)
    cb('ok')
    if not session then return end
    local quote = Core.Functions.TriggerCallback('vanta-mechanicjob:server:CustomsQuote', changesOf(data))
    Util.ModuleUi('customs', 'quote', quote or { error = true })
end)

RegisterNUICallback('customs:accept', function(data, cb)
    cb('ok')
    if not session or type(data) ~= 'table' then return end
    local ok = Core.Functions.TriggerCallback('vanta-mechanicjob:server:CustomsAccept', data.id, data.total, data.method)
    if ok then
        Util.CloseModule('customs')
        endSession()
    else
        Util.ModuleUi('customs', 'quote', { error = true })
    end
end)

-- ── The mechanic's side: install the order on the car next to you ──────────

local orderVehicle = nil

local function openOrder()
    if not IsMechanic() or not OnDuty then return Util.Notify(Lang:t('error.not_mechanic'), 'error') end
    local vehicle = ClosestVehicle(Config.WorkDistance)
    if not vehicle then return end
    local order = Core.Functions.TriggerCallback('vanta-mechanicjob:server:CustomsOrder', NetworkGetNetworkIdFromEntity(vehicle))
    if not order then return Util.Notify(Lang:t('customs.order_none'), 'error') end
    orderVehicle = vehicle
    order.view = 'order'
    order.title = Lang:t('customs.order_title', { plate = order.plate })
    order.text = texts(MENU_TEXT)
    Util.OpenModule('customs', order, function() orderVehicle = nil end)
end

RegisterNUICallback('customs:install', function(data, cb)
    cb('ok')
    local vehicle = orderVehicle
    orderVehicle = nil
    Util.CloseModule('customs')
    if not vehicle or not DoesEntityExist(vehicle) or type(data) ~= 'table' then return end
    CreateThread(function()
        Work('customs', vehicle, { quote = data.id }, { label = Lang:t('customs.installing'), anim = 'hood' })
    end)
end)

-- ── Dyno ───────────────────────────────────────────────────────────────────

local dynoBusy = false
local stanceVehicle = nil

local function showDyno(dyno)
    Util.ModuleUi('customs', 'open', { view = 'dyno', title = Lang:t('customs.dyno_title'), dyno = dyno, text = texts(MENU_TEXT) })
    SetTimeout(10000, function() if not session and not orderVehicle and not stanceVehicle then Util.ModuleUi('customs', 'close') end end)
end

local function dynoRun()
    local vehicle = driven()
    if not vehicle then return Util.Notify(Lang:t('error.not_driving'), 'error') end
    if dynoBusy then return end
    local duration = Core.Functions.TriggerCallback('vanta-mechanicjob:server:DynoStart', NetworkGetNetworkIdFromEntity(vehicle))
    if not duration then return end
    dynoBusy = true
    Util.Notify(Lang:t('customs.dyno_start'), 'primary')
    local start, top, accel, shown = GetGameTimer(), 0.0, nil, -1
    while GetGameTimer() - start < duration do
        local t = GetGameTimer() - start
        local v = GetEntitySpeed(vehicle)
        if v > top then top = v end
        if not accel and v >= C.Dyno.Target then accel = t / 1000 end
        if t // 200 ~= shown then
            shown = t // 200
            exports['vanta-core']:DrawText(Lang:t('customs.dyno_go', { seconds = math.ceil((duration - t) / 1000), speed = math.floor(v * 3.6) }), 'left')
        end
        Wait(0)
    end
    exports['vanta-core']:HideText()
    local dyno = Core.Functions.TriggerCallback('vanta-mechanicjob:server:DynoFinish', { top = top, accel = accel })
    dynoBusy = false
    if not dyno or not dyno.last then return end
    Util.Notify(Lang:t('customs.dyno_done', { accel = dyno.last.accel and ('%.2fs'):format(dyno.last.accel) or '-', top = math.floor(dyno.last.top * 3.6) }), 'success')
    showDyno(dyno)
end

-- ── Drive-in spots ([E] prompts: they're used from inside the car, where target doesn't work) ─────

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

local function spot(center, size, text, action)
    Zones.AddBox(center, size, size, { minZ = center.z - 3, maxZ = center.z + 4 }, function()
        prompt = action
        exports['vanta-core']:DrawText(text, 'left')
    end, function()
        prompt = nil
        exports['vanta-core']:HideText()
    end)
end

-- Target (default): an on-duty mechanic on foot installs a paid order on the car at the menu spot.
local targetZones = {}
CreateThread(function()
    if not Config.UseTarget then return end
    while GetResourceState('vanta-target') ~= 'started' do Wait(100) end
    for name, s in pairs(C.Shops) do
        if Config.Shops[name] then
            local zone = 'mech_customs_' .. name
            exports['vanta-target']:AddBoxZone(zone, vector3(s.menu.x, s.menu.y, s.menu.z), C.MenuRadius * 2, C.MenuRadius * 2,
                { name = zone, heading = s.menu.w or 0.0, minZ = s.menu.z - 2, maxZ = s.menu.z + 3 }, {
                    options = { {
                        icon = 'fas fa-paint-roller', label = Lang:t('customs.target_order'),
                        canInteract = function() return IsMechanic() and OnDuty and not IsPedInAnyVehicle(PlayerPedId(), false) end,
                        action = function() CreateThread(openOrder) end,
                    } },
                    distance = 3.0,
                })
            targetZones[#targetZones + 1] = zone
        end
    end
end)

CreateThread(function()
    for name, s in pairs(C.Shops) do
        if Config.Shops[name] then
            -- [E] from the driver's seat opens the menu; on foot it's the mechanic's install (the fallback
            -- when target is off: with target, mechanics use the target option below)
            spot(s.menu, C.MenuRadius * 1.5, Lang:t('customs.open'), function()
                local vehicle = driven()
                if vehicle then openCustoms(vehicle) elseif not Config.UseTarget then openOrder() end
            end)
            spot(s.dyno, C.Dyno.Radius * 1.5, Lang:t('customs.dyno_prompt'), dynoRun)
        end
    end
end)

-- ── Stance ─────────────────────────────────────────────────────────────────

local FIELDS = { 'height', 'camberFront', 'camberRear', 'offsetFront', 'offsetRear' }
local ZERO = { height = 0.0, camberFront = 0.0, camberRear = 0.0, offsetFront = 0.0, offsetRear = 0.0 }
local stancePreview = {} -- [vehicle] = values while the stance page is open
local defaults = {}      -- [vehicle] = { x = { [wheel] = stock x offset }, height = last height set }
local active = {}        -- stanced vehicles close by

--- Values within the limits (whatever a state bag holds), or nil.
local function clampStance(v)
    if type(v) ~= 'table' then return nil end
    local out = {}
    for _, k in ipairs(FIELDS) do
        local lim = C.Stance.Limits[k]
        local n = tonumber(v[k]) or 0.0
        if n ~= n then n = 0.0 end
        out[k] = math.max(lim[1], math.min(lim[2], n)) + 0.0
    end
    return out
end

local function applyStance(vehicle)
    if not DoesEntityExist(vehicle) then return end
    local values = clampStance(stancePreview[vehicle] or (NetworkGetEntityIsNetworked(vehicle) and Entity(vehicle).state.mechStance))
    local d = defaults[vehicle]
    if not d then
        if not values then return end
        d = { x = {} }
        for i = 0, GetVehicleNumberOfWheels(vehicle) - 1 do d.x[i] = GetVehicleWheelXOffset(vehicle, i) end
        defaults[vehicle] = d
    end
    local v = values or ZERO
    if d.height ~= v.height then
        SetVehicleSuspensionHeight(vehicle, v.height)
        d.height = v.height
    end
    for i, x in pairs(d.x) do
        local front, left = i < 2, i % 2 == 0
        local offset = front and v.offsetFront or v.offsetRear
        local camber = math.rad(front and v.camberFront or v.camberRear)
        SetVehicleWheelXOffset(vehicle, i, left and x - offset or x + offset)
        SetVehicleWheelYRotation(vehicle, i, left and camber or -camber)
    end
    if not values then defaults[vehicle] = nil end -- back to stock: stop drawing it
end

-- Which stanced vehicles are close (once a second), so cars get their stance as they stream in
CreateThread(function()
    while true do
        local here = GetEntityCoords(PlayerPedId())
        local list = {}
        for _, vehicle in ipairs(GetGamePool('CVehicle')) do
            if (stancePreview[vehicle] or defaults[vehicle] or (NetworkGetEntityIsNetworked(vehicle) and Entity(vehicle).state.mechStance))
                and #(GetEntityCoords(vehicle) - here) <= C.Stance.Distance then
                list[#list + 1] = vehicle
            end
        end
        active = list
        for vehicle in pairs(defaults) do if not DoesEntityExist(vehicle) then defaults[vehicle] = nil end end
        Wait(1000)
    end
end)

-- Wheel offset and camber don't stay put on their own, so they're drawn every frame
CreateThread(function()
    while true do
        if #active == 0 then
            Wait(500)
        else
            for i = 1, #active do applyStance(active[i]) end
            Wait(0)
        end
    end
end)

RegisterNetEvent('vanta-mechanicjob:client:Stance', function()
    if IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    local info = Core.Functions.TriggerCallback('vanta-mechanicjob:server:StanceInfo', NetworkGetNetworkIdFromEntity(vehicle))
    if not info then return end
    stanceVehicle = vehicle
    local fields = {}
    local labels = { height = 'height', camberFront = 'camber_front', camberRear = 'camber_rear', offsetFront = 'offset_front', offsetRear = 'offset_rear' }
    local current = clampStance(info.stance) or ZERO
    for i, k in ipairs(FIELDS) do
        local lim = C.Stance.Limits[k]
        fields[i] = { name = k, label = Lang:t('customs.' .. labels[k]), min = lim[1], max = lim[2], value = current[k], unit = k:find('camber') and '°' or 'm' }
    end
    Util.OpenModule('customs', {
        view = 'stance', title = Lang:t('customs.stance_title'), plate = info.plate, fields = fields,
        text = { apply = Lang:t('customs.apply'), reset = Lang:t('customs.reset'), cancel = Lang:t('customs.cancel') },
    }, function()
        stancePreview[vehicle] = nil
        stanceVehicle = nil
    end)
end)

RegisterNUICallback('customs:stancePreview', function(data, cb)
    cb('ok')
    if stanceVehicle and DoesEntityExist(stanceVehicle) then stancePreview[stanceVehicle] = clampStance(data) end
end)

RegisterNUICallback('customs:stanceApply', function(data, cb)
    cb('ok')
    local vehicle = stanceVehicle
    stanceVehicle = nil
    Util.CloseModule('customs')
    if not vehicle or not DoesEntityExist(vehicle) then return end
    stancePreview[vehicle] = nil
    local values = clampStance(data)
    if not values then return end
    CreateThread(function()
        Work('stance', vehicle, values, { label = Lang:t('customs.adjusting'), anim = 'under' })
    end)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    if session then revert() FreezeEntityPosition(session.vehicle, false) end
    if Config.UseTarget and GetResourceState('vanta-target') == 'started' then
        for _, zone in ipairs(targetZones) do exports['vanta-target']:RemoveZone(zone) end
    end
end)

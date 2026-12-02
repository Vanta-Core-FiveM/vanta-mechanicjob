-- Cosmetic kits (interior, exterior, wheels and tyre smoke, neons, xenons, window tint, plates) and the
-- paint booth. A kit is unpacked through the server (which takes it), then its menu stays open for that
-- vehicle: every pick is sent to the server, which checks it against the config lists, applies it and saves it.

local cosmeticVehicle, cosmeticItem = nil, nil

local function HexToRGB(hex)
    if type(hex) ~= 'string' then return nil end
    hex = hex:gsub('#', '')
    if not hex:match('^%x%x%x%x%x%x$') then return nil end
    return { r = tonumber(hex:sub(1, 2), 16), g = tonumber(hex:sub(3, 4), 16), b = tonumber(hex:sub(5, 6), 16) }
end

local function send(change) TriggerServerEvent('vanta-mechanicjob:server:Cosmetic', change) end

local function done()
    cosmeticVehicle, cosmeticItem = nil, nil
    TriggerServerEvent('vanta-mechanicjob:server:EndCosmetic')
end

local function modLabel(vehicle, slot, index)
    if slot == 14 then return Config.HornLabels[index] or Lang:t('menu.unknown') end
    local text = GetModTextLabel(vehicle, slot, index)
    local label = text and GetLabelText(text)
    if not label or label == 'NULL' or label == '' then return ('%s %d'):format(Lang:t('menu.option'), index + 1) end
    return label
end

-- ── Mod lists (interior, exterior, wheels) ─────────────────────────────────

local OpenCategories

local function modList(vehicle, slot, title, back, extra)
    local items, values = { { label = Lang:t('menu.back') } }, { false }
    local current = GetVehicleMod(vehicle, slot)
    for index = -1, GetNumVehicleMods(vehicle, slot) - 1 do
        items[#items + 1] = { label = index == -1 and Lang:t('menu.stock') or modLabel(vehicle, slot, index), sub = index == current and Lang:t('menu.installed') or nil }
        values[#items] = index
    end
    OpenMenu(title, items, function(i)
        if not values[i] then return back() end
        local change = { modType = slot, index = values[i] }
        for k, v in pairs(extra or {}) do change[k] = v end
        send(change)
        Wait(400) -- let the change land before the list is redrawn
        if slot == 14 then StartVehicleHorn(vehicle, 2000, 0, false) end
        modList(vehicle, slot, title, back, extra)
    end, done)
end

local function categoryMenu(vehicle, title, categories)
    local items, slots = {}, {}
    for _, cat in ipairs(categories) do
        if GetNumVehicleMods(vehicle, cat.id) > 0 then
            items[#items + 1] = { label = cat.label }
            slots[#items] = cat
        end
    end
    if #items == 0 then
        done()
        return Util.Notify(Lang:t('error.no_mods'), 'error')
    end
    OpenMenu(title, items, function(i)
        local cat = slots[i]
        if cat then modList(vehicle, cat.id, cat.label, function() categoryMenu(vehicle, title, categories) end) end
    end, done)
end

-- ── Wheels and tyre smoke ──────────────────────────────────────────────────

local function wheelList(vehicle, cat, back)
    SetVehicleModKit(vehicle, 0)
    SetVehicleWheelType(vehicle, cat.id) -- (local preview only, so the list shows this type's rims)
    local items, values = { { label = Lang:t('menu.back') } }, { false }
    for index = -1, GetNumVehicleMods(vehicle, 23) - 1 do
        items[#items + 1] = { label = index == -1 and Lang:t('menu.stock') or modLabel(vehicle, 23, index) }
        values[#items] = index
    end
    OpenMenu(cat.label, items, function(i)
        if not values[i] then return back() end
        send({ kind = 'wheel', wheelType = cat.id, index = values[i] })
        Wait(400)
        wheelList(vehicle, cat, back)
    end, done)
end

local function tyreSmoke(back)
    local options = { { value = 'off', text = Lang:t('menu.disabled') }, { value = 'custom', text = Lang:t('menu.custom') } }
    for _, smoke in ipairs(Config.TyreSmoke) do options[#options + 1] = { value = smoke.label, text = smoke.label } end
    OpenForm(Lang:t('menu.tire_smoke'), {
        { name = 'preset', label = Lang:t('menu.standard'), type = 'select', options = options, value = Config.TyreSmoke[1].label },
        { name = 'color', label = Lang:t('menu.custom'), type = 'color', value = '#ffffff' },
    }, function(values)
        if values.preset == 'off' then
            send({ kind = 'smoke', enabled = false })
        elseif values.preset == 'custom' then
            local color = HexToRGB(values.color)
            if color then send({ kind = 'smoke', enabled = true, color = color }) end
        else
            send({ kind = 'smoke', enabled = true, preset = values.preset })
        end
        Wait(400)
        back()
    end, done)
end

local function wheels(vehicle)
    local items = { { label = Lang:t('menu.tire_smoke') } }
    for _, cat in ipairs(Config.WheelCategories) do items[#items + 1] = { label = cat.label } end
    OpenMenu(Lang:t('menu.wheels'), items, function(i)
        if i == 1 then return tyreSmoke(function() wheels(vehicle) end) end
        local cat = Config.WheelCategories[i - 1]
        if cat then wheelList(vehicle, cat, function() wheels(vehicle) end) end
    end, done)
end

-- ── Neons, xenons, tint, plates ────────────────────────────────────────────

local function onOff(name, label, on)
    return { name = name, label = label, type = 'radio', value = on and 'on' or 'off',
        options = { { value = 'on', text = Lang:t('menu.enabled') }, { value = 'off', text = Lang:t('menu.disabled') } } }
end

local function neons(vehicle)
    local options = {}
    for _, c in ipairs(Config.NeonColors) do options[#options + 1] = { value = c.label, text = c.label } end
    OpenForm(Lang:t('menu.neons'), {
        { name = 'color', label = Lang:t('menu.color'), type = 'select', options = options, value = Config.NeonColors[1].label },
        onOff('front', Lang:t('menu.front_toggle'), IsVehicleNeonLightEnabled(vehicle, 2)),
        onOff('back', Lang:t('menu.rear_toggle'), IsVehicleNeonLightEnabled(vehicle, 3)),
        onOff('left', Lang:t('menu.left_toggle'), IsVehicleNeonLightEnabled(vehicle, 0)),
        onOff('right', Lang:t('menu.right_toggle'), IsVehicleNeonLightEnabled(vehicle, 1)),
    }, function(v)
        send({ color = v.color, front = v.front == 'on', back = v.back == 'on', left = v.left == 'on', right = v.right == 'on' })
        done()
    end, done)
end

local function xenons()
    local options = { { value = 'off', text = Lang:t('menu.disabled') }, { value = 'custom', text = Lang:t('menu.custom') } }
    for _, x in ipairs(Config.Xenon) do options[#options + 1] = { value = tostring(x.id), text = x.label } end
    OpenForm(Lang:t('menu.xenon'), {
        { name = 'preset', label = Lang:t('menu.color'), type = 'select', options = options, value = '-1' },
        { name = 'color', label = Lang:t('menu.custom'), type = 'color', value = '#ffffff' },
    }, function(v)
        if v.preset == 'off' then
            send({ enabled = false })
        elseif v.preset == 'custom' then
            local color = HexToRGB(v.color)
            if color then send({ enabled = true, color = color }) end
        else
            send({ enabled = true, id = tonumber(v.preset) })
        end
        done()
    end, done)
end

local function pickList(title, list, current)
    local items = {}
    for i, entry in ipairs(list) do items[i] = { label = entry.label, sub = entry.id == current and Lang:t('menu.installed') or nil } end
    OpenMenu(title, items, function(i)
        if not list[i] then return end
        send({ id = list[i].id })
        Wait(400)
        pickList(title, list, list[i].id)
    end, done)
end

function OpenCategories(item, vehicle)
    SetVehicleModKit(vehicle, 0)
    if item == 'veh_interior' then categoryMenu(vehicle, Lang:t('menu.interior'), Config.InteriorCategories)
    elseif item == 'veh_exterior' then categoryMenu(vehicle, Lang:t('menu.exterior'), Config.ExteriorCategories)
    elseif item == 'veh_wheels' then wheels(vehicle)
    elseif item == 'veh_neons' then neons(vehicle)
    elseif item == 'veh_xenons' then xenons()
    elseif item == 'veh_tint' then pickList(Lang:t('menu.window_tint'), Config.WindowTints, GetVehicleWindowTint(vehicle))
    elseif item == 'veh_plates' then pickList(Lang:t('menu.plate'), Config.PlateIndexes, GetVehicleNumberPlateTextIndex(vehicle))
    end
end

RegisterNetEvent('vanta-mechanicjob:client:installCosmetic', function(item)
    if IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    if item == 'veh_plates' and not IsNearBone(vehicle, 'platelight') then return Util.Notify(Lang:t('error.near_plate'), 'error') end
    Work('cosmetic', vehicle, { item = item }, { label = Lang:t('progress.unpacking'), anim = 'under' })
end)

-- The server took the kit: open its menu for that vehicle
RegisterNetEvent('vanta-mechanicjob:client:CosmeticMenu', function(item, netId)
    if not NetworkDoesEntityExistWithNetworkId(netId) then return end
    cosmeticVehicle, cosmeticItem = NetToVeh(netId), item
    OpenCategories(cosmeticItem, cosmeticVehicle)
end)

-- ── Paint booth ────────────────────────────────────────────────────────────

local function paintVehicle()
    local vehicle, distance = Core.Functions.GetClosestVehicle()
    if not vehicle or vehicle == 0 or distance > 10.0 then
        Util.Notify(Lang:t('error.no_vehicle'), 'error')
        return nil
    end
    return vehicle
end

local function paint(data)
    local vehicle = paintVehicle()
    if not vehicle then return end
    Work('paint', vehicle, data, { label = Lang:t('progress.painting'), anim = 'laptop' })
end

local function presetPaint(category)
    local list = Config.Paints[category]
    local options = { { value = '', text = Lang:t('menu.none') } }
    for i, p in ipairs(list) do options[#options + 1] = { value = tostring(i), text = p.label } end
    local fields = {}
    for _, section in ipairs({ 'primary', 'secondary', 'pearlescent', 'wheel' }) do
        fields[#fields + 1] = { name = section, label = Lang:t('menu.' .. section), type = 'select', options = options, value = '' }
    end
    OpenForm(Lang:t('menu.paint_vehicle'), fields, function(v)
        local data = { mode = 'preset', category = category }
        for _, section in ipairs({ 'primary', 'secondary', 'pearlescent', 'wheel' }) do data[section] = tonumber(v[section]) end
        paint(data)
    end)
end

local function customPaint()
    OpenForm(Lang:t('menu.custom_color'), {
        { name = 'color', label = Lang:t('menu.color'), type = 'color', value = '#8b5cf6' },
        { name = 'section', label = Lang:t('menu.section'), type = 'radio', value = 'primary',
            options = { { value = 'primary', text = Lang:t('menu.primary') }, { value = 'secondary', text = Lang:t('menu.secondary') } } },
        { name = 'finish', label = Lang:t('menu.type'), type = 'radio', value = 'metallic',
            options = { { value = 'metallic', text = Lang:t('menu.metallic') }, { value = 'matte', text = Lang:t('menu.matte') }, { value = 'chrome', text = Lang:t('menu.chrome') } } },
    }, function(v)
        local color = HexToRGB(v.color)
        if color then paint({ mode = 'custom', color = color, section = v.section, finish = v.finish }) end
    end)
end

function PaintCategories()
    local items, cats = { { label = Lang:t('menu.custom_color') } }, { false }
    local names = {}
    for name in pairs(Config.Paints) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        items[#items + 1] = { label = name }
        cats[#items] = name
    end
    OpenMenu(Lang:t('menu.paints'), items, function(i)
        if cats[i] then presetPaint(cats[i]) else customPaint() end
    end)
end

-- ── Paint particles (sent by the server to players near the booth) ─────────

local particleEffects = {}

RegisterNetEvent('vanta-mechanicjob:client:startParticles', function(netId, color)
    if not NetworkDoesEntityExistWithNetworkId(netId) then return end
    local vehicle = NetworkGetEntityFromNetworkId(netId)
    color = type(color) == 'table' and color or { r = 255, g = 255, b = 255 }
    RequestNamedPtfxAsset('core')
    local timeout = GetGameTimer() + 2000
    while not HasNamedPtfxAssetLoaded('core') and GetGameTimer() < timeout do Wait(10) end
    UseParticleFxAsset('core')
    local effect = StartParticleFxLoopedOnEntity('ent_amb_steam', vehicle, 0.0, 0.0, 3.0, 0.0, 180.0, 0.0, 1.5, false, false, false)
    SetParticleFxLoopedAlpha(effect, 100.0)
    SetParticleFxLoopedColour(effect, (tonumber(color.r) or 255) / 255.0, (tonumber(color.g) or 255) / 255.0, (tonumber(color.b) or 255) / 255.0, false)
    particleEffects[netId] = particleEffects[netId] or {}
    table.insert(particleEffects[netId], effect)
end)

RegisterNetEvent('vanta-mechanicjob:client:stopParticles', function(netId)
    for _, effect in ipairs(particleEffects[netId] or {}) do StopParticleFxLooped(effect, true) end
    particleEffects[netId] = nil
end)

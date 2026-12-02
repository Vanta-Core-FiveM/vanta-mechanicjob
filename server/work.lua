-- Every job on a vehicle: repair kits, part repairs, performance parts, nitrous, cosmetic kits and the
-- paint booth. Each is two steps: the client asks to start (the server checks the job, duty, distance,
-- items and what's being installed, and picks how long it takes), shows the progress bar, then asks to
-- finish. Only then, if the time has passed and the player is still next to the same vehicle, the server
-- takes the items and sends the change to the vehicle's owner client. Mods are saved by the server too.

local pending = {}   -- [src] = { kind, netId, plate, startedAt, duration, job }
local sessions = {}  -- [src] = { item, netId, plate, expires }: an unpacked cosmetic kit
local painting = {}  -- [vehicle] = { by = src } while it's being painted

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return math.floor(v)
end

local function rgb(c)
    if type(c) ~= 'table' then return nil end
    local r, g, b = int(c.r, 0, 255), int(c.g, 0, 255), int(c.b, 0, 255)
    if r and g and b then return { r, g, b } end
end

local function hexToRgb(hex)
    if type(hex) ~= 'string' then return nil end
    hex = hex:gsub('^#', '')
    if not hex:match('^%x%x%x%x%x%x$') then return nil end
    return { tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16) }
end

local function byId(list, id)
    if id == nil then return nil end
    for _, v in ipairs(list) do if v.id == id then return v end end
end

local function byLabel(list, label)
    for _, v in ipairs(list) do if v.label == label then return v end end
end

local function hasItems(src, list)
    for item, amount in pairs(list) do
        if not Mech.Inventory():HasItem(src, item, amount) then return false end
    end
    return true
end

local function takeItems(src, list, reason)
    if not hasItems(src, list) then return false end
    for item, amount in pairs(list) do
        if not Mech.Inventory():RemoveItem(src, item, amount, false, reason) then return false end
        Mech.ItemBox(src, item, 'remove')
    end
    return true
end

Mech.HasItems, Mech.TakeItems = hasItems, takeItems -- for the feature modules

-- ── Cosmetic changes: each one is checked against the config lists ─────────

local COSMETIC = {}

local function modChange(categories, maxIndex)
    return function(c)
        local slot = int(c.modType, 0, 50)
        local index = int(c.index, -1, maxIndex)
        if not slot or not index or not byId(categories, slot) or not Config.ModKeys[slot] then return nil end
        return { [Config.ModKeys[slot]] = index }
    end
end

COSMETIC.veh_interior = modChange(Config.InteriorCategories, 100)
COSMETIC.veh_exterior = modChange(Config.ExteriorCategories, 300)

function COSMETIC.veh_wheels(c)
    if c.kind == 'smoke' then
        if c.enabled == false then return { modSmokeEnabled = false }, { [20] = false } end
        local preset = byLabel(Config.TyreSmoke, c.preset)
        local color = preset and { preset.r, preset.g, preset.b } or rgb(c.color)
        if not color then return nil end
        return { modSmokeEnabled = true, tyreSmokeColor = color }, { [20] = true }
    end
    local wheelType = int(c.wheelType, 0, 20)
    local index = int(c.index, -1, 400)
    if not wheelType or not index or not byId(Config.WheelCategories, wheelType) then return nil end
    local patch = { wheels = wheelType, modFrontWheels = index }
    if wheelType == 6 then patch.modBackWheels = index end -- motorcycles: both wheels
    return patch
end

function COSMETIC.veh_neons(c)
    local color = byLabel(Config.NeonColors, c.color)
    if not color then return nil end
    return { neonEnabled = { c.left == true, c.right == true, c.front == true, c.back == true }, neonColor = { color.r, color.g, color.b } }
end

function COSMETIC.veh_xenons(c)
    if c.enabled == false then return { modXenon = false }, { [22] = false } end
    local color = rgb(c.color)
    if not color then
        local preset = byId(Config.Xenon, int(c.id, -1, 20))
        if not preset then return nil end
        color = preset.id
    end
    return { modXenon = true, xenonColor = color }, { [22] = true }
end

function COSMETIC.veh_tint(c)
    local tint = byId(Config.WindowTints, int(c.id, 0, 20))
    return tint and { windowTint = tint.id } or nil
end

function COSMETIC.veh_plates(c)
    local plate = byId(Config.PlateIndexes, int(c.id, 0, 20))
    return plate and { plateIndex = plate.id } or nil
end

Mech.Cosmetic = COSMETIC

-- ── Paint ──────────────────────────────────────────────────────────────────

local FINISHES = { metallic = 0, matte = 12, chrome = 120 }

--- The shop whose paint booth the player and the vehicle are at (and that the player may use).
local function boothFor(src, veh)
    for name, shop in pairs(Config.Shops) do
        if shop.paint and Mech.ShopAccess(src, name)
            and Mech.Dist(Mech.Coords(src), shop.paint) <= Config.PaintDistance
            and Mech.Dist(GetEntityCoords(veh), shop.paint) <= Config.PaintDistance + 4.0 then
            return name
        end
    end
end

--- Builds the paint job from what the client picked (indexes into the config lists, never raw colours
--- for presets). Returns { patch, finish, sections, color }.
local function paintJob(data)
    if data.mode == 'custom' then
        local color = rgb(data.color)
        local finish = FINISHES[data.finish or 'metallic']
        if not color or not finish or (data.section ~= 'primary' and data.section ~= 'secondary') then return nil end
        local key = data.section == 'primary' and 'color1' or 'color2'
        return { patch = { [key] = color }, finish = { section = data.section, index = finish }, sections = 1, color = color }
    end
    local list = type(data.category) == 'string' and Config.Paints[data.category]
    if not list then return nil end
    local patch, sections, first = {}, 0, nil
    for section, key in pairs({ primary = 'color1', secondary = 'color2', pearlescent = 'pearlescentColor', wheel = 'wheelColor' }) do
        if data[section] ~= nil then
            local entry = list[int(data[section], 1, #list) or 0]
            if not entry then return nil end
            local value = entry.id or hexToRgb(entry.hex)
            -- pearlescent and wheel colours can only be paint indexes
            if not value or (type(value) == 'table' and (section == 'pearlescent' or section == 'wheel')) then return nil end
            patch[key] = value
            sections = sections + 1
            first = first or hexToRgb(entry.hex)
        end
    end
    if sections == 0 then return nil end
    return { patch = patch, sections = sections, color = first }
end

Mech.PaintJob = paintJob -- for the customs module (same checks as the booth)

local function particles(veh, on, color)
    local here = GetEntityCoords(veh)
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if Mech.Dist(Mech.Coords(id), here) <= 60.0 then
            if on then
                TriggerClientEvent('vanta-mechanicjob:client:startParticles', id, NetworkGetNetworkIdFromEntity(veh), color and { r = color[1], g = color[2], b = color[3] } or nil)
            else
                TriggerClientEvent('vanta-mechanicjob:client:stopParticles', id, NetworkGetNetworkIdFromEntity(veh))
            end
        end
    end
end

-- ── The jobs ───────────────────────────────────────────────────────────────

local ACT = {}

local function kit(item, apply)
    return {
        job = Config.RepairKitsNeedJob,
        check = function() return { items = { [item] = 1 }, duration = Config.Times[item] } end,
        finish = apply,
    }
end

ACT.repairkit = kit('repairkit', function(src, veh)
    Mech.Apply(src, veh, { props = {
        engineHealth = math.min(1000.0, GetVehicleEngineHealth(veh) + Config.RepairKit.engine),
        bodyHealth = math.min(1000.0, GetVehicleBodyHealth(veh) + Config.RepairKit.body),
    } })
end)

ACT.advancedrepairkit = kit('advancedrepairkit', function(src, veh)
    Mech.Apply(src, veh, { repair = 'full' })
end)

ACT.cleaningkit = kit('cleaningkit', function(src, veh)
    Mech.Apply(src, veh, { props = { dirtLevel = 0.0 } })
end)

ACT.tirerepairkit = {
    job = Config.RepairKitsNeedJob,
    check = function(_, _, _, data)
        local wheel = int(data.wheel, 0, 7)
        if not wheel or not Config.WheelBones[wheel] then return nil end
        return { items = { tirerepairkit = 1 }, duration = Config.Times.tirerepairkit, wheel = wheel }
    end,
    finish = function(src, veh, _, job) Mech.Apply(src, veh, { repair = 'tire', wheel = job.wheel }) end,
}

-- Repairing a worn part from the toolbox, with the materials in Config.WearableParts
ACT.part = {
    job = Config.RequireJob,
    check = function(_, veh, _, data)
        local part = Config.UseWearableParts and type(data.part) == 'string' and Config.WearableParts[data.part]
        if not part or Mech.Ignored(veh) then return nil end
        return { items = part.repair, duration = Config.Times.part, part = data.part }
    end,
    finish = function(src, _, plate, job)
        Mech.SetPart(plate, job.part, Config.WearableParts[job.part].maxValue)
        Mech.Notify(src, 'success.part_repaired', 'success', { part = Config.WearableParts[job.part].label })
    end,
}

-- Performance parts: one veh_<part> item per install
ACT.performance = {
    job = Config.RequireJob,
    check = function(_, veh, _, data)
        local slot = type(data.mod) == 'string' and Config.PerformanceMods[data.mod]
        if not slot or Mech.Ignored(veh) then return nil end
        local job = { items = { ['veh_' .. data.mod] = 1 }, duration = Config.Times.performance, mod = data.mod }
        if data.mod == 'turbo' then
            if type(data.on) ~= 'boolean' then return nil end
            job.patch, job.toggles = { modTurbo = data.on }, { [18] = data.on }
        else
            local level = int(data.level, -1, 10)
            if not level then return nil end
            job.patch = { [Config.ModKeys[slot]] = level }
        end
        return job
    end,
    finish = function(src, veh, plate, job)
        Mech.Apply(src, veh, { props = job.patch, toggles = job.toggles })
        Mech.SaveProps(plate, job.patch)
        -- a level kit replaces whatever tiered part was in that slot
        local tiers = Mech.Vehicle.Get(plate).parts
        if tiers and tiers[job.mod] then
            tiers[job.mod] = nil
            Mech.Vehicle.Save(plate, { parts = tiers })
        end
        Mech.Notify(src, 'success.installed', 'success', { part = Lang:t('work.' .. job.mod) })
    end,
}

ACT.nitrous = {
    job = Config.RequireJob,
    check = function(_, veh)
        if Mech.Ignored(veh) then return nil end
        return { items = { nitrous = 1 }, duration = Config.Times.nitrous }
    end,
    finish = function(src, _, plate)
        Mech.FillNitrous(plate)
        Mech.Notify(src, 'success.installed', 'success', { part = Lang:t('work.nitrous') })
    end,
}

-- Unpacking a cosmetic kit: takes the item, then the menu for that category stays open for a while
ACT.cosmetic = {
    job = Config.RequireJob,
    check = function(_, veh, _, data)
        if type(data.item) ~= 'string' or not COSMETIC[data.item] or Mech.Ignored(veh) then return nil end
        return { items = { [data.item] = 1 }, duration = Config.Times.cosmetic, item = data.item }
    end,
    finish = function(src, veh, plate, job)
        local netId = NetworkGetNetworkIdFromEntity(veh)
        sessions[src] = { item = job.item, netId = netId, plate = plate, expires = Mech.Now() + Config.CosmeticSession * 1000 }
        TriggerClientEvent('vanta-mechanicjob:client:CosmeticMenu', src, job.item, netId)
    end,
}

-- The paint booth (no item; an on-duty mechanic of that shop, with the vehicle in the booth)
ACT.paint = {
    job = true,
    check = function(src, veh, _, data)
        if painting[veh] then return nil, 'error.busy' end
        if not boothFor(src, veh) then return nil, 'error.not_at_booth' end
        local job = paintJob(data)
        if not job then return nil end
        job.duration = job.sections * Config.PaintTime * 1000
        return job
    end,
    start = function(src, veh, job)
        local mark = { by = src }
        painting[veh] = mark
        FreezeEntityPosition(veh, true)
        particles(veh, true, job.color)
        -- never leave a car frozen if the painter crashes or walks off without finishing
        SetTimeout(job.duration + 15000, function()
            if painting[veh] ~= mark or not DoesEntityExist(veh) then return end
            painting[veh] = nil
            FreezeEntityPosition(veh, false)
            particles(veh, false)
        end)
    end,
    stop = function(_, veh)
        painting[veh] = nil
        FreezeEntityPosition(veh, false)
        particles(veh, false)
    end,
    finish = function(src, veh, plate, job)
        Mech.Apply(src, veh, { props = job.patch, finish = job.finish })
        Mech.SaveProps(plate, job.patch)
    end,
}

Mech.Actions = ACT

--- Starts a job. Returns how long it takes (ms), or nil if it isn't allowed.
function Mech.Start(src, kind, netId, data)
    local action = type(kind) == 'string' and ACT[kind]
    if not action then return nil end
    local p = pending[src]
    if p and Mech.Now() - p.startedAt < p.duration + 10000 then return nil end -- one job at a time
    if not Mech.JobOk(src, action.job) then return Mech.Notify(src, 'error.not_mechanic', 'error') end
    if not Mech.RateLimit(src, 'start', 1000) then return nil end
    local veh, plate = Mech.Vehicle(src, netId, Config.WorkDistance)
    if not veh or not plate then return Mech.Notify(src, 'error.no_vehicle', 'error') end
    local job, err, subs = action.check(src, veh, plate, type(data) == 'table' and data or {})
    if not job then return Mech.Notify(src, err or 'error.cant_do', 'error', subs) end
    if job.items and not hasItems(src, job.items) then return Mech.Notify(src, 'error.no_materials', 'error') end
    pending[src] = { kind = kind, netId = tonumber(netId), plate = plate, startedAt = Mech.Now(), duration = job.duration, job = job }
    if action.start then action.start(src, veh, job) end
    return job.duration
end

local function stop(src, p)
    local action = ACT[p.kind]
    if not action.stop then return end
    local veh = Mech.Vehicle(src, p.netId)
    if veh then action.stop(src, veh, p.job) end
end

--- Finishes it: only after the time has passed, still next to the same vehicle, with the items.
function Mech.Finish(src, kind)
    local p = pending[src]
    pending[src] = nil
    if not p then return false end
    stop(src, p)
    if p.kind ~= kind then return false end
    if Mech.Now() - p.startedAt < p.duration - 300 then return false end -- too soon: the client skipped the wait
    local action = ACT[kind]
    local veh, plate = Mech.Vehicle(src, p.netId, Config.WorkDistance + 2.0)
    if not veh or plate ~= p.plate or not Mech.JobOk(src, action.job) then return false end
    if p.job.items and not takeItems(src, p.job.items, 'vanta-mechanicjob:' .. kind) then
        Mech.Notify(src, 'error.no_materials', 'error')
        return false
    end
    -- finish may return a more specific billing kind (a key of Config.Billing.Prices)
    local billAs = action.finish(src, veh, plate, p.job)
    Mech.AddWork(src, type(billAs) == 'string' and billAs or kind)
    return true
end

function Mech.Cancel(src)
    local p = pending[src]
    pending[src] = nil
    if p then stop(src, p) end
end

Core.Functions.CreateCallback('vanta-mechanicjob:server:Start', function(source, cb, kind, netId, data)
    cb(Mech.Start(source, kind, netId, data))
end)

RegisterNetEvent('vanta-mechanicjob:server:Finish', function(kind)
    Mech.Finish(source, kind)
end)

RegisterNetEvent('vanta-mechanicjob:server:Cancel', function()
    Mech.Cancel(source)
end)

-- One change from an open cosmetic menu
function Mech.ApplyCosmetic(src, change)
    local s = sessions[src]
    if not s or Mech.Now() > s.expires or type(change) ~= 'table' then return false end
    if not Mech.JobOk(src, Config.RequireJob) or not Mech.RateLimit(src, 'cosmetic', 300) then return false end
    local veh, plate = Mech.Vehicle(src, s.netId, Config.WorkDistance)
    if not veh or plate ~= s.plate then return false end
    local patch, toggles = COSMETIC[s.item](change)
    if not patch then return false end
    Mech.Apply(src, veh, { props = patch, toggles = toggles })
    Mech.SaveProps(plate, patch)
    return true
end

RegisterNetEvent('vanta-mechanicjob:server:Cosmetic', function(change)
    Mech.ApplyCosmetic(source, change)
end)

RegisterNetEvent('vanta-mechanicjob:server:EndCosmetic', function()
    sessions[source] = nil
end)

AddEventHandler('playerDropped', function()
    local src = source
    Mech.Cancel(src)
    sessions[src] = nil
end)

-- ── Usable items ───────────────────────────────────────────────────────────
-- (vanta-smallresources doesn't register any of these, so there's no double handler.)

local function useable(name, needsJob, fn)
    Core.Functions.CreateUseableItem(name, function(source, item)
        if not Mech.JobOk(source, needsJob) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
        fn(source, item and item.name or name)
    end)
end

for _, item in ipairs({ 'repairkit', 'advancedrepairkit', 'tirerepairkit', 'cleaningkit' }) do
    useable(item, Config.RepairKitsNeedJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:UseKit', src, item) end)
end

for mod in pairs(Config.PerformanceMods) do
    useable('veh_' .. mod, Config.RequireJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:installPart', src, mod) end)
end

for item in pairs(COSMETIC) do
    useable(item, Config.RequireJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:installCosmetic', src, item) end)
end

useable('veh_toolbox', Config.RequireJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:PartsMenu', src) end)
useable('nitrous', Config.RequireJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:installNitrous', src) end)

-- The tuner chip works on the vehicle you're driving; the server marks it as chipped
useable('tunerlaptop', Config.RequireJob, function(src)
    local ped = GetPlayerPed(src)
    local veh = GetVehiclePedIsIn(ped, false)
    if not veh or veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped or Mech.Ignored(veh) then
        return Mech.Notify(src, 'error.not_driving', 'error')
    end
    Mech.SetTuned(Mech.Plate(GetVehicleNumberPlateText(veh)))
    TriggerClientEvent('vanta-mechanicjob:client:openChip', src)
end)

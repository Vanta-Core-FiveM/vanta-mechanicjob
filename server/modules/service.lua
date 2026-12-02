-- Service & breakdowns on the server. Wear comes from the server's own distance tracking (Mech.AddDistance
-- in server/status.lua, wrapped below), so a client can't report or reset it. The server rolls every
-- breakdown, runs the 'service' and 'jumpstart' jobs (Start / Finish in server/work.lua), answers the OBD
-- scanner and publishes each driven car's state as statebags:
--   Entity(veh).state.checkEngine   true while the car has a fault code (nil otherwise): the HUD light
--   Entity(veh).state.mechFaults    { 'P0521', ... } the stored codes (nil when none)
--   Entity(veh).state.mechBreakdown { battery, overheat, limp, misfire } what the driver's client enforces
-- Saved per plate in Mech.Vehicle under 'service': { parts = { oil = 0-100, ... }, dead = true }.

local S = Config.Service
Mech.Service = {}

local cache = {} -- [plate] = { svc, unsaved, rolled, flatUntil, overheatUntil }


local function fresh()
    local parts = {}
    for name in pairs(S.Parts) do parts[name] = 100 end
    return { parts = parts }
end

--- The plate's service state (loaded once from the per-plate store; unknown or bad values are dropped).
local function load(plate)
    local c = cache[plate]
    if c then return c end
    local svc = fresh()
    local saved = (Mech.Vehicle.Get(plate) or {}).service
    if type(saved) == 'table' then
        for name in pairs(S.Parts) do
            local v = type(saved.parts) == 'table' and tonumber(saved.parts[name])
            if v and v == v then svc.parts[name] = math.max(0, math.min(100, v)) end
        end
        svc.dead = saved.dead == true or nil
    end
    c = { svc = svc, unsaved = 0, rolled = 0, flatUntil = 0 }
    cache[plate] = c
    return c
end

local function save(plate)
    local c = cache[plate]
    if not c then return end
    c.unsaved = 0
    -- kept exact in memory (no drift from rounding every sample), saved to two decimals
    local parts = {}
    for name, v in pairs(c.svc.parts) do parts[name] = math.floor(v * 100 + 0.5) / 100 end
    Mech.Vehicle.Save(plate, { service = { parts = parts, dead = c.svc.dead } })
end

--- Writes every plate with unsaved wear (run every minute, on stop and in the tests).
function Mech.Service.Flush()
    for plate, c in pairs(cache) do
        if c.unsaved > 0 then save(plate) end
    end
end

-- ── What the car shows ─────────────────────────────────────────────────────

local function overheating(c) return c.overheatUntil ~= nil and Mech.Now() < c.overheatUntil end

--- The fault codes (sorted) and the breakdowns in force for a plate.
function Mech.Service.Faults(plate)
    local c = load(plate)
    local p, codes = c.svc.parts, {}
    for name, part in pairs(S.Parts) do
        if p[name] <= S.FaultBelow then codes[#codes + 1] = part.code end
    end
    local down = {
        battery = c.svc.dead == true or nil,
        overheat = overheating(c) or nil,
        limp = p.oil <= S.Limp.below or nil,
        misfire = p.plugs <= S.FaultBelow or nil,
    }
    if down.battery then codes[#codes + 1] = S.Battery.code end
    if down.overheat then codes[#codes + 1] = S.Overheat.code end
    if down.limp then codes[#codes + 1] = S.Limp.code end
    table.sort(codes)
    return codes, down
end

local function sig(t)
    if type(t) ~= 'table' then return '' end
    local keys = {}
    for k, v in pairs(t) do keys[#keys + 1] = tostring(k) .. '=' .. tostring(v) end
    table.sort(keys)
    return table.concat(keys, ',')
end

--- Puts the plate's state on the vehicle's statebags, if it differs from what's there. Reading the bag
--- back (instead of remembering what we sent) also undoes a client that rewrote its own car's bag.
function Mech.Service.Publish(veh, plate)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    local codes, down = Mech.Service.Faults(plate)
    local bag = Entity(veh).state
    local check = #codes > 0 or nil
    if bag.checkEngine ~= check then bag:set('checkEngine', check, true) end
    if sig(bag.mechFaults) ~= sig(codes) then bag:set('mechFaults', #codes > 0 and codes or nil, true) end
    if sig(bag.mechBreakdown) ~= sig(down) then bag:set('mechBreakdown', next(down) and down or nil, true) end
end

--- A one-off effect for the client that owns the vehicle (only the owner's changes stick).
local function effect(src, veh, kind, data)
    local owner = NetworkGetEntityOwner(veh)
    if not owner or owner <= 0 then owner = src end
    TriggerClientEvent('vanta-mechanicjob:client:ServiceEffect', owner, NetworkGetNetworkIdFromEntity(veh), kind, data)
end

local function drivenBy(src)
    local ped = GetPlayerPed(src)
    local veh = ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    if veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped then return veh end
end

-- ── Wear and breakdowns (from the server's distance samples only) ──────────

local function roll(chance, condition, below)
    if condition > below then return false end
    return condition <= 0 or math.random() < chance
end

--- `meters` driven by the driver src in the car with this plate: wears the parts, rolls breakdowns.
function Mech.Service.Drive(src, plate, meters)
    meters = tonumber(meters)
    if not S.Enabled or not plate or not meters or meters ~= meters or meters <= 0 then return end
    local c = load(plate)
    local p = c.svc.parts
    local dirty = p.air <= S.FaultBelow
    for name, part in pairs(S.Parts) do
        local rate = 100 / part.life
        if dirty and (name == 'oil' or name == 'plugs') then rate = rate * S.DirtyAirFactor end
        p[name] = math.max(0, p[name] - meters * rate)
    end
    c.unsaved = c.unsaved + meters

    local veh = drivenBy(src)
    local before = c.rolled
    c.rolled = c.rolled + meters
    local changed = false
    for _ = 1, math.floor(c.rolled / S.RollEvery) - math.floor(before / S.RollEvery) do
        if not c.svc.dead and roll(S.Battery.chance, p.battery, S.Battery.below) then
            c.svc.dead, changed = true, true
            Mech.Notify(src, 'service.down_battery', 'error')
            if veh then effect(src, veh, 'dead') end
        end
        if not overheating(c) and roll(S.Overheat.chance, p.coolant, S.Overheat.below) then
            c.overheatUntil, changed = Mech.Now() + S.Overheat.cooldown * 1000, true
            Mech.Notify(src, 'service.down_overheat', 'error')
            if veh then effect(src, veh, 'overheat', { engine = S.Overheat.engine }) end
        end
        if c.rolled >= c.flatUntil and roll(S.Flat.chance, p.tyres, S.Flat.below) then
            c.flatUntil = c.rolled + S.Flat.gap
            Mech.Notify(src, 'service.down_flat', 'error')
            if veh then effect(src, veh, 'flat', { wheel = S.Flat.wheels[math.random(1, #S.Flat.wheels)] }) end
        end
    end
    if changed or c.unsaved >= S.SaveEvery then save(plate) end
    if veh then Mech.Service.Publish(veh, plate) end
end

-- Hook the distance tracking: every sample the server measures also wears the service parts.
local baseAddDistance = Mech.AddDistance
function Mech.AddDistance(src, plate, meters)
    baseAddDistance(src, plate, meters)
    Mech.Service.Drive(src, plate, meters)
end

-- /fix (admin) resets the service parts too
local baseReset = Mech.ResetStatus
function Mech.ResetStatus(plate)
    baseReset(plate)
    if plate then Mech.Service.Reset(plate) end
end

function Mech.Service.Reset(plate)
    local c = load(plate)
    c.svc, c.overheatUntil = fresh(), nil
    save(plate)
end

--- Every driver's car gets its statebags (also after the car was respawned, a cooldown ended or a
--- client tampered with them). Cheap: only differences are sent.
function Mech.Service.Scan()
    if not S.Enabled then return end
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local veh = drivenBy(src)
        if veh and not Mech.Ignored(veh) then
            local plate = Mech.Plate(GetVehicleNumberPlateText(veh))
            if plate then Mech.Service.Publish(veh, plate) end
        end
    end
end

CreateThread(function()
    local lastFlush = Mech.Now()
    while true do
        Wait(S.ScanInterval)
        Mech.Service.Scan()
        if Mech.Now() - lastFlush > 60000 then
            lastFlush = Mech.Now()
            Mech.Service.Flush()
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then Mech.Service.Flush() end
end)

-- ── Jobs ───────────────────────────────────────────────────────────────────

local function label(name) return Lang:t(('service.part_%s'):format(name)) end

local function hasTool(src)
    return not S.Tool or Mech.HasItems(src, { [S.Tool] = 1 })
end

-- Replacing a part: the item is used up, the part goes back to 100%, the mechanic gets XP and it's billed.
Mech.Actions.service = {
    job = Config.RequireJob,
    check = function(src, veh, plate, data)
        local part = type(data.part) == 'string' and S.Parts[data.part]
        if not S.Enabled or not part or Mech.Ignored(veh) then return nil end
        if Mech.Skill.Level(src) < part.level then return nil, 'skill.too_low', { level = part.level } end
        if not hasTool(src) then
            return nil, 'service.need_tool', { tool = (Core.Shared.Items[S.Tool] or {}).label or S.Tool }
        end
        local svc = load(plate).svc
        local brokenBattery = data.part == 'battery' and svc.dead
        if svc.parts[data.part] > S.ReplaceAbove and not brokenBattery then
            return nil, 'service.not_needed', { part = label(data.part) }
        end
        return { items = { [part.item] = 1 }, duration = part.time, part = data.part }
    end,
    finish = function(src, veh, plate, job)
        local c = load(plate)
        c.svc.parts[job.part] = 100
        if job.part == 'battery' then c.svc.dead = nil end
        if job.part == 'coolant' then c.overheatUntil = nil end
        if job.part == 'tyres' then effect(src, veh, 'tyres') end
        save(plate)
        Mech.Service.Publish(veh, plate)
        Mech.Skill.AddXP(src, S.Parts[job.part].xp, 'service ' .. job.part)
        Mech.Notify(src, 'service.replaced', 'success', { part = label(job.part) })
        return 'service_' .. job.part -- billed at Config.Billing.Prices.service_<part>
    end,
}

-- Jump-starting a dead battery: the cables are kept, the battery gets a little charge.
Mech.Actions.jumpstart = {
    job = S.JumpNeedsJob,
    check = function(src, veh, plate)
        if not S.Enabled or Mech.Ignored(veh) then return nil end
        if not Mech.HasItems(src, { jumper_cables = 1 }) then return nil, 'service.no_cables' end
        if not load(plate).svc.dead then return nil, 'service.battery_ok' end
        return { duration = S.JumpTime }
    end,
    finish = function(src, veh, plate)
        -- the cables aren't used up, so check they're still there at the end
        if not Mech.HasItems(src, { jumper_cables = 1 }) then
            Mech.Notify(src, 'service.no_cables', 'error')
            return 'service_none' -- no price: nothing billed
        end
        local c = load(plate)
        c.svc.dead = nil
        c.svc.parts.battery = math.max(c.svc.parts.battery, S.JumpCharge)
        save(plate)
        Mech.Service.Publish(veh, plate)
        if Mech.MechanicJob(src, true) then Mech.Skill.AddXP(src, S.JumpXp, 'jumpstart') end
        Mech.Notify(src, 'service.jumped', 'success')
        return 'service_jump'
    end,
}

-- ── OBD scanner ────────────────────────────────────────────────────────────

--- What the scanner shows for a plate (texts already translated).
function Mech.Service.Report(plate)
    local c = load(plate)
    local codes = Mech.Service.Faults(plate)
    local parts, faults = {}, {}
    for _, name in ipairs(S.Order) do
        local v = c.svc.parts[name]
        parts[#parts + 1] = {
            id = name, label = label(name), value = math.floor(v),
            state = v <= S.FaultBelow and 'bad' or v <= S.WarnBelow and 'worn' or 'good',
            replaceable = v <= S.ReplaceAbove or (name == 'battery' and c.svc.dead == true),
        }
    end
    for _, code in ipairs(codes) do faults[#faults + 1] = { code = code, text = Lang:t(('service.code_%s'):format(code)) } end
    local st = Mech.Status(plate)
    return { plate = plate, parts = parts, faults = faults, km = st and math.floor(st.distance / 100) / 10 or 0 }
end

Core.Functions.CreateCallback('vanta-mechanicjob:server:ObdScan', function(source, cb, netId)
    if not S.Enabled or not Mech.JobOk(source, S.ScannerNeedsJob) then return cb(nil) end
    if not Mech.HasItems(source, { obd_scanner = 1 }) then
        Mech.Notify(source, 'service.no_scanner', 'error')
        return cb(nil)
    end
    if not Mech.RateLimit(source, 'obd', 1500) then return cb(nil) end
    local veh, plate = Mech.FindVehicle(source, netId, Config.WorkDistance)
    if not veh or not plate or Mech.Ignored(veh) then return cb(nil) end
    local report = Mech.Service.Report(plate)
    report.canService = Mech.JobOk(source, Config.RequireJob) -- shows the Replace buttons (the job checks again)
    cb(report)
end)

-- ── Usable items ───────────────────────────────────────────────────────────

local function useable(item, needsJob, fn)
    Core.Functions.CreateUseableItem(item, function(source)
        if not S.Enabled then return end
        if not Mech.JobOk(source, needsJob) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
        fn(source)
    end)
end

for name, part in pairs(S.Parts) do
    useable(part.item, Config.RequireJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:servicePart', src, name) end)
end
useable('jumper_cables', S.JumpNeedsJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:jumpStart', src) end)
useable('obd_scanner', S.ScannerNeedsJob, function(src) TriggerClientEvent('vanta-mechanicjob:client:obdScan', src) end)

-- ── Exports (read only) ────────────────────────────────────────────────────

--- { parts = { oil = 0-100, ... }, faults = { codes }, breakdowns = { battery, overheat, limp, misfire } }
exports('GetServiceState', function(plate)
    plate = Mech.Plate(plate)
    if not plate then return nil end
    local codes, down = Mech.Service.Faults(plate)
    local parts = {}
    for name, v in pairs(load(plate).svc.parts) do parts[name] = v end
    return { parts = parts, faults = codes, breakdowns = down, checkEngine = #codes > 0 }
end)

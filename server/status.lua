-- Vehicle wear, kept per plate by the server. It measures how far each vehicle is driven from the
-- vehicle's own position (sampled every Config.TrackInterval), rolls part wear itself and saves both to
-- player_vehicles (status, drivingdistance) for owned vehicles. Clients don't report distance or wear.
-- Also: nitrous bottles and tuner chips per plate.

local status = {}   -- [plate] = { parts = { [part] = value }, distance = m, wearAt = m, engineAt = m, owned = bool, dirty = bool }
local driving = {}  -- [src] = { veh, plate, pos, at }

local function clampPart(part, value)
    local max = Config.WearableParts[part].maxValue
    return math.max(0, math.min(max, math.floor(tonumber(value) or max)))
end

local function fresh()
    local parts = {}
    for part, data in pairs(Config.WearableParts) do parts[part] = data.maxValue end
    return parts
end

--- The status of a plate, loaded from player_vehicles the first time (unknown parts are dropped).
function Mech.Status(plate)
    if not plate then return nil end
    local st = status[plate]
    if st then return st end
    st = { parts = fresh(), distance = 0, owned = false }
    local row = MySQL.single.await('SELECT status, drivingdistance FROM player_vehicles WHERE plate = ? LIMIT 1', { plate })
    if row then
        st.owned = true
        st.distance = math.max(0, tonumber(row.drivingdistance) or 0)
        local ok, saved = pcall(json.decode, row.status or '')
        if ok and type(saved) == 'table' then
            for part in pairs(Config.WearableParts) do
                if saved[part] ~= nil then st.parts[part] = clampPart(part, saved[part]) end
            end
        end
    end
    st.wearAt, st.engineAt = st.distance, st.distance
    status[plate] = st
    return st
end

function Mech.SaveStatus(plate)
    local st = plate and status[plate]
    if not st or not st.owned or not st.dirty then return end
    st.dirty = false
    MySQL.update('UPDATE player_vehicles SET status = ?, drivingdistance = ? WHERE plate = ?', { json.encode(st.parts), math.floor(st.distance), plate })
end

function Mech.SetPart(plate, part, value)
    local st = Mech.Status(plate)
    if not st or not Config.WearableParts[part] then return false end
    st.parts[part] = clampPart(part, value)
    st.dirty = true
    Mech.SaveStatus(plate)
    return true
end

function Mech.ResetStatus(plate)
    local st = Mech.Status(plate)
    if not st then return end
    st.parts = fresh()
    st.dirty = true
    Mech.SaveStatus(plate)
end

-- ── Driving ────────────────────────────────────────────────────────────────

--- Adds `meters` driven by the driver `src` and rolls wear for every 100 m.
function Mech.AddDistance(src, plate, meters)
    local st = Mech.Status(plate)
    if not st or meters <= 0 then return end
    st.distance = st.distance + meters
    st.dirty = true
    if Config.UseWearableParts then
        while st.distance - st.wearAt >= 100 do
            st.wearAt = st.wearAt + 100
            if math.random() < Config.WearChance then
                local names = {}
                for part in pairs(Config.WearableParts) do names[#names + 1] = part end
                table.sort(names)
                local part = names[math.random(1, #names)]
                st.parts[part] = clampPart(part, st.parts[part] - math.random(Config.WearDamage[1], Config.WearDamage[2]))
                if st.parts[part] <= Config.DamageThreshold then
                    TriggerClientEvent('vanta-mechanicjob:client:PartEffect', src, part)
                end
            end
        end
    end
    if Config.UseDistanceDamage then
        while st.distance - st.engineAt >= Config.DistanceDamage.every do
            st.engineAt = st.engineAt + Config.DistanceDamage.every
            TriggerClientEvent('vanta-mechanicjob:client:EngineWear', src, Config.DistanceDamage.damage)
        end
    end
end

--- One sample of every driver. dt: ms since the last sample.
function Mech.Track(dt)
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local ped = GetPlayerPed(src)
        local veh = ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
        local last = driving[src]
        if veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped and not Mech.Ignored(veh) then
            local plate = Mech.Plate(GetVehicleNumberPlateText(veh))
            local pos = GetEntityCoords(veh)
            if last and last.veh == veh and last.plate == plate then
                local moved = Mech.Dist(pos, last.pos)
                -- a jump faster than Config.MaxSpeed is a teleport (or a respawn), not driving
                if moved >= 1.0 and moved <= Config.MaxSpeed * dt / 1000 then Mech.AddDistance(src, plate, moved) end
            elseif last then
                Mech.SaveStatus(last.plate)
            end
            driving[src] = { veh = veh, plate = plate, pos = pos, at = Mech.Now() }
        elseif last then
            Mech.SaveStatus(last.plate) -- got out: save
            driving[src] = nil
        end
    end
end

CreateThread(function()
    if not Config.UseDistance then return end
    local lastSave = Mech.Now()
    while true do
        Wait(Config.TrackInterval)
        Mech.Track(Config.TrackInterval)
        if Mech.Now() - lastSave > 60000 then -- long drives are saved every minute too
            lastSave = Mech.Now()
            for _, d in pairs(driving) do Mech.SaveStatus(d.plate) end
        end
    end
end)

-- The toolbox: a mechanic next to a vehicle sees its health and parts (read on the server)
Core.Functions.CreateCallback('vanta-mechanicjob:server:GetStatus', function(source, cb, netId)
    if not Mech.JobOk(source, Config.RequireJob) then return cb(nil) end
    local veh, plate = Mech.Vehicle(source, netId, Config.WorkDistance)
    if not veh or not plate or Mech.Ignored(veh) then return cb(nil) end
    local st = Mech.Status(plate)
    cb({
        plate = plate,
        engine = GetVehicleEngineHealth(veh),
        body = GetVehicleBodyHealth(veh),
        tank = GetVehiclePetrolTankHealth(veh),
        parts = st.parts,
        distance = math.floor(st.distance),
    })
end)

-- ── Nitrous ────────────────────────────────────────────────────────────────

local nitro = {} -- [plate] = { level = 0-100, since = ms while boosting, by = src }

local function level(n)
    if not n then return 0 end
    local used = n.since and (Mech.Now() - n.since) / 1000 * Config.NitrousPerSecond or 0
    return math.max(0, n.level - used)
end

function Mech.FillNitrous(plate) nitro[plate] = { level = 100 } end
function Mech.NitrousLevel(plate) return level(nitro[plate]) end

--- The plate of the vehicle src is driving, if any.
local function drivenBy(src, netId)
    local veh, plate = Mech.Vehicle(src, netId, 10.0)
    if not veh or GetPedInVehicleSeat(veh, -1) ~= GetPlayerPed(src) then return nil end
    return veh, plate
end

Core.Functions.CreateCallback('vanta-mechanicjob:server:GetNitrous', function(source, cb, netId)
    local _, plate = drivenBy(source, netId)
    cb(plate and level(nitro[plate]) or 0)
end)

local function nearby(coords, radius)
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        if Mech.Dist(Mech.Coords(tonumber(id)), coords) <= radius then list[#list + 1] = tonumber(id) end
    end
    return list
end

local function flames(veh, on)
    for _, id in ipairs(nearby(GetEntityCoords(veh), 250.0)) do
        TriggerClientEvent('vanta-mechanicjob:client:NitrousFlames', id, NetworkGetNetworkIdFromEntity(veh), on)
    end
end

-- Boost on / off. The server counts the time and empties the bottle: the client can't refill it.
RegisterNetEvent('vanta-mechanicjob:server:Nitrous', function(netId, on)
    local src = source
    local veh, plate = drivenBy(src, netId)
    local n = plate and nitro[plate]
    if not n then return end
    if on == true then
        if n.since or level(n) <= 0 or not Mech.RateLimit(src, 'nitrous', 250) then return end
        n.since, n.by = Mech.Now(), src
        flames(veh, true)
    elseif n.since then
        n.level, n.since, n.by = level(n), nil, nil
        flames(veh, false)
        TriggerClientEvent('vanta-mechanicjob:client:NitrousLevel', src, n.level)
    end
end)

-- ── Tuner chip ─────────────────────────────────────────────────────────────

local tuned = {} -- [plate] = true

function Mech.SetTuned(plate) tuned[plate] = true end

-- Police (or anyone next to the vehicle) can check whether it has been chipped
Core.Functions.CreateCallback('vanta-mechanicjob:server:checkTune', function(source, cb, netId)
    local _, plate = Mech.Vehicle(source, netId, Config.WorkDistance)
    cb(plate ~= nil and tuned[plate] == true)
end)

AddEventHandler('playerDropped', function()
    local src = source
    local d = driving[src]
    if d then Mech.SaveStatus(d.plate) end
    driving[src] = nil
    for _, n in pairs(nitro) do
        if n.by == src and n.since then n.level, n.since, n.by = level(n), nil, nil end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for plate in pairs(status) do Mech.SaveStatus(plate) end
end)

-- ── Exports (for garages, HUDs and other resources) ────────────────────────

exports('GetVehicleStatus', function(plate)
    local st = Mech.Status(Mech.Plate(plate))
    return st and st.parts
end)
exports('GetDrivingDistance', function(plate)
    local st = Mech.Status(Mech.Plate(plate))
    return st and math.floor(st.distance) or 0
end)
exports('IsTuned', function(plate) return tuned[Mech.Plate(plate) or ''] == true end)

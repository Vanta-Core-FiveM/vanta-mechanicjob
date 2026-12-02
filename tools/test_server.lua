-- Tests for vanta-mechanicjob's server, run with stock Lua 5.4 against fake natives, a fake Vanta Core,
-- inventory, banking and database.
-- Usage (from the repo root): lua tools/test_server.lua
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function loadFile(path)
    local f = assert(io.open(path, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    f:close()
    assert(load(src, '@' .. path, 't', _G))()
end

-- ── vectors ──
local V = {}
V.__sub = function(a, b) return vector3(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function vector4(x, y, z, w) return setmetatable({ x = x, y = y, z = z, w = w }, V) end
vec3 = vector3
function joaat(s) local h = 0 for i = 1, #s do h = (h * 31 + s:lower():byte(i)) % 4294967296 end return h end

-- ── time ──
local now, timeouts = 0, {}
function GetGameTimer() return now end
function SetTimeout(ms, fn) timeouts[#timeouts + 1] = { at = now + ms, fn = fn } end
local function advance(ms)
    now = now + ms
    for i = #timeouts, 1, -1 do if timeouts[i].at <= now then table.remove(timeouts, i).fn() end end
end
function CreateThread() end
function Wait() end
function GetConvar(_, d) return d end
function GetCurrentResourceName() return 'vanta-mechanicjob' end
function GetPlayerName(src) return 'P' .. src end
local started = { ['vanta-banking'] = true, ['vanta-vehiclekeys'] = true }
function GetResourceState(name) return started[name] and 'started' or 'missing' end

local rolls = {}
math.random = function(a, b)
    if a and b then return a end          -- ranges: always the minimum
    local r = table.remove(rolls, 1)
    return r or 0.99                       -- chances: fail unless told otherwise
end

-- ── entities ──
local ents = {}
function NetworkGetEntityFromNetworkId(net) return ents[net] and net or 0 end
function NetworkGetNetworkIdFromEntity(e) return e end
function DoesEntityExist(e) return ents[e] ~= nil end
function GetEntityType(e) return ents[e] and ents[e].type or 0 end
function GetEntityCoords(e) return ents[e].coords end
function GetEntityModel(e) return ents[e].model end
function GetVehicleType(e) return ents[e].vtype end
function GetVehicleNumberPlateText(e) return ents[e].plate end
function SetVehicleNumberPlateText(e, p) ents[e].plate = p end
function GetPedInVehicleSeat(e, seat) return ents[e].seats[seat] or 0 end
function GetVehiclePedIsIn(ped) for id, e in pairs(ents) do if e.type == 2 then for _, p in pairs(e.seats) do if p == ped then return id end end end end return 0 end
function NetworkGetEntityOwner(e) return ents[e].owner or -1 end
function GetVehicleEngineHealth(e) return ents[e].engine or 1000.0 end
function GetVehicleBodyHealth(e) return ents[e].body or 1000.0 end
function GetVehiclePetrolTankHealth(e) return ents[e].tank or 1000.0 end
function FreezeEntityPosition(e, on) ents[e].frozen = on end
local deleted = {}
function DeleteEntity(e) deleted[e] = true ents[e] = nil end

local online = {}
function GetPlayers() local l = {} for id in pairs(online) do l[#l + 1] = tostring(id) end table.sort(l) return l end
function GetPlayerPed(id) id = tonumber(id) return online[id] and (1000 + id) or 0 end

-- ── events ──
local sent, net, handlers, logs = {}, {}, {}, {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
function RegisterNetEvent(name, fn) net[name] = fn end
function AddEventHandler(name, fn) handlers[name] = handlers[name] or {} table.insert(handlers[name], fn) end
function TriggerEvent(name, ...)
    if name == 'qb-log:server:CreateLog' then logs[#logs + 1] = { ... } end
    for _, fn in ipairs(handlers[name] or {}) do fn(...) end
end
local function from(src, name, ...) _G.source = src net[name](...) _G.source = nil end
local function sentTo(name, target)
    local list = {}
    for _, e in ipairs(sent) do if e.name == name and (not target or e.target == target) then list[#list + 1] = e end end
    return list
end
local function lastSent(name) for i = #sent, 1, -1 do if sent[i].name == name then return sent[i] end end end

-- ── json (a registry: the tests only need round trips) ──
local store, nextJson = {}, 0
local function copy(t) if type(t) ~= 'table' then return t end local c = {} for k, v in pairs(t) do c[k] = copy(v) end return c end
json = {
    encode = function(t) nextJson = nextJson + 1 local key = 'J' .. nextJson store[key] = copy(t) return key end,
    decode = function(s) if not store[s] then error('bad json') end return copy(store[s]) end,
}

-- ── database ──
local db = {
    OWNED1 = { citizenid = 'C9', mods = json.encode({ modEngine = -1, color1 = 3 }), status = json.encode({ brakes = 40, radiator = 900, nonsense = 5 }), drivingdistance = 12000 },
}
MySQL = {
    scalar = { await = function(q, p) local row = db[p[1]] if row and q:find('mods') then return row.mods end end },
    single = { await = function(_, p) return db[p[1]] end },
    update = function(q, p)
        if q:find('SET mods') then db[p[2]].mods = p[1]
        elseif q:find('SET status') then db[p[3]].status, db[p[3]].drivingdistance = p[1], p[2] end
    end,
}

-- ── fake core, inventory, banking, keys ──
local players, callbacks, commands, useables, notes, aces = {}, {}, {}, {}, {}, {}
local items = {}
local inventory = {
    HasItem = function(_, src, name, amount) return ((items[src] or {})[name] or 0) >= (amount or 1) end,
    RemoveItem = function(_, src, name, amount)
        amount = amount or 1
        if ((items[src] or {})[name] or 0) < amount then return false end
        items[src][name] = items[src][name] - amount
        return true
    end,
    OpenInventory = function(_, src, id, data) sent[#sent + 1] = { name = 'OpenInventory', target = src, args = { id, data } } end,
}
local invoices = {}
local banking = { CreateInvoice = function(_, opts) invoices[#invoices + 1] = opts return #invoices end }
local keysGiven = {}
local vehiclekeys = { GiveKeys = function(_, src, plate) keysGiven[#keysGiven + 1] = { src = src, plate = plate } return true end }
local spawned = 0
local Core = {
    Functions = {}, Commands = {}, Config = { Integrations = { Inventory = 'vanta-inventory' } },
    Shared = { Items = setmetatable({}, { __index = function(_, k) return { name = k, label = k } end }) },
}
function Core.Functions.GetPlayer(id) return players[id] end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) callbacks[name] = fn end
function Core.Functions.CreateUseableItem(name, fn) useables[name] = fn end
function Core.Functions.HasPermission(id, perm) return aces[id] and aces[id][perm] or false end
function Core.Functions.SpawnVehicle(src, model, coords)
    spawned = spawned + 1
    local id = 900 + spawned
    ents[id] = { type = 2, plate = 'TEMP', coords = vector3(coords.x, coords.y, coords.z), model = joaat(model), vtype = 'automobile', seats = { [-1] = GetPlayerPed(src) }, owner = src }
    return id
end
function Core.Commands.Add(name, _, _, _, fn, perm) commands[name] = { fn = fn, perm = perm } end
exports = setmetatable({}, {
    __call = function(_, name, fn) _G['export_' .. name] = fn end,
    __index = function(_, name)
        if name == 'vanta-core' then return { GetCoreObject = function() return Core end, ExecuteSqlFile = function() return true end } end
        if name == 'vanta-inventory' then return inventory end
        if name == 'vanta-banking' then return banking end
        if name == 'vanta-vehiclekeys' then return vehiclekeys end
    end,
})

local function join(id, pos, job)
    online[id] = true
    players[id] = { PlayerData = { source = id, citizenid = 'C' .. id, metadata = {}, job = job or { name = 'unemployed', type = 'none', onduty = false } }, Functions = {} }
    ents[1000 + id] = { type = 1, coords = pos }
    items[id] = {}
    return players[id]
end
local function mechanic(name, duty) return { name = name or 'mechanic', label = 'LS Customs', type = 'mechanic', onduty = duty ~= false } end
local function vehicle(id, plate, pos, opts)
    opts = opts or {}
    ents[id] = { type = 2, plate = plate, coords = pos, model = joaat(opts.model or 'sultan'), vtype = opts.vtype or 'automobile', seats = {}, owner = opts.owner, engine = opts.engine, body = opts.body }
    return ents[id]
end
local function move(id, pos) ents[1000 + id].coords = pos end
local function start(src, kind, netId, data)
    local r
    callbacks['vanta-mechanicjob:server:Start'](src, function(v) r = v end, kind, netId, data)
    return r
end
local function call(name, src, ...)
    local r
    callbacks[name](src, function(v) r = v end, ...)
    return r
end
local function lastNote(id) for i = #notes, 1, -1 do if notes[i].id == id then return notes[i] end end end
local function decoded(plate, field) return json.decode(db[plate][field or 'mods']) end

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config/config.lua')
loadFile('config/const.lua')
loadFile('server/main.lua')
loadFile('server/api.lua')
loadFile('server/status.lua')
loadFile('server/work.lua')

-- ── the old holes: these qb-mechanicjob server events are gone ──
for _, name in ipairs({ 'qb-mechanicjob:server:removeItem', 'qb-mechanicjob:server:repairVehicleComponent',
    'qb-mechanicjob:server:updateVehicleComponents', 'qb-mechanicjob:server:SaveVehicleProps', 'qb-mechanicjob:server:sprayVehicle',
    'qb-mechanicjob:server:sprayVehicleCustom', 'qb-mechanicjob:server:syncNitrous', 'qb-mechanicjob:server:syncNitrousFlames',
    'qb-mechanicjob:server:tuneStatus', 'qb-mechanicjob:server:updateDrivingDistance' }) do
    check('no ' .. name .. ' (clients set items, parts, mods, paint, nitrous or distance with it)', net[name] == nil)
end
check('no client-side permission callback for /fix', callbacks['qb-mechanicjob:server:hasPermission'] == nil)

join(1, vector3(0, 0, 0), mechanic())            -- on-duty LS Customs mechanic
join(2, vector3(1, 0, 0))                        -- civilian next to them
join(3, vector3(500, 0, 0))                      -- someone far away
join(4, vector3(2, 0, 0), mechanic('mechanic', false)) -- off-duty mechanic
join(5, vector3(0, 1, 0), mechanic('bennys'))   -- a Benny's mechanic

local car = vehicle(50, 'OWNED1', vector3(2, 0, 0), { owner = 2 })

-- ── performance parts ──
items[1].veh_engine = 1
check('a civilian can\'t start installing a part', start(2, 'performance', 50, { mod = 'engine', level = 3 }) == nil)
check('nor an off-duty mechanic', start(4, 'performance', 50, { mod = 'engine', level = 3 }) == nil)
check('a level that doesn\'t exist is refused', start(1, 'performance', 50, { mod = 'engine', level = 99 }) == nil)
now = now + 2000
check('an unknown part is refused', start(1, 'performance', 50, { mod = 'nos', level = 1 }) == nil)
now = now + 2000
check('a part you don\'t carry is refused', start(1, 'performance', 50, { mod = 'brakes', level = 1 }) == nil)
now = now + 2000
local far = vehicle(51, 'FAR1', vector3(300, 0, 0))
check('a vehicle across the map is refused', start(1, 'performance', 51, { mod = 'engine', level = 1 }) == nil)
now = now + 2000
local d = start(1, 'performance', 50, { mod = 'engine', level = 3 })
check('the server picks how long installing takes', d == Config.Times.performance, d)
from(1, 'vanta-mechanicjob:server:Finish', 'performance')
check('finishing early installs nothing and keeps the part', items[1].veh_engine == 1 and #sentTo('vanta-mechanicjob:client:Apply') == 0)
now = now + 2000
start(1, 'performance', 50, { mod = 'engine', level = 3 })
now = now + Config.Times.performance
from(1, 'vanta-mechanicjob:server:Finish', 'performance')
local apply = lastSent('vanta-mechanicjob:client:Apply')
check('after the time, the part is used', items[1].veh_engine == 0)
check('the change goes to the client that owns the vehicle', apply and apply.target == 2 and apply.args[1] == 50)
check('with the level the server checked', apply and apply.args[2].props.modEngine == 3)
check('and is saved into the owned vehicle\'s mods by the server', decoded('OWNED1').modEngine == 3 and decoded('OWNED1').color1 == 3)
items[1].veh_turbo = 1
now = now + 2000
start(1, 'performance', 50, { mod = 'turbo', on = true })
now = now + Config.Times.performance
from(1, 'vanta-mechanicjob:server:Finish', 'performance')
check('turbo is a toggle (sent so it can also be switched off)', lastSent('vanta-mechanicjob:client:Apply').args[2].toggles[18] == true and decoded('OWNED1').modTurbo == true)

-- walking off or swapping the vehicle in between
items[1].veh_brakes = 2
now = now + 2000
start(1, 'performance', 50, { mod = 'brakes', level = 1 })
move(1, vector3(100, 0, 0))
now = now + Config.Times.performance
from(1, 'vanta-mechanicjob:server:Finish', 'performance')
check('walking away before it\'s done installs nothing', items[1].veh_brakes == 2)
move(1, vector3(0, 0, 0))
now = now + 2000
start(1, 'performance', 50, { mod = 'brakes', level = 1 })
car.plate = 'OTHER1'
now = now + Config.Times.performance
from(1, 'vanta-mechanicjob:server:Finish', 'performance')
check('a different vehicle at the end installs nothing', items[1].veh_brakes == 2)
car.plate = 'OWNED1'
now = now + 2000
start(1, 'performance', 50, { mod = 'brakes', level = 1 })
from(1, 'vanta-mechanicjob:server:Cancel')
check('a cancelled job can\'t be finished later', (function()
    now = now + Config.Times.performance
    from(1, 'vanta-mechanicjob:server:Finish', 'performance')
    return items[1].veh_brakes == 2
end)())

-- ── repair kits ──
local wreck = vehicle(52, 'NPC1', vector3(1, 1, 0), { engine = 300.0, body = 900.0 })
items[2].repairkit = 1
now = now + 2000
check('anyone can use a repair kit (Config.RepairKitsNeedJob = false)', start(2, 'repairkit', 52) == Config.Times.repairkit)
now = now + Config.Times.repairkit
from(2, 'vanta-mechanicjob:server:Finish', 'repairkit')
apply = lastSent('vanta-mechanicjob:client:Apply')
check('a repair kit adds health picked by the server, capped at 1000', apply.target == 2 and apply.args[2].props.engineHealth == 550.0 and apply.args[2].props.bodyHealth == 1000.0)
check('and is used up', items[2].repairkit == 0)
check('a kit repair isn\'t billable work for a civilian', call('vanta-mechanicjob:server:OpenWork', 2) == 0)
now = now + 2000
check('no kit, no repair', start(2, 'repairkit', 52) == nil)
items[2].tirerepairkit = 1
now = now + 2000
check('a wheel that doesn\'t exist is refused', start(2, 'tirerepairkit', 52, { wheel = 9 }) == nil)
now = now + 2000
start(2, 'tirerepairkit', 52, { wheel = 4 })
now = now + Config.Times.tirerepairkit
from(2, 'vanta-mechanicjob:server:Finish', 'tirerepairkit')
check('a tyre is fixed', lastSent('vanta-mechanicjob:client:Apply').args[2].repair == 'tire' and lastSent('vanta-mechanicjob:client:Apply').args[2].wheel == 4)

-- ── worn parts ──
local st = Mech.Status('OWNED1')
check('saved wear is loaded per plate (unknown parts dropped, values clamped)', st.parts.brakes == 40 and st.parts.radiator == 100 and st.parts.nonsense == nil and st.distance == 12000)
local status = call('vanta-mechanicjob:server:GetStatus', 2, 50)
check('a civilian can\'t read a vehicle\'s parts', status == nil)
status = call('vanta-mechanicjob:server:GetStatus', 1, 50)
check('a mechanic next to it can', status and status.parts.brakes == 40 and status.engine == 1000.0)
check('but not from across the map', call('vanta-mechanicjob:server:GetStatus', 1, 51) == nil)
now = now + 2000
check('repairing a part needs its materials', start(1, 'part', 50, { part = 'brakes' }) == nil)
items[1].copper = 2
now = now + 2000
check('a part that doesn\'t exist is refused', start(1, 'part', 50, { part = 'spoiler' }) == nil)
now = now + 2000
start(1, 'part', 50, { part = 'brakes' })
now = now + Config.Times.part
from(1, 'vanta-mechanicjob:server:Finish', 'part')
check('the server repairs the part and takes the materials', st.parts.brakes == 100 and items[1].copper == 0)
check('and saves it for the owned vehicle', decoded('OWNED1', 'status').brakes == 100)

-- ── distance and wear, measured by the server ──
car.seats[-1] = 1002
Mech.Track(2000)
car.coords = vector3(102, 0, 0)
rolls = { 0.1 }
Mech.Track(2000)
check('driving is measured from the vehicle\'s position', math.floor(st.distance) == 12100, st.distance)
check('and the server rolls the wear', st.parts.axle == 99 or st.parts.brakes == 99 or st.parts.clutch == 99 or st.parts.fuel == 99 or st.parts.radiator == 99)
car.coords = vector3(5000, 0, 0)
Mech.Track(2000)
check('a teleport isn\'t counted as driving', math.floor(st.distance) == 12100)
car.seats[-1] = nil
car.seats[0] = 1002
car.coords = vector3(5100, 0, 0)
Mech.Track(2000)
check('a passenger doesn\'t add distance', math.floor(st.distance) == 12100)
check('getting out saves the distance', db.OWNED1.drivingdistance == 12100)
car.seats[0] = nil
car.coords = vector3(2, 0, 0)
local boat = vehicle(53, 'BOAT1', vector3(0, 2, 0), { vtype = 'boat' })
boat.seats[-1] = 1002
Mech.Track(2000)
boat.coords = vector3(0, 60, 0)
Mech.Track(2000)
check('boats and aircraft aren\'t tracked', Mech.Status('BOAT1').distance == 0)
boat.seats[-1] = nil
local engineHits = #sentTo('vanta-mechanicjob:client:EngineWear')
st.engineAt = st.distance - Config.DistanceDamage.every + 50
car.seats[-1] = 1002
Mech.Track(2000)
car.coords = vector3(102, 0, 0)
Mech.Track(2000)
check('engine wear every so many meters, sent to the driver', #sentTo('vanta-mechanicjob:client:EngineWear', 2) == engineHits + 1)
car.seats[-1] = nil
Mech.Track(2000)
car.coords = vector3(2, 0, 0)

-- ── cosmetic kits ──
check('a change without an unpacked kit does nothing', not Mech.ApplyCosmetic(1, { modType = 0, index = 1 }))
items[1].veh_exterior = 1
now = now + 2000
start(1, 'cosmetic', 50, { item = 'veh_exterior' })
now = now + Config.Times.cosmetic
from(1, 'vanta-mechanicjob:server:Finish', 'cosmetic')
check('unpacking a kit uses it and opens its menu', items[1].veh_exterior == 0 and lastSent('vanta-mechanicjob:client:CosmeticMenu').args[1] == 'veh_exterior')
check('a slot that isn\'t on the exterior list is refused (e.g. the engine)', not Mech.ApplyCosmetic(1, { modType = 11, index = 4 }))
now = now + 1000
check('so is a nonsense index', not Mech.ApplyCosmetic(1, { modType = 0, index = 'x' }))
now = now + 1000
check('a spoiler is fine', Mech.ApplyCosmetic(1, { modType = 0, index = 2 }) and decoded('OWNED1').modSpoilers == 2)
check('changes can\'t be spammed', not Mech.ApplyCosmetic(1, { modType = 1, index = 2 }))
now = now + 1000
move(1, vector3(80, 0, 0))
check('nor made from far away', not Mech.ApplyCosmetic(1, { modType = 1, index = 2 }))
move(1, vector3(0, 0, 0))
now = now + Config.CosmeticSession * 1000
check('the kit runs out after a while', not Mech.ApplyCosmetic(1, { modType = 1, index = 2 }))
check('neon colours come from the config list', Mech.Cosmetic.veh_neons({ color = 'Red', left = true }).neonColor[1] == 255 and Mech.Cosmetic.veh_neons({ color = 'Rainbow' }) == nil)
check('custom colours are clamped to 0-255', Mech.Cosmetic.veh_xenons({ enabled = true, color = { r = 999, g = 0, b = 0 } }) == nil)
check('xenons can be switched off', Mech.Cosmetic.veh_xenons({ enabled = false }).modXenon == false)
check('tint ids are checked', Mech.Cosmetic.veh_tint({ id = 99 }) == nil and Mech.Cosmetic.veh_tint({ id = 3 }).windowTint == 3)

-- ── paint booth ──
local booth = Config.Shops.mechanic.paint
move(1, booth)
local paintCar = vehicle(54, 'OWNED2', vector3(booth.x + 2, booth.y, booth.z), { owner = 1 })
db.OWNED2 = { citizenid = 'C1', mods = json.encode({}), status = json.encode({}), drivingdistance = 0 }
move(2, vector3(booth.x + 1, booth.y, booth.z))
check('a civilian can\'t paint', start(2, 'paint', 54, { mode = 'custom', color = { r = 1, g = 2, b = 3 }, section = 'primary' }) == nil)
move(5, booth)
now = now + 2000
check('a Benny\'s mechanic can\'t use LS Customs\' booth', start(5, 'paint', 54, { mode = 'custom', color = { r = 1, g = 2, b = 3 }, section = 'primary' }) == nil)
move(5, vector3(0, 1, 0))
now = now + 2000
check('a paint that isn\'t in the list is refused', start(1, 'paint', 54, { mode = 'preset', category = 'Metallic', primary = 9999 }) == nil)
now = now + 2000
check('a made-up category is refused', start(1, 'paint', 54, { mode = 'preset', category = 'Gold', primary = 1 }) == nil)
now = now + 2000
d = start(1, 'paint', 54, { mode = 'preset', category = 'Metallic', primary = 2, wheel = 1 })
check('painting takes PaintTime per section', d == 2 * Config.PaintTime * 1000, d)
check('the car is held still while painting', paintCar.frozen == true)
check('spray is shown to players nearby only', #sentTo('vanta-mechanicjob:client:startParticles', 2) == 1 and #sentTo('vanta-mechanicjob:client:startParticles', 3) == 0)
now = now + 2000
check('one paint job per car at a time', start(5, 'paint', 54, { mode = 'custom', color = { r = 1, g = 2, b = 3 }, section = 'primary' }) == nil)
now = now + d
from(1, 'vanta-mechanicjob:server:Finish', 'paint')
apply = lastSent('vanta-mechanicjob:client:Apply')
check('the paint is the config\'s colour index', apply.args[2].props.color1 == Config.Paints.Metallic[2].id and apply.args[2].props.wheelColor == Config.Paints.Metallic[1].id)
check('and is saved', decoded('OWNED2').color1 == Config.Paints.Metallic[2].id)
check('the car is released afterwards', paintCar.frozen == false)
now = now + 2000
start(1, 'paint', 54, { mode = 'custom', color = { r = 10, g = 20, b = 30 }, section = 'secondary', finish = 'matte' })
check('a custom colour paint', paintCar.frozen == true)
now = now + 60000 -- the painter never finishes
advance(0)
check('a painter who never finishes doesn\'t leave the car frozen', paintCar.frozen == false)
from(1, 'vanta-mechanicjob:server:Cancel')
move(1, vector3(0, 0, 0))

-- ── nitrous ──
local nosCar = vehicle(55, 'NOS1', vector3(1, 0, 0), { owner = 2 })
move(2, vector3(1, 0, 0))
nosCar.seats[-1] = 1002
check('no bottle, no boost', call('vanta-mechanicjob:server:GetNitrous', 2, 55) == 0)
from(2, 'vanta-mechanicjob:server:Nitrous', 55, true)
check('boosting without a bottle shows no flames', #sentTo('vanta-mechanicjob:client:NitrousFlames') == 0)
items[1].nitrous = 1
now = now + 2000
start(1, 'nitrous', 55)
now = now + Config.Times.nitrous
from(1, 'vanta-mechanicjob:server:Finish', 'nitrous')
check('installing fills the bottle', call('vanta-mechanicjob:server:GetNitrous', 2, 55) == 100 and items[1].nitrous == 0)
check('only the driver can read it', call('vanta-mechanicjob:server:GetNitrous', 1, 55) == 0)
from(2, 'vanta-mechanicjob:server:Nitrous', 55, true)
now = now + 5000
from(2, 'vanta-mechanicjob:server:Nitrous', 55, false)
check('the server empties the bottle by the time spent boosting', math.abs(Mech.NitrousLevel('NOS1') - (100 - 5 * Config.NitrousPerSecond)) < 0.01, Mech.NitrousLevel('NOS1'))
check('the driver is told the real level', math.abs((lastSent('vanta-mechanicjob:client:NitrousLevel').args[1] or 0) - 70) < 0.01)
check('flames go to players nearby, not everyone', #sentTo('vanta-mechanicjob:client:NitrousFlames', 3) == 0 and #sentTo('vanta-mechanicjob:client:NitrousFlames', 1) == 2)
from(1, 'vanta-mechanicjob:server:Nitrous', 55, true)
check('a passenger or bystander can\'t use it', Mech.NitrousLevel('NOS1') > 69.9 and not (function() now = now + 3000 return Mech.NitrousLevel('NOS1') < 69 end)())
nosCar.seats[-1] = nil

-- ── tuner chip ──
items[1].tunerlaptop = 1
local before = #sentTo('vanta-mechanicjob:client:openChip')
useables.tunerlaptop(1, { name = 'tunerlaptop' })
check('the tuner needs you to be driving', #sentTo('vanta-mechanicjob:client:openChip') == before)
nosCar.seats[-1] = 1001
useables.tunerlaptop(1, { name = 'tunerlaptop' })
check('then it opens and the server marks the plate', #sentTo('vanta-mechanicjob:client:openChip') == before + 1 and call('vanta-mechanicjob:server:checkTune', 2, 55) == true)
useables.tunerlaptop(2, { name = 'tunerlaptop' })
check('civilians can\'t use it', #sentTo('vanta-mechanicjob:client:openChip', 2) == 0)
nosCar.seats[-1] = nil

-- ── usable items ──
useables.veh_engine(2, { name = 'veh_engine' })
check('a civilian using a performance part gets nothing', #sentTo('vanta-mechanicjob:client:installPart', 2) == 0)
useables.veh_engine(1, { name = 'veh_engine' })
check('a mechanic gets the install menu', sentTo('vanta-mechanicjob:client:installPart', 1)[1].args[1] == 'engine')
useables.repairkit(2, { name = 'repairkit' })
check('anyone can use a repair kit', #sentTo('vanta-mechanicjob:client:UseKit', 2) == 1)
check('every cosmetic kit is usable', useables.veh_interior and useables.veh_exterior and useables.veh_wheels and useables.veh_neons and useables.veh_xenons and useables.veh_tint and useables.veh_plates)

-- ── stash ──
local stashAt = Config.Shops.mechanic.stash
from(2, 'vanta-mechanicjob:server:OpenStash', 'mechanic')
check('a civilian can\'t open the shop stash', #sentTo('OpenInventory') == 0)
move(5, stashAt)
from(5, 'vanta-mechanicjob:server:OpenStash', 'mechanic')
check('nor another shop\'s mechanic', #sentTo('OpenInventory') == 0)
move(4, stashAt)
from(4, 'vanta-mechanicjob:server:OpenStash', 'mechanic')
check('nor an off-duty mechanic', #sentTo('OpenInventory') == 0)
from(1, 'vanta-mechanicjob:server:OpenStash', 'mechanic')
check('nor from across the map', #sentTo('OpenInventory') == 0)
move(1, stashAt)
from(1, 'vanta-mechanicjob:server:OpenStash', 'mechanic')
check('an on-duty employee at the stash can', #sentTo('OpenInventory') == 1 and sentTo('OpenInventory')[1].args[1] == 'mechanic_stash')

-- ── shop vehicles ──
local garageAt = Config.Shops.mechanic.vehicles.withdraw
check('a vehicle can\'t be taken from far away', call('vanta-mechanicjob:server:TakeVehicle', 1, 'mechanic', 'flatbed') == nil)
move(1, garageAt)
check('a model that isn\'t on the list is refused', call('vanta-mechanicjob:server:TakeVehicle', 1, 'mechanic', 'adder') == nil)
local netId = call('vanta-mechanicjob:server:TakeVehicle', 1, 'mechanic', 'flatbed')
check('a listed model is spawned by the server', netId ~= nil and ents[netId].plate:match('^MECH%d%d%d%d$'))
check('with keys from the server', keysGiven[1] and keysGiven[1].src == 1 and keysGiven[1].plate == ents[netId].plate)
check('and not again straight away', call('vanta-mechanicjob:server:TakeVehicle', 1, 'mechanic', 'flatbed') == nil)
move(2, garageAt)
check('a civilian gets nothing', call('vanta-mechanicjob:server:TakeVehicle', 2, 'mechanic', 'flatbed') == nil)
check('Benny\'s has no garage (qb\'s was at 0,0,0)', call('vanta-mechanicjob:server:TakeVehicle', 5, 'bennys', 'flatbed') == nil)
local stolen = vehicle(56, 'PLAYER9', garageAt, { owner = 2 })
ents[netId].seats[-1] = nil
stolen.seats[-1] = 1001
from(1, 'vanta-mechanicjob:server:StoreVehicle', 'mechanic')
check('a customer\'s car can\'t be "stored" (deleted) at the garage', ents[56] ~= nil)
stolen.seats[-1] = nil
ents[netId].seats[-1] = 1001
from(1, 'vanta-mechanicjob:server:StoreVehicle', 'mechanic')
check('a shop vehicle can', deleted[netId] == true)
move(1, vector3(0, 0, 0))

-- ── billing ──
local w = Mech.OpenWork(1)
local expected = Config.Billing.Prices.performance * 2 + Config.Billing.Prices.part + Config.Billing.Prices.cosmetic + Config.Billing.Prices.paint + Config.Billing.Prices.nitrous
check('finished work is priced from the server config', w and w.total == expected, w and w.total)
move(3, vector3(500, 0, 0))
now = now + 10000
from(1, 'vanta-mechanicjob:server:Bill', 3)
check('a customer far away can\'t be billed', #invoices == 0)
move(2, vector3(1, 0, 0))
now = now + 10000
from(2, 'vanta-mechanicjob:server:Bill', 1)
check('a civilian can\'t bill anyone', #invoices == 0)
from(1, 'vanta-mechanicjob:server:Bill', 2)
local inv = invoices[1]
check('the mechanic bills the customer next to them by vanta-banking invoice', inv and inv.kind == 'invoice' and inv.senderType == 'job' and inv.sender == 'mechanic' and inv.recipient == 'C2')
check('for the server\'s total', inv and inv.amount == expected)
check('and the work is cleared', Mech.OpenWork(1) == nil)
now = now + 10000
from(1, 'vanta-mechanicjob:server:Bill', 2)
check('the same work can\'t be billed twice', #invoices == 1)
check('/mechbill exists', commands.mechbill ~= nil)

-- ── admin ──
check('/fix is admin only', commands.fix.perm == 'admin')
car.seats[-1] = 1001
st.parts.brakes = 10
commands.fix.fn(1, {})
check('/fix resets the plate\'s parts and repairs the car', st.parts.brakes == 100 and lastSent('vanta-mechanicjob:client:Apply').args[2].repair == 'everything')
car.seats[-1] = nil

-- ── leaving ──
items[1].veh_suspension = 1
now = now + 2000
start(1, 'paint', 54, { mode = 'custom', color = { r = 10, g = 20, b = 30 }, section = 'primary' })
_G.source = 1
for _, fn in ipairs(handlers.playerDropped) do fn() end
_G.source = nil
check('a painter leaving releases the car', paintCar.frozen == false)

-- ── exports ──
check('wear exports', _G.export_GetVehicleStatus and _G.export_GetVehicleStatus('owned1').brakes == 100 and _G.export_GetDrivingDistance('OWNED1') > 0)

-- ── every text key exists ──
for _, file in ipairs({ 'server/main.lua', 'server/status.lua', 'server/work.lua', 'client/main.lua', 'client/repair.lua',
    'client/performance.lua', 'client/cosmetic.lua', 'client/nitrous.lua', 'client/tunerchip.lua', 'lib/client.lua' }) do
    local f = assert(io.open(file, 'rb'))
    local src = f:read('a')
    f:close()
    for key in src:gmatch("Lang:t%('([%w_%.]+)'") do
        if key:sub(-1) ~= '.' then check('English has ' .. key, Lang:t(key) ~= key) end
    end
end
for kind in pairs(Config.Billing.Prices) do check('English has work.' .. kind, Lang:t('work.' .. kind) ~= 'work.' .. kind) end
for mod in pairs(Config.PerformanceMods) do check('English has work.' .. mod, Lang:t('work.' .. mod) ~= 'work.' .. mod) end
for _, s in ipairs({ 'primary', 'secondary', 'pearlescent', 'wheel' }) do check('English has menu.' .. s, Lang:t('menu.' .. s) ~= 'menu.' .. s) end

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)

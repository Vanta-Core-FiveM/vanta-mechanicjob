-- A test harness for the server files and feature modules: fake natives, a fake Vanta Core, inventory,
-- banking, keys and database, run with stock Lua 5.4. A module test starts with
--   local H = dofile('tools/harness.lua')
--   H.loadServer({ 'config/modules/parts.lua' }, { 'server/modules/parts.lua' })
-- then drives the server through H.start / H.finish / H.from / H.call and checks with H.check.
-- It ends with H.done() (prints the count and exits 1 on any failure). Run from the repo root.
local H = {}

local failures, passes = 0, 0
local realPrint = print
function H.check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
function H.done()
    realPrint(('%d passed, %d failed'):format(passes, failures))
    os.exit(failures == 0 and 0 or 1)
end
print = function() end

--- Loads a resource file the way FiveM would (backtick hashes, compound assignment).
function H.loadFile(path)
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
function H.now() return now end
--- Moves the clock on (and runs SetTimeouts that are due).
function H.advance(ms)
    now = now + ms
    for i = #timeouts, 1, -1 do if timeouts[i].at <= now then table.remove(timeouts, i).fn() end end
end
function CreateThread() end
function Wait() end
function GetConvar(_, d) return d end
function GetCurrentResourceName() return 'vanta-mechanicjob' end
function GetPlayerName(src) return 'P' .. src end
H.started = { ['vanta-banking'] = true, ['vanta-vehiclekeys'] = true, ['vanta-inventory'] = true }
function GetResourceState(name) return H.started[name] and 'started' or 'missing' end

-- math.random: ranges give their minimum; chances take the next of H.rolls (default 0.99: they fail)
H.rolls = {}
math.random = function(a, b)
    if a and b then return a end
    return table.remove(H.rolls, 1) or 0.99
end

-- ── entities ──
local ents = {}
H.ents = ents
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
H.deleted = {}
function DeleteEntity(e) H.deleted[e] = true ents[e] = nil end

local online = {}
function GetPlayers() local l = {} for id in pairs(online) do l[#l + 1] = tostring(id) end table.sort(l) return l end
function GetPlayerPed(id) id = tonumber(id) return online[id] and (1000 + id) or 0 end

-- ── events ──
local sent, net, handlers = {}, {}, {}
H.sent, H.net, H.handlers, H.logs = sent, net, handlers, {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
function RegisterNetEvent(name, fn) net[name] = fn end
function AddEventHandler(name, fn) handlers[name] = handlers[name] or {} table.insert(handlers[name], fn) end
function TriggerEvent(name, ...)
    if name == 'qb-log:server:CreateLog' then H.logs[#H.logs + 1] = { ... } end
    for _, fn in ipairs(handlers[name] or {}) do fn(...) end
end
--- A client event `name` sent by player src.
function H.from(src, name, ...) _G.source = src net[name](...) _G.source = nil end
function H.sentTo(name, target)
    local list = {}
    for _, e in ipairs(sent) do if e.name == name and (not target or e.target == target) then list[#list + 1] = e end end
    return list
end
function H.lastSent(name) for i = #sent, 1, -1 do if sent[i].name == name then return sent[i] end end end
--- Runs every handler of a server event as player src (e.g. 'playerDropped').
function H.fire(src, name, ...) _G.source = src for _, fn in ipairs(handlers[name] or {}) do fn(...) end _G.source = nil end

-- ── json (a registry: the tests only need round trips) ──
local jstore, nextJson = {}, 0
local function copy(t) if type(t) ~= 'table' then return t end local c = {} for k, v in pairs(t) do c[k] = copy(v) end return c end
H.copy = copy
json = {
    encode = function(t) nextJson = nextJson + 1 local key = 'J' .. nextJson jstore[key] = copy(t) return key end,
    decode = function(s) if not jstore[s] then error('bad json') end return copy(jstore[s]) end,
}

-- ── database: player_vehicles (H.db[plate]) and vanta_mech_vehicles (H.mechdb[plate] = json) ──
H.db, H.mechdb, H.queries = {}, {}, {}
--- Adds an owned vehicle row.
function H.ownVehicle(plate, citizenid, mods)
    H.db[plate] = { citizenid = citizenid or 'C0', mods = json.encode(mods or {}), status = json.encode({}), drivingdistance = 0 }
end
MySQL = {
    scalar = { await = function(q, p)
        H.queries[#H.queries + 1] = q
        if q:find('FROM vanta_mech_vehicles') then return H.mechdb[p[1]] end
        local row = H.db[p[1]]
        if not row then return nil end
        if q:find('SELECT 1') then return 1 end
        if q:find('mods') then return row.mods end
    end },
    single = { await = function(_, p) return H.db[p[1]] end },
    query = { await = function() return {} end },
    insert = function(q, p)
        H.queries[#H.queries + 1] = q
        if q:find('vanta_mech_vehicles') then H.mechdb[p[1]] = p[2] end
    end,
    update = function(q, p)
        H.queries[#H.queries + 1] = q
        if q:find('SET mods') then H.db[p[2]].mods = p[1]
        elseif q:find('SET status') then H.db[p[3]].status, H.db[p[3]].drivingdistance = p[1], p[2] end
    end,
}
--- A saved column decoded (default player_vehicles.mods).
function H.decoded(plate, field) return json.decode(H.db[plate][field or 'mods']) end

-- ── fake core, inventory, banking, keys ──
local players = {}
H.players, H.callbacks, H.commands, H.useables, H.notes, H.aces, H.items, H.invoices, H.keysGiven = players, {}, {}, {}, {}, {}, {}, {}, {}
local inventory = {
    HasItem = function(_, src, name, amount) return ((H.items[src] or {})[name] or 0) >= (amount or 1) end,
    RemoveItem = function(_, src, name, amount)
        amount = amount or 1
        if ((H.items[src] or {})[name] or 0) < amount then return false end
        H.items[src][name] = H.items[src][name] - amount
        return true
    end,
    AddItem = function(_, src, name, amount)
        H.items[src] = H.items[src] or {}
        H.items[src][name] = (H.items[src][name] or 0) + (amount or 1)
        return true
    end,
    OpenInventory = function(_, src, id, data) sent[#sent + 1] = { name = 'OpenInventory', target = src, args = { id, data } } end,
}
H.banking = {
    CreateInvoice = function(_, opts) H.invoices[#H.invoices + 1] = opts return #H.invoices end,
    AddMoney = function() return true end,
    RemoveMoney = function() return true end,
    GetAccountBalance = function() return 0 end,
}
local vehiclekeys = { GiveKeys = function(_, src, plate) H.keysGiven[#H.keysGiven + 1] = { src = src, plate = plate } return true end }
local spawned = 0
local Core = {
    Functions = {}, Commands = {}, Config = { Integrations = { Inventory = 'vanta-inventory' } },
    Shared = { Items = setmetatable({}, { __index = function(_, k) return { name = k, label = k } end }), Jobs = {}, Vehicles = {} },
}
H.Core = Core
function Core.Functions.GetPlayer(id) return players[id] end
function Core.Functions.Notify(id, text, kind) H.notes[#H.notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) H.callbacks[name] = fn end
function Core.Functions.CreateUseableItem(name, fn) H.useables[name] = fn end
function Core.Functions.HasPermission(id, perm) return H.aces[id] and H.aces[id][perm] or false end
function Core.Functions.SpawnVehicle(src, model, coords)
    spawned = spawned + 1
    local id = 900 + spawned
    ents[id] = { type = 2, plate = 'TEMP', coords = vector3(coords.x, coords.y, coords.z), model = joaat(model), vtype = 'automobile', seats = { [-1] = GetPlayerPed(src) }, owner = src }
    return id
end
function Core.Commands.Add(name, _, _, _, fn, perm) H.commands[name] = { fn = fn, perm = perm } end
H.exports = {
    ['vanta-core'] = { GetCoreObject = function() return Core end, ExecuteSqlFile = function() return true end },
    ['vanta-inventory'] = inventory,
    ['vanta-banking'] = H.banking,
    ['vanta-vehiclekeys'] = vehiclekeys,
}
exports = setmetatable({}, {
    __call = function(_, name, fn) _G['export_' .. name] = fn end,
    __index = function(_, name) return H.exports[name] end,
})

-- ── people and vehicles ──
--- A player at pos with job (default unemployed). Returns the fake Player.
function H.join(id, pos, job)
    online[id] = true
    local P = { PlayerData = { source = id, citizenid = 'C' .. id, metadata = {}, job = job or { name = 'unemployed', type = 'none', onduty = false } }, Functions = {} }
    function P.Functions.SetMetaData(key, value) P.PlayerData.metadata[key] = value end
    players[id] = P
    ents[1000 + id] = { type = 1, coords = pos }
    H.items[id] = {}
    return P
end
function H.leave(id) H.fire(id, 'playerDropped') online[id], players[id], ents[1000 + id] = nil, nil, nil end
function H.mechanic(name, duty) return { name = name or 'mechanic', label = 'LS Customs', type = 'mechanic', onduty = duty ~= false } end
function H.vehicle(id, plate, pos, opts)
    opts = opts or {}
    ents[id] = { type = 2, plate = plate, coords = pos, model = joaat(opts.model or 'sultan'), vtype = opts.vtype or 'automobile', seats = {}, owner = opts.owner, engine = opts.engine, body = opts.body }
    return ents[id]
end
function H.move(id, pos) ents[1000 + id].coords = pos end

-- ── driving the server ──
function H.call(name, src, ...)
    local r
    H.callbacks[name](src, function(v) r = v end, ...)
    return r
end
--- Asks to start a job; returns its duration or nil. Moves the clock on first (past the start rate limit).
function H.start(src, kind, netId, data)
    H.advance(2000)
    return H.call('vanta-mechanicjob:server:Start', src, kind, netId, data)
end
--- Waits `wait` ms (default: long enough) and asks to finish.
function H.finish(src, kind, wait)
    H.advance(wait or 60000)
    H.from(src, 'vanta-mechanicjob:server:Finish', kind)
end
function H.lastNote(id) for i = #H.notes, 1, -1 do if H.notes[i].id == id then return H.notes[i] end end end

--- Loads the core shared and server files, then the given module config and server files.
function H.loadServer(configs, servers)
    H.loadFile('../vanta-core/shared/locale.lua')
    H.loadFile('locales/en.lua')
    H.loadFile('config/config.lua')
    H.loadFile('config/const.lua')
    for _, f in ipairs(configs or {}) do H.loadFile(f) end
    for _, f in ipairs({ 'server/main.lua', 'server/api.lua', 'server/status.lua', 'server/work.lua' }) do H.loadFile(f) end
    for _, f in ipairs(servers or {}) do H.loadFile(f) end
end

--- Checks every Lang:t('key') used in these files has English text.
function H.checkLangKeys(files)
    for _, file in ipairs(files) do
        local f = assert(io.open(file, 'rb'))
        local src = f:read('a')
        f:close()
        for key in src:gmatch("Lang:t%('([%w_%.]+)'") do
            if key:sub(-1) ~= '.' then H.check(file .. ': English has ' .. key, Lang:t(key) ~= key) end
        end
    end
end

return H

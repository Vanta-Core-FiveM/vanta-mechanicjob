-- Parts crafting and shop equipment on the server.
--   Bench:  the recipes live only here. The server checks the shop, the distance to the bench, the skill
--           level, the toolkit and the materials, picks the time (faster with more skill), and only after
--           that time takes the materials, gives the result and the XP.
--   Lifts:  the server finds the car on the lift, freezes it and moves it up or down itself; the state is
--           in GlobalState ('mechLift:<shop>:<n>') so every client draws the same thing.
--   Jack:   a 'jack' Work() job puts a car_jack under one wheel (the jack leaves your pockets until it's
--           lowered again); the jacked wheel is the vehicle's 'mechJack' state bag, seen by everyone.
--   Hoist:  engine work happens next to a shop's engine hoist.
-- Work() jobs listed in Config.WorkNeeds are checked against all of this at start AND at finish.

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return math.floor(v)
end

-- ── Recipes (server only: clients see only what the bench page is sent) ─────────────────────────────
-- id: unique; item: what it makes; amount: how many per craft; level: skill it needs; time: ms per craft
-- at that level; xp: per craft; group: the page's tab; materials: taken per craft.
-- noToolkit: can be made without a mech_toolkit (the toolkit itself).

-- Tiered parts: the part's base materials times the tier's multiplier, plus the tier's extras.
local PART_MATERIALS = {
    engine = { steel_plate = 2, copper_wire = 1, fasteners = 2 },
    brakes = { steel = 3, fasteners = 1, rubber = 1 },
    transmission = { steel_plate = 2, metalscrap = 2, fasteners = 2 },
    suspension = { coil_spring = 2, steel = 1, rubber = 1 },
    turbo = { aluminum = 3, steel_plate = 1, fasteners = 1 },
}
local TIER_RECIPE = {
    C = { level = 1, mult = 1, time = 12000, xp = 8 },
    B = { level = 2, mult = 2, time = 18000, xp = 15, extra = { copper_wire = 1 } },
    A = { level = 3, mult = 3, time = 24000, xp = 25, extra = { circuit_board = 1, carbon = 1 } },
    S = { level = 4, mult = 4, time = 32000, xp = 40, extra = { circuit_board = 2, carbon = 3 } },
}
local PART_ORDER = { 'engine', 'transmission', 'brakes', 'suspension', 'turbo' }

local RECIPES = {
    -- service parts
    { id = 'engine_oil', item = 'engine_oil', amount = 1, level = 1, time = 6000, xp = 3, group = 'service', materials = { plastic = 1, metalscrap = 1 } },
    { id = 'spark_plugs', item = 'spark_plugs', amount = 1, level = 1, time = 6000, xp = 3, group = 'service', materials = { copper = 1, metalscrap = 1 } },
    { id = 'air_filter', item = 'air_filter', amount = 1, level = 1, time = 5000, xp = 3, group = 'service', materials = { plastic = 1, rubber = 1 } },
    { id = 'coolant', item = 'coolant', amount = 1, level = 1, time = 5000, xp = 3, group = 'service', materials = { plastic = 1, copper = 1 } },
    { id = 'tyre_set', item = 'tyre_set', amount = 1, level = 1, time = 10000, xp = 5, group = 'service', materials = { rubber = 6, steel = 1 } },
    { id = 'car_battery', item = 'car_battery', amount = 1, level = 2, time = 10000, xp = 6, group = 'service', materials = { copper_wire = 2, plastic = 2, metalscrap = 2 } },
    -- materials (from the base vanta-core ones)
    { id = 'steel_plate', item = 'steel_plate', amount = 1, level = 1, time = 4000, xp = 1, group = 'materials', materials = { steel = 2 } },
    { id = 'copper_wire', item = 'copper_wire', amount = 2, level = 1, time = 4000, xp = 1, group = 'materials', materials = { copper = 2 } },
    { id = 'coil_spring', item = 'coil_spring', amount = 1, level = 1, time = 4000, xp = 1, group = 'materials', materials = { steel = 2 } },
    { id = 'fasteners', item = 'fasteners', amount = 4, level = 1, time = 3000, xp = 1, group = 'materials', materials = { metalscrap = 2 } },
    { id = 'circuit_board', item = 'circuit_board', amount = 1, level = 3, time = 8000, xp = 4, group = 'materials', materials = { copper_wire = 2, plastic = 1 } },
    { id = 'carbon', item = 'carbon', amount = 1, level = 3, time = 8000, xp = 4, group = 'materials', materials = { plastic = 3, metalscrap = 1 } },
    -- tools
    { id = 'mech_toolkit', item = 'mech_toolkit', amount = 1, level = 1, time = 10000, xp = 5, group = 'tools', noToolkit = true, materials = { steel = 4, plastic = 2, fasteners = 2 } },
    { id = 'car_jack', item = 'car_jack', amount = 1, level = 2, time = 12000, xp = 6, group = 'tools', materials = { steel_plate = 2, coil_spring = 1, fasteners = 2 } },
}

for _, tier in ipairs(Config.TierOrder or { 'C', 'B', 'A', 'S' }) do
    local t = TIER_RECIPE[tier]
    for _, part in ipairs(PART_ORDER) do
        if t and PART_MATERIALS[part] then
            local materials = {}
            for item, n in pairs(PART_MATERIALS[part]) do materials[item] = n * t.mult end
            for item, n in pairs(t.extra or {}) do materials[item] = (materials[item] or 0) + n end
            local item = ('veh_%s_%s'):format(part, tier:lower())
            RECIPES[#RECIPES + 1] = { id = item, item = item, amount = 1, level = t.level, time = t.time, xp = t.xp, group = 'tier', materials = materials }
        end
    end
end

local RECIPE = {}
for _, r in ipairs(RECIPES) do RECIPE[r.id] = r end

local function label(item)
    local info = Core.Shared.Items[item]
    return info and info.label or item
end

local function scaled(list, n)
    local out = {}
    for item, amount in pairs(list) do out[item] = amount * n end
    return out
end

--- ms for `amount` crafts of `recipe` at skill `level`: each level above the recipe's is faster.
local function craftTime(recipe, level, amount)
    local factor = math.max(Config.Crafting.MinSpeed, 1 - Config.Crafting.SpeedPerLevel * math.max(0, level - recipe.level))
    return math.floor(recipe.time * amount * factor)
end

local function needsToolkit(recipe) return Config.Crafting.NeedToolkit and not recipe.noToolkit end

-- ── The bench ──────────────────────────────────────────────────────────────

Crafting = {} -- (global for the tests)
local pending = {} -- [src] = { shop, id, amount, startedAt, duration }

--- The shop's equipment if src may use its bench and is standing at it.
local function bench(src, shop)
    local eq = type(shop) == 'string' and Config.ShopEquipment[shop]
    if not eq or not eq.bench or not Config.Shops[shop] then return nil end
    if Config.Crafting.RequireJob then
        if not Mech.ShopAccess(src, shop) then return nil end
    elseif not Core.Functions.GetPlayer(src) then
        return nil
    end
    if Mech.Dist(Mech.Coords(src), eq.bench) > Config.Crafting.Distance then return nil end
    return eq
end

--- What the bench page shows: every recipe, whether it's unlocked, its time at your level, and which
--- materials you carry enough of for one craft.
function Crafting.Info(src, shop)
    if not bench(src, shop) then return nil end
    local skill = Mech.Skill.Get(src) or { level = 0, xp = 0 }
    local inv = Mech.Inventory()
    local list = {}
    for i, r in ipairs(RECIPES) do
        local materials = {}
        for item, n in pairs(r.materials) do
            materials[#materials + 1] = { item = item, label = label(item), amount = n, have = inv:HasItem(src, item, n) == true }
        end
        table.sort(materials, function(a, b) return a.label < b.label end)
        list[i] = {
            id = r.id, item = r.item, label = label(r.item), amount = r.amount, level = r.level, group = r.group,
            locked = skill.level < r.level, time = craftTime(r, math.max(skill.level, r.level), 1), xp = r.xp,
            materials = materials,
        }
    end
    return {
        shop = shop, recipes = list, maxAmount = Config.Crafting.MaxAmount,
        skill = { level = skill.level, xp = skill.xp, next = skill.next },
        toolkit = not Config.Crafting.NeedToolkit or inv:HasItem(src, 'mech_toolkit', 1) == true,
    }
end

--- Starts a batch. Returns { duration, label, amount } or nil (with a notification saying why).
function Crafting.Start(src, shop, id, amount)
    local p = pending[src]
    if p and Mech.Now() - p.startedAt < p.duration + 10000 then return Mech.Notify(src, 'crafting.busy', 'error') end
    if not Mech.RateLimit(src, 'craft', 1000) then return nil end
    if not bench(src, shop) then return nil end
    local recipe = type(id) == 'string' and RECIPE[id]
    amount = int(amount, 1, Config.Crafting.MaxAmount)
    if not recipe or not amount then return nil end
    local level = Mech.Skill.Level(src)
    if level < recipe.level then return Mech.Notify(src, 'skill.too_low', 'error', { level = recipe.level }) end
    if needsToolkit(recipe) and not Mech.HasItems(src, { mech_toolkit = 1 }) then return Mech.Notify(src, 'crafting.no_toolkit', 'error') end
    if not Mech.HasItems(src, scaled(recipe.materials, amount)) then return Mech.Notify(src, 'error.no_materials', 'error') end
    local duration = craftTime(recipe, level, amount)
    pending[src] = { shop = shop, id = recipe.id, amount = amount, startedAt = Mech.Now(), duration = duration }
    return { duration = duration, label = label(recipe.item), amount = amount * recipe.amount }
end

--- Finishes it: only after the server's time, still at the bench, with the skill, toolkit and materials.
function Crafting.Finish(src)
    local p = pending[src]
    pending[src] = nil
    if not p then return false end
    if Mech.Now() - p.startedAt < p.duration - 300 then return false end -- the client skipped the wait
    local recipe = RECIPE[p.id]
    if not bench(src, p.shop) or Mech.Skill.Level(src) < recipe.level then return false end
    if needsToolkit(recipe) and not Mech.HasItems(src, { mech_toolkit = 1 }) then return Mech.Notify(src, 'crafting.no_toolkit', 'error') or false end
    local materials = scaled(recipe.materials, p.amount)
    if not Mech.TakeItems(src, materials, 'vanta-mechanicjob:craft') then
        Mech.Notify(src, 'error.no_materials', 'error')
        return false
    end
    local count = recipe.amount * p.amount
    local inv = Mech.Inventory()
    if not inv:AddItem(src, recipe.item, count, false, false, 'vanta-mechanicjob:craft') then
        for item, n in pairs(materials) do inv:AddItem(src, item, n, false, false, 'vanta-mechanicjob:craft refund') end
        Mech.Notify(src, 'crafting.full', 'error')
        return false
    end
    Mech.ItemBox(src, recipe.item, 'add')
    Mech.Skill.AddXP(src, recipe.xp * p.amount, 'craft ' .. recipe.id)
    Mech.Notify(src, 'crafting.crafted', 'success', { amount = count, item = label(recipe.item) })
    return true
end

function Crafting.Cancel(src) pending[src] = nil end

Core.Functions.CreateCallback('vanta-mechanicjob:server:CraftingInfo', function(source, cb, shop)
    cb(Crafting.Info(source, shop))
end)

Core.Functions.CreateCallback('vanta-mechanicjob:server:CraftStart', function(source, cb, shop, id, amount)
    cb(Crafting.Start(source, shop, id, amount))
end)

RegisterNetEvent('vanta-mechanicjob:server:CraftFinish', function() Crafting.Finish(source) end)
RegisterNetEvent('vanta-mechanicjob:server:CraftCancel', function() Crafting.Cancel(source) end)

-- ── Lifts ──────────────────────────────────────────────────────────────────

local lifts = {} -- [id] = { shop, spot, state = 'down'|'raising'|'up'|'lowering', height, veh, base, seq }
for shop, eq in pairs(Config.ShopEquipment) do
    for i, spot in ipairs(eq.lifts or {}) do
        lifts[('%s:%d'):format(shop, i)] = { shop = shop, spot = spot, state = 'down', height = 0.0, seq = 0 }
    end
end

local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

--- Every client reads this (the lift's platform and whether the car is up).
local function publish(id, lift)
    lift.seq = lift.seq + 1
    GlobalState['mechLift:' .. id] = {
        state = lift.state, height = lift.height, from = lift.from, to = lift.to, time = lift.moveTime, seq = lift.seq,
        netId = lift.veh and NetworkGetNetworkIdFromEntity(lift.veh) or nil,
    }
end
for id, lift in pairs(lifts) do publish(id, lift) end

--- The car standing on a lift spot (closest to its centre), if any.
local function vehicleOn(spot)
    local best, bestDist
    for _, veh in ipairs(GetAllVehicles()) do
        if DoesEntityExist(veh) then
            local c = GetEntityCoords(veh)
            local d = flat(c, spot)
            if d <= Config.Lift.Radius and math.abs(c.z - spot.z) <= 1.5 and (not bestDist or d < bestDist) then best, bestDist = veh, d end
        end
    end
    return best
end

local function liftOf(veh)
    for id, lift in pairs(lifts) do if lift.veh == veh then return lift, id end end
end

--- Is the car up on a lift (all the way, and still standing on it)?
local function onRaisedLift(veh)
    local lift = liftOf(veh)
    return lift ~= nil and lift.state == 'up' and DoesEntityExist(veh) and flat(GetEntityCoords(veh), lift.spot) <= Config.Lift.Radius + 0.5
end

local jacks = {} -- [vehicle] = { wheel, by = src }

local STEP = 100 -- ms between the server's moves of a car on a moving lift
local function move(id, lift, up, veh)
    lift.state = up and 'raising' or 'lowering'
    lift.from, lift.to = lift.height, up and Config.Lift.Height or 0.0
    lift.moveTime = math.floor(Config.Lift.Time * math.abs(lift.to - lift.from) / Config.Lift.Height)
    lift.started = Mech.Now()
    if up and veh then
        lift.veh, lift.base = veh, GetEntityCoords(veh).z
        FreezeEntityPosition(veh, true)
    end
    publish(id, lift)
    local function step()
        local t = lift.moveTime > 0 and math.min(1, (Mech.Now() - lift.started) / lift.moveTime) or 1
        lift.height = lift.from + (lift.to - lift.from) * t
        if lift.veh and not DoesEntityExist(lift.veh) then lift.veh = nil end
        if lift.veh then
            local c = GetEntityCoords(lift.veh)
            SetEntityCoords(lift.veh, c.x, c.y, lift.base + lift.height, false, false, false, false)
        end
        if t < 1 then return SetTimeout(STEP, step) end
        lift.state = up and 'up' or 'down'
        if not up and lift.veh then
            FreezeEntityPosition(lift.veh, false)
            lift.veh = nil
        end
        publish(id, lift)
    end
    step()
end

--- Raises (up = true) or lowers a shop lift. Only that shop's on-duty mechanics, at the controls.
function Crafting.Lift(src, id, up)
    local lift = type(id) == 'string' and lifts[id]
    if not lift or not Mech.ShopAccess(src, lift.shop) then return false end
    if Mech.Dist(Mech.Coords(src), lift.spot) > Config.Lift.ControlDistance then return false end
    if not Mech.RateLimit(src, 'lift', 1000) then return false end
    if lift.state == 'raising' or lift.state == 'lowering' then return Mech.Notify(src, 'crafting.lift_moving', 'error') or false end
    if up == (lift.state == 'up') then return false end
    local veh
    if up then
        veh = vehicleOn(lift.spot)
        if veh then
            if GetPedInVehicleSeat(veh, -1) ~= 0 then return Mech.Notify(src, 'crafting.lift_occupied', 'error') or false end
            if jacks[veh] then return Mech.Notify(src, 'crafting.lift_jacked', 'error') or false end
            if Mech.Ignored(veh) or liftOf(veh) then return Mech.Notify(src, 'error.cant_do', 'error') or false end
        end
    end
    move(id, lift, up, veh)
    return true
end

RegisterNetEvent('vanta-mechanicjob:server:Lift', function(id, up) Crafting.Lift(source, id, up == true) end)

-- ── Car jack ───────────────────────────────────────────────────────────────

local function moving(veh)
    local v = GetEntityVelocity(veh)
    return v and math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) > 0.5
end

local function giveJack(src)
    if not Core.Functions.GetPlayer(src) then return end
    Mech.Inventory():AddItem(src, 'car_jack', 1, false, false, 'vanta-mechanicjob:jack')
    Mech.ItemBox(src, 'car_jack', 'add')
end

local function setJack(veh, wheel)
    Entity(veh).state:set('mechJack', wheel, true)
end

Mech.Actions.jack = {
    job = false, -- anyone with a jack can change a tyre
    check = function(_, veh, _, data)
        local wheel = int(data.wheel, 0, 7)
        if not wheel or not Config.WheelBones[wheel] or Mech.Ignored(veh) then return nil end
        if jacks[veh] then return nil, 'crafting.already_jacked' end
        if liftOf(veh) then return nil, 'crafting.on_lift' end
        if GetPedInVehicleSeat(veh, -1) ~= 0 then return nil, 'crafting.lift_occupied' end
        if moving(veh) then return nil, 'crafting.moving' end
        return { items = { car_jack = 1 }, duration = Config.Jack.Time, wheel = wheel } -- the jack goes under the car
    end,
    finish = function(src, veh, _, job)
        if jacks[veh] or liftOf(veh) or moving(veh) then return giveJack(src) end -- someone beat you to it
        jacks[veh] = { wheel = job.wheel, by = src }
        FreezeEntityPosition(veh, true)
        setJack(veh, job.wheel)
        Mech.Notify(src, 'crafting.jacked', 'success')
    end,
}

-- Lowering: whoever put the jack there, or an on-duty mechanic. The jack goes back into their pockets.
Mech.Actions.unjack = {
    job = false,
    check = function(src, veh)
        local j = jacks[veh]
        if not j then return nil end
        if j.by ~= src and not Mech.MechanicJob(src, true) then return nil end
        return { duration = Config.Jack.LowerTime }
    end,
    finish = function(src, veh)
        if not jacks[veh] then return end
        jacks[veh] = nil
        FreezeEntityPosition(veh, false)
        setJack(veh, nil)
        giveJack(src)
        Mech.Notify(src, 'crafting.jack_lowered', 'success')
    end,
}

-- ── Engine hoist ───────────────────────────────────────────────────────────

--- The shop whose hoist the car is next to (and that src may use).
local function hoistFor(src, veh)
    local here = GetEntityCoords(veh)
    for shop, eq in pairs(Config.ShopEquipment) do
        if eq.hoist and Config.Shops[shop] and Mech.ShopAccess(src, shop) and Mech.Dist(here, eq.hoist) <= Config.Hoist.Radius then return shop end
    end
end

-- ── Work that needs the equipment (Config.WorkNeeds), checked at start and again at finish ──────────

local function needFor(kind, data)
    local rule = type(kind) == 'string' and Config.WorkNeeds[kind]
    if type(rule) == 'table' then rule = type(data) == 'table' and type(data.part) == 'string' and rule[data.part] or nil end
    return type(rule) == 'string' and rule or nil
end

local function meets(src, veh, need, data)
    if need == 'lift' then return onRaisedLift(veh) end
    if need == 'raised' then return onRaisedLift(veh) or jacks[veh] ~= nil end
    if need == 'wheel' then
        local j = jacks[veh]
        return onRaisedLift(veh) or (j ~= nil and j.wheel == int(type(data) == 'table' and data.wheel, 0, 7))
    end
    if need == 'hoist' then return hoistFor(src, veh) ~= nil end
    return false
end

local required = {} -- [src] = { need, netId, data, hoist, until } for the job src has running

local function hoistBusy(src, shop)
    for other, r in pairs(required) do
        if other ~= src and r.hoist == shop and Mech.Now() < r.untilAt then return true end
    end
    return false
end

-- Wraps the shared job runner (server/work.lua) without changing it: the equipment check runs after
-- every other start check passed, and again just before the job finishes.
local baseStart, baseFinish, baseCancel = Mech.Start, Mech.Finish, Mech.Cancel

function Mech.Start(src, kind, netId, data)
    local duration = baseStart(src, kind, netId, data)
    if not duration then return nil end -- (leaves any running job's requirement alone)
    local need = needFor(kind, data)
    if not need then
        required[src] = nil
        return duration
    end
    local veh = Mech.FindVehicle(src, netId)
    local shop = veh and need == 'hoist' and hoistFor(src, veh)
    local err = 'crafting.needs_' .. need
    local ok = veh ~= nil and meets(src, veh, need, data)
    if ok and shop and hoistBusy(src, shop) then ok, err = false, 'crafting.hoist_busy' end
    if not ok then
        required[src] = nil
        baseCancel(src)
        return Mech.Notify(src, err, 'error')
    end
    required[src] = { need = need, netId = tonumber(netId), data = data, hoist = shop or nil, untilAt = Mech.Now() + duration + 10000 }
    return duration
end

function Mech.Finish(src, kind)
    local r = required[src]
    required[src] = nil
    if r then
        local veh = Mech.FindVehicle(src, r.netId)
        if not veh or not meets(src, veh, r.need, r.data) then
            baseCancel(src)
            Mech.Notify(src, 'crafting.not_raised', 'error')
            return false
        end
    end
    return baseFinish(src, kind)
end

function Mech.Cancel(src)
    required[src] = nil
    return baseCancel(src)
end

-- For other modules: what equipment a car is on
Mech.Equipment = {
    OnLift = onRaisedLift,
    Jacked = function(veh) return jacks[veh] and jacks[veh].wheel or nil end,
    Hoist = hoistFor,
    Needs = needFor,
}

-- ── Cleanup ────────────────────────────────────────────────────────────────

AddEventHandler('entityRemoved', function(entity)
    local j = jacks[entity]
    if j then
        jacks[entity] = nil
        giveJack(j.by) -- the car is gone; the jack isn't
    end
    for id, lift in pairs(lifts) do
        if lift.veh == entity then
            lift.veh = nil
            publish(id, lift)
        end
    end
end)

AddEventHandler('playerDropped', function()
    pending[source], required[source] = nil, nil
end)

-- The car jack: anyone can use one (tyre changes at the roadside); the client says which wheel.
Core.Functions.CreateUseableItem('car_jack', function(source)
    if not Core.Functions.GetPlayer(source) then return end
    TriggerClientEvent('vanta-mechanicjob:client:useJack', source)
end)

-- Tests for crafting and shop equipment (config/modules/crafting.lua, server/modules/crafting.lua): the
-- bench, lifts, the car jack, the engine hoist and the equipment checks on other Work() jobs.
-- Usage (from the repo root): lua tools/test_crafting.lua
local H = dofile('tools/harness.lua')
local check = H.check

-- Natives the harness doesn't fake: global and entity state bags, every vehicle, moving an entity, speed
GlobalState = {}
H.bags = {}
function Entity(e)
    return { state = setmetatable({ set = function(_, key, value) H.bags[e] = H.bags[e] or {} H.bags[e][key] = value end },
        { __index = function(_, key) return (H.bags[e] or {})[key] end }) }
end
function GetAllVehicles()
    local list = {}
    for id, e in pairs(H.ents) do if e.type == 2 then list[#list + 1] = id end end
    table.sort(list)
    return list
end
function SetEntityCoords(e, x, y, z) H.ents[e].coords = vector3(x, y, z) end
function GetEntityVelocity(e) return H.ents[e].vel or vector3(0, 0, 0) end

H.loadServer({ 'config/modules/crafting.lua', 'config/modules/parts.lua' }, { 'server/modules/crafting.lua', 'server/modules/parts.lua' })

local EQ = Config.ShopEquipment.mechanic
local function at(v, dx, dy) return vector3(v.x + (dx or 0), v.y + (dy or 0), v.z) end
local function xpTo(src, xp) H.players[src].PlayerData.metadata.mechskill = xp end
local function craft(src, id, amount, shop)
    H.advance(2000)
    return H.call('vanta-mechanicjob:server:CraftStart', src, shop or 'mechanic', id, amount)
end
local function craftFinish(src, wait)
    H.advance(wait or 0)
    H.from(src, 'vanta-mechanicjob:server:CraftFinish')
end
local function runLift(ms) for _ = 1, math.ceil(ms / 100) + 1 do H.advance(100) end end
local function lift(src, id, up) H.advance(2000) H.from(src, 'vanta-mechanicjob:server:Lift', id, up) end
local function liftState(id) return GlobalState['mechLift:' .. id] end
local function noteIs(src, key) local n = H.lastNote(src) return n and n.text == Lang:t(key) end

H.join(1, at(EQ.bench), H.mechanic())                  -- LS Customs mechanic at the bench
H.join(2, at(EQ.bench, 1, 0))                          -- a civilian next to the bench
H.join(3, at(EQ.bench, 0, 1), H.mechanic('bennys'))    -- Benny's mechanic, visiting
H.join(4, at(EQ.bench, -1, 0), H.mechanic('mechanic', false)) -- off duty
H.join(5, at(EQ.hoist, 1, 0), H.mechanic())            -- a second LS Customs mechanic

-- ── recipes are server-only ──
check('recipes aren\'t in the shared config', Config.Recipes == nil and Config.Crafting.Recipes == nil)
local info = H.call('vanta-mechanicjob:server:CraftingInfo', 1, 'mechanic')
check('the bench sends recipes to a mechanic at it', info and #info.recipes > 0)
local byId = {}
for _, r in ipairs(info and info.recipes or {}) do byId[r.id] = r end
local items = dofile('items/items.lua')
local base = { steel = true, aluminum = true, rubber = true, plastic = true, copper = true, metalscrap = true }
local missing = {}
for part in pairs(Config.TieredParts) do
    for tier in pairs(Config.Tiers) do
        local id = ('veh_%s_%s'):format(part, tier:lower())
        local r = byId[id]
        if not r or r.level ~= Config.Tiers[tier].level then missing[#missing + 1] = id end
    end
end
check('every tiered part has a recipe at its tier\'s skill level', #missing == 0, table.concat(missing, ' '))
for _, id in ipairs({ 'engine_oil', 'spark_plugs', 'car_battery', 'air_filter', 'tyre_set', 'coolant', 'car_jack', 'mech_toolkit',
    'carbon', 'steel_plate', 'copper_wire', 'coil_spring', 'circuit_board', 'fasteners' }) do
    check(id .. ' has a recipe', byId[id] ~= nil)
end
for _, r in ipairs(info and info.recipes or {}) do
    check(r.id .. ' makes a known item', items[r.item] ~= nil)
    for _, m in ipairs(r.materials) do
        check(r.id .. ' needs known materials (' .. m.item .. ')', items[m.item] ~= nil or base[m.item])
    end
end
check('A tier needs level 3, so it\'s locked at level 1', byId.veh_engine_a and byId.veh_engine_a.locked == true and byId.veh_engine_c.locked == false)

-- ── who may use the bench ──
check('a civilian gets no recipes', H.call('vanta-mechanicjob:server:CraftingInfo', 2, 'mechanic') == nil)
check('nor an off-duty mechanic', H.call('vanta-mechanicjob:server:CraftingInfo', 4, 'mechanic') == nil)
check('nor another shop\'s mechanic (managed shop)', H.call('vanta-mechanicjob:server:CraftingInfo', 3, 'mechanic') == nil)
check('nor an unknown shop', H.call('vanta-mechanicjob:server:CraftingInfo', 1, 'nowhere') == nil)
H.items[1] = { mech_toolkit = 1, steel = 40, metalscrap = 40, plastic = 20, copper = 20, rubber = 20, aluminum = 20,
    steel_plate = 20, copper_wire = 20, fasteners = 40, coil_spring = 10, circuit_board = 5, carbon = 10 }
H.items[2] = H.copy(H.items[1])
H.items[3] = H.copy(H.items[1])
H.items[4] = H.copy(H.items[1])
check('a civilian can\'t craft', craft(2, 'veh_engine_c', 1) == nil and H.items[2].steel_plate == 20)
check('an off-duty mechanic can\'t craft', craft(4, 'veh_engine_c', 1) == nil)
check('another shop\'s mechanic can\'t use this bench', craft(3, 'veh_engine_c', 1) == nil)
H.move(1, at(EQ.bench, 10, 0))
check('crafting away from the bench is refused', craft(1, 'veh_engine_c', 1) == nil)
check('and so is the page', H.call('vanta-mechanicjob:server:CraftingInfo', 1, 'mechanic') == nil)
H.move(1, at(EQ.bench))

-- ── what the client asks for ──
check('an unknown recipe is refused', craft(1, 'veh_engine_x', 1) == nil)
check('a recipe id that isn\'t a string is refused', craft(1, { 'veh_engine_c' }, 1) == nil)
check('amount 0 is refused', craft(1, 'veh_engine_c', 0) == nil)
check('a negative amount is refused', craft(1, 'veh_engine_c', -3) == nil)
check('a fractional amount is refused', craft(1, 'veh_engine_c', 1.5) == nil)
check('more than the batch limit is refused', craft(1, 'veh_engine_c', Config.Crafting.MaxAmount + 1) == nil)
check('a locked tier is refused', craft(1, 'veh_engine_a', 1) == nil and H.lastNote(1).text:find('level 3') ~= nil)
H.items[1].mech_toolkit = 0
check('no toolkit, no crafting', craft(1, 'veh_engine_c', 1) == nil and noteIs(1, 'crafting.no_toolkit'))
local kit = craft(1, 'mech_toolkit', 1)
check('but a toolkit can be made without one', kit ~= nil)
H.from(1, 'vanta-mechanicjob:server:CraftCancel')
H.items[1].mech_toolkit = 1
H.items[1].steel_plate = 1
check('missing materials are refused', craft(1, 'veh_engine_c', 1) == nil and noteIs(1, 'error.no_materials'))
H.items[1].steel_plate = 20
check('materials for one but not three are refused', craft(1, 'veh_engine_c', 11) == nil)

-- ── timing and the result ──
local job = craft(1, 'veh_engine_c', 2)
check('the server picks the time (recipe time x amount at the recipe\'s level)', job and job.duration == 24000 and job.amount == 2, job and job.duration)
check('one batch at a time', craft(1, 'veh_engine_c', 1) == nil and noteIs(1, 'crafting.busy'))
craftFinish(1, 1000)
check('finishing early gives nothing and takes nothing', (H.items[1].veh_engine_c or 0) == 0 and H.items[1].steel_plate == 20)
job = craft(1, 'veh_engine_c', 2)
craftFinish(1, job.duration)
check('after the time the result is given', H.items[1].veh_engine_c == 2)
check('and the materials taken (x2)', H.items[1].steel_plate == 16 and H.items[1].fasteners == 36 and H.items[1].copper_wire == 18)
check('the toolkit isn\'t used up', H.items[1].mech_toolkit == 1)
check('XP for the batch', Mech.Skill.Get(1).xp == 16)
craftFinish(1, 60000)
check('finishing twice gives nothing more', H.items[1].veh_engine_c == 2)

job = craft(1, 'veh_engine_c', 1)
H.move(1, at(EQ.bench, 10, 0))
craftFinish(1, job.duration)
H.move(1, at(EQ.bench))
check('walking off the bench before it\'s done gives nothing', H.items[1].veh_engine_c == 2 and H.items[1].steel_plate == 16)
job = craft(1, 'veh_engine_c', 1)
H.items[1].steel_plate = 0
craftFinish(1, job.duration)
check('materials gone by the end: nothing made', H.items[1].veh_engine_c == 2)
H.items[1].steel_plate = 16
job = craft(1, 'fasteners', 1)
craftFinish(1, job.duration)
check('a recipe can make several', H.items[1].fasteners == 40)

-- more skill: faster, down to the floor
xpTo(1, Config.Skill.Levels[3]) -- level 3
job = craft(1, 'veh_engine_c', 1)
check('two levels above the recipe is faster', job and job.duration == math.floor(12000 * (1 - 2 * Config.Crafting.SpeedPerLevel)), job and job.duration)
H.from(1, 'vanta-mechanicjob:server:CraftCancel')
xpTo(1, Config.Skill.Levels[5]) -- level 5
job = craft(1, 'steel_plate', 1)
check('but never below the floor', job and job.duration == math.floor(4000 * Config.Crafting.MinSpeed), job and job.duration)
H.from(1, 'vanta-mechanicjob:server:CraftCancel')
job = craft(1, 'veh_engine_s', 1)
check('level 5 can craft S parts', job ~= nil)
craftFinish(1, job.duration)
check('and gets one', H.items[1].veh_engine_s == 1 and H.items[1].carbon == 7 and H.items[1].circuit_board == 3)
local before = H.items[1].steel_plate
H.items[1].steel = 4
H.Core.Functions.GetPlayer(1) -- (still loaded)
local full = H.exports['vanta-inventory'].AddItem
H.exports['vanta-inventory'].AddItem = function(self, src, name, n, ...)
    if name == 'steel_plate' then return false end
    return full(self, src, name, n, ...)
end
job = craft(1, 'steel_plate', 2)
craftFinish(1, job.duration)
H.exports['vanta-inventory'].AddItem = full
check('no room for the result: the materials come back', H.items[1].steel == 4 and H.items[1].steel_plate == before and noteIs(1, 'crafting.full'))

-- ── lifts ──
local LIFT = 'mechanic:1'
local spot = EQ.lifts[1]
check('lifts start down for everyone', liftState(LIFT) and liftState(LIFT).state == 'down')
H.move(1, at(spot, 2, 0))
H.move(2, at(spot, 2, 1))
H.move(3, at(spot, 2, -1))
H.ownVehicle('LIFT1', 'C2')
local car = H.vehicle(60, 'LIFT1', at(spot, 0.5, 0), { owner = 2 })
lift(2, LIFT, true)
check('a civilian can\'t raise a lift', liftState(LIFT).state == 'down')
lift(3, LIFT, true)
check('nor another shop\'s mechanic', liftState(LIFT).state == 'down')
lift(1, 'mechanic:9', true)
check('an unknown lift does nothing', liftState('mechanic:9') == nil)
H.move(1, at(spot, 20, 0))
lift(1, LIFT, true)
check('nor from across the room', liftState(LIFT).state == 'down')
H.move(1, at(spot, 2, 0))
car.seats[-1] = GetPlayerPed(2)
lift(1, LIFT, true)
check('not with someone in the driver\'s seat', liftState(LIFT).state == 'down' and noteIs(1, 'crafting.lift_occupied'))
car.seats[-1] = nil

-- tiered transmission needs the lift
xpTo(1, Config.Skill.Levels[2])
H.items[1].veh_transmission_c = 1
check('transmission work needs the car up on a lift', H.start(1, 'tier', 60, { part = 'transmission', tier = 'C' }) == nil and noteIs(1, 'crafting.needs_lift'))

lift(1, LIFT, true)
check('raising: the server freezes the car and says it\'s moving', car.frozen == true and liftState(LIFT).state == 'raising' and liftState(LIFT).netId == 60)
local z0 = spot.z
H.advance(Config.Lift.Time / 2 - 100)
check('halfway it\'s about halfway up', math.abs(car.coords.z - (z0 + Config.Lift.Height / 2)) < 0.2, car.coords.z)
lift(1, LIFT, false)
check('it can\'t be turned round while moving', liftState(LIFT).state == 'raising' and noteIs(1, 'crafting.lift_moving'))
runLift(Config.Lift.Time)
check('then it\'s all the way up', liftState(LIFT).state == 'up' and math.abs(car.coords.z - (z0 + Config.Lift.Height)) < 0.01)
lift(1, LIFT, true)
check('raising a raised lift does nothing', liftState(LIFT).state == 'up')

local d = H.start(1, 'tier', 60, { part = 'transmission', tier = 'C' })
check('on the lift the transmission job starts', d == Config.Tiers.C.time)
check('a second job is refused while the first runs', H.start(1, 'tier', 60, { part = 'engine', tier = 'C' }) == nil)
lift(1, LIFT, false)
runLift(Config.Lift.Time)
check('lowering: down, unfrozen, back where it was', liftState(LIFT).state == 'down' and car.frozen == false and math.abs(car.coords.z - z0) < 0.01)
H.finish(1, 'tier', Config.Tiers.C.time)
check('the car came down mid-job: nothing installed, part kept', H.items[1].veh_transmission_c == 1 and Mech.Vehicle.Get('LIFT1').parts == nil and noteIs(1, 'crafting.not_raised'))

lift(1, LIFT, true)
runLift(Config.Lift.Time)
H.start(1, 'tier', 60, { part = 'transmission', tier = 'C' })
H.finish(1, 'tier', Config.Tiers.C.time)
check('up the whole time: installed', H.items[1].veh_transmission_c == 0 and Mech.Vehicle.Get('LIFT1').parts.transmission == 'C')

-- 'raised' work (brakes) also works on a lift; jacking a car on a lift is refused
H.items[1].veh_brakes_c = 1
d = H.start(1, 'tier', 60, { part = 'brakes', tier = 'C' })
check('brakes on a raised lift start', d ~= nil)
H.from(1, 'vanta-mechanicjob:server:Cancel')
H.items[1].car_jack = 1
check('a car on a lift can\'t be jacked', H.start(1, 'jack', 60, { wheel = 0 }) == nil and noteIs(1, 'crafting.on_lift'))
lift(1, LIFT, false)
runLift(Config.Lift.Time)

-- ── car jack ──
H.move(2, at(spot, 30, 0))
local flat = H.vehicle(61, 'FLAT1', at(spot, 31, 0), { owner = 2 })
H.items[2] = { tirerepairkit = 2 }
check('a tyre repair needs the wheel off the ground', H.start(2, 'tirerepairkit', 61, { wheel = 0 }) == nil and noteIs(2, 'crafting.needs_wheel'))
check('no jack, no jacking', H.start(2, 'jack', 61, { wheel = 0 }) == nil and noteIs(2, 'error.no_materials'))
H.items[2].car_jack = 1
check('a wheel that doesn\'t exist is refused', H.start(2, 'jack', 61, { wheel = 9 }) == nil)
check('a wheel that isn\'t a number is refused', H.start(2, 'jack', 61, { wheel = 'lf' }) == nil)
flat.vel = vector3(5, 0, 0)
check('a moving car can\'t be jacked', H.start(2, 'jack', 61, { wheel = 0 }) == nil and noteIs(2, 'crafting.moving'))
flat.vel = nil
d = H.start(2, 'jack', 61, { wheel = 0 })
check('anyone with a jack can jack a corner (server time)', d == Config.Jack.Time)
H.finish(2, 'jack', 500)
check('finishing early does nothing', H.bags[61] == nil and H.items[2].car_jack == 1)
H.start(2, 'jack', 61, { wheel = 0 })
H.finish(2, 'jack', Config.Jack.Time)
check('jacked: everyone sees the wheel, the car is held still, the jack is under it', H.bags[61].mechJack == 0 and flat.frozen == true and H.items[2].car_jack == 0)
H.items[2].car_jack = 1
check('a jacked car can\'t be jacked again', H.start(2, 'jack', 61, { wheel = 1 }) == nil and noteIs(2, 'crafting.already_jacked'))
check('the wrong wheel still needs a jack', H.start(2, 'tirerepairkit', 61, { wheel = 1 }) == nil)
d = H.start(2, 'tirerepairkit', 61, { wheel = 0 })
check('the jacked wheel can be repaired', d == Config.Times.tirerepairkit)
H.finish(2, 'tirerepairkit')
check('and is', H.items[2].tirerepairkit == 1)

-- a jacked car can't go on a lift
H.move(1, at(spot, 2, 0))
H.ents[61].coords = at(spot, 0.3, 0)
H.ents[60].coords = at(spot, 30, 0)
lift(1, LIFT, true)
check('a jacked car can\'t be lifted', liftState(LIFT).state == 'down' and noteIs(1, 'crafting.lift_jacked'))
H.ents[61].coords = at(spot, 31, 0)
H.ents[60].coords = at(spot, 0.5, 0)

-- lowering: the one who jacked it, or a mechanic
H.join(6, at(spot, 30, 1))
check('a stranger can\'t take your jack', H.start(6, 'unjack', 61, {}) == nil)
d = H.start(2, 'unjack', 61, {})
check('you can lower your own jack', d == Config.Jack.LowerTime)
H.finish(2, 'unjack')
check('lowered: unfrozen, state cleared, jack back in your pockets', flat.frozen == false and H.bags[61].mechJack == nil and H.items[2].car_jack == 2)
check('nothing to lower on a car that isn\'t jacked', H.start(2, 'unjack', 61, {}) == nil)

-- a car that disappears gives the jack back
H.start(2, 'jack', 61, { wheel = 3 })
H.finish(2, 'jack', Config.Jack.Time)
local jacksBefore = H.items[2].car_jack
TriggerEvent('entityRemoved', 61)
check('a jacked car being deleted gives the jack back', H.items[2].car_jack == jacksBefore + 1)

-- ── engine hoist ──
H.move(1, at(EQ.hoist, 1, 0))
xpTo(1, Config.Skill.Levels[2])
H.ownVehicle('HOIST1', 'C2')
local ecar = H.vehicle(70, 'HOIST1', at(EQ.hoist, 8, 0), { owner = 2 })
H.move(1, at(EQ.hoist, 6, 0))
H.items[1].veh_engine_c = 3
check('engine work needs the engine hoist', H.start(1, 'tier', 70, { part = 'engine', tier = 'C' }) == nil and noteIs(1, 'crafting.needs_hoist'))
ecar.coords = at(EQ.hoist, 1.5, 0)
H.move(1, at(EQ.hoist, 2, 1))
d = H.start(1, 'tier', 70, { part = 'engine', tier = 'C' })
check('at the hoist it starts', d == Config.Tiers.C.time)
H.vehicle(71, 'HOIST2', at(EQ.hoist, -1.5, 0))
H.items[5].veh_engine_c = 1
check('the hoist is busy for a second mechanic', H.start(5, 'tier', 71, { part = 'engine', tier = 'C' }) == nil and noteIs(5, 'crafting.hoist_busy'))
H.finish(1, 'tier', Config.Tiers.C.time)
check('the engine goes in', Mech.Vehicle.Get('HOIST1').parts.engine == 'C')
check('then the hoist is free', H.start(5, 'tier', 71, { part = 'engine', tier = 'C' }) ~= nil)
H.from(5, 'vanta-mechanicjob:server:Cancel')
H.move(3, at(EQ.hoist, -2, 1))
H.items[3].veh_engine_c = 1
H.players[3].PlayerData.metadata.mechskill = Config.Skill.Levels[2]
check('another shop\'s mechanic can\'t use this hoist', H.start(3, 'tier', 71, { part = 'engine', tier = 'C' }) == nil)
check('work with no equipment need is unchanged (turbo)', (function()
    H.items[1].veh_turbo_c = 1
    ecar.coords = at(EQ.hoist, 30, 0)
    H.move(1, at(EQ.hoist, 31, 0))
    local ok = H.start(1, 'tier', 70, { part = 'turbo', tier = 'C' }) ~= nil
    H.from(1, 'vanta-mechanicjob:server:Cancel')
    return ok
end)())

-- ── usable jack ──
H.useables.car_jack(2)
check('using a car jack asks the client which wheel', #H.sentTo('vanta-mechanicjob:client:useJack', 2) == 1)

-- ── config sanity ──
for shop, eq in pairs(Config.ShopEquipment) do
    check(shop .. ' is a shop', Config.Shops[shop] ~= nil)
    check(shop .. ' has a bench and a hoist', eq.bench ~= nil and eq.hoist ~= nil)
end
for kind, rule in pairs(Config.WorkNeeds) do
    local rules = type(rule) == 'table' and rule or { rule }
    for _, need in pairs(rules) do check(kind .. ' need has text', Lang:t('crafting.needs_' .. need) ~= 'crafting.needs_' .. need) end
end

H.checkLangKeys({ 'server/modules/crafting.lua', 'client/modules/crafting.lua' })
H.done()

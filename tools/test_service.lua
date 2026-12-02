-- Tests for service & breakdowns (config/modules/service.lua, server/modules/service.lua).
-- Usage (from the repo root): lua tools/test_service.lua
local H = dofile('tools/harness.lua')
local check = H.check

-- vehicle statebags: Entity(veh).state.key / :set(key, value, replicated)
local bags = {}
local BAG = { __index = { set = function(self, k, v) rawset(self, k, v) end } }
function Entity(e)
    bags[e] = bags[e] or setmetatable({}, BAG)
    return { state = bags[e] }
end

H.loadServer({ 'config/modules/service.lua' }, { 'server/modules/service.lua' })
local S = Config.Service
local EFFECT = 'vanta-mechanicjob:client:ServiceEffect'
local function bag(e) return bags[e] or {} end
local function has(list, x) for _, v in ipairs(list or {}) do if v == x then return true end end return false end
local function svc(plate) return (Mech.Vehicle.Get(plate) or {}).service end
local function parts(plate) return export_GetServiceState(plate).parts end
--- Sets a plate's saved service state before the module first reads it.
local function prime(plate, p, dead)
    local full = {}
    for name in pairs(S.Parts) do full[name] = 100 end
    for k, v in pairs(p or {}) do full[k] = v end
    Mech.Vehicle.Save(plate, { service = { parts = full, dead = dead } })
end
local function effects(kind, target)
    local n = 0
    for _, e in ipairs(H.sentTo(EFFECT, target)) do if e.args[2] == kind then n = n + 1 end end
    return n
end

H.join(1, vector3(0, 0, 0), H.mechanic())                 -- on-duty mechanic, skill level 1
H.join(2, vector3(1, 0, 0))                               -- a civilian (the customer / driver)
H.join(3, vector3(0, 1, 0), H.mechanic())                 -- on-duty mechanic, level 3
H.join(4, vector3(0, -1, 0), H.mechanic('mechanic', false)) -- off duty
H.players[3].PlayerData.metadata.mechskill = Config.Skill.Levels[3]

-- ── wear from the server's own distance samples ────────────────────────────
H.ownVehicle('SVC1', 'C2')
local car = H.vehicle(60, 'SVC1', vector3(0, 0, 0), { owner = 2 })
car.seats[-1] = GetPlayerPed(2)
Mech.Track(2000) -- first sample: nothing driven yet
for i = 1, 15 do
    car.coords = vector3(i * 200, 0, 0)
    Mech.Track(2000)
end
local p = parts('SVC1')
check('3 km of driving wears the oil by 3/30ths', math.abs(p.oil - 90) < 0.01, p.oil)
check('and every other part by its own life', math.abs(p.tyres - (100 - 3000 / S.Parts.tyres.life * 100)) < 0.01 and math.abs(p.battery - (100 - 3000 / S.Parts.battery.life * 100)) < 0.01)
check('the base wear tracking still runs', Mech.Status('SVC1').distance == 3000)
check('wear is saved per plate under "service" for owned cars', H.mechdb.SVC1 and json.decode(H.mechdb.SVC1).service.parts.oil < 100)
car.coords = vector3(20000, 0, 0)
Mech.Track(2000)
check('a teleport wears nothing', parts('SVC1').oil == p.oil)
check('a healthy car has no check-engine light', bag(60).checkEngine == nil and bag(60).mechBreakdown == nil)
car.seats[-1] = nil
Mech.Track(2000)

-- nothing a client sends can add or remove wear
local netNames = {}
for name in pairs(H.net) do
    if name:lower():find('service') or name:lower():find('wear') or name:lower():find('obd') or name:lower():find('jump') or name:lower():find('breakdown') then
        netNames[#netNames + 1] = name
    end
end
check('no client event touches service state', #netNames == 0, table.concat(netNames, ', '))
Mech.Service.Drive(2, 'SVC1', -5000)
Mech.Service.Drive(2, 'SVC1', 0 / 0)
check('negative or NaN distance changes nothing', parts('SVC1').oil == p.oil)

-- a dirty air filter wears oil and plugs faster
prime('AIR1', { air = 20 })
Mech.Service.Drive(2, 'AIR1', 1000)
check('a dirty air filter makes the oil wear faster', math.abs(parts('AIR1').oil - (100 - 1000 / S.Parts.oil.life * 100 * S.DirtyAirFactor)) < 0.01, parts('AIR1').oil)

-- ── breakdowns: rolled by the server ───────────────────────────────────────
local lastDriven = nil
--- A car at the workshop with player 2 in the driver's seat (out of the last one).
local function driven(id, plate, opts)
    if lastDriven and H.ents[lastDriven] then H.ents[lastDriven].seats[-1] = nil end
    local v = H.vehicle(id, plate, vector3(1, 1, 0), opts or { owner = 2 })
    v.seats[-1] = GetPlayerPed(2)
    lastDriven = id
    return v
end

-- dead battery
prime('BAT1', { battery = 10 })
local bat = driven(61, 'BAT1')
H.rolls = { 0.5 }
Mech.Service.Drive(2, 'BAT1', S.RollEvery)
check('a weak battery survives a failed roll', not svc('BAT1').dead and bag(61).mechBreakdown == nil)
H.rolls = { 0.01 }
Mech.Service.Drive(2, 'BAT1', 100)
check('rolls happen once per RollEvery meters, not per sample', not svc('BAT1').dead and #H.rolls == 1)
Mech.Service.Drive(2, 'BAT1', S.RollEvery)
check('a weak battery can die', svc('BAT1').dead == true)
check('its statebag says so (the driver\'s client keeps the engine off)', bag(61).mechBreakdown and bag(61).mechBreakdown.battery == true)
check('the check-engine light is on with the codes', bag(61).checkEngine == true and has(bag(61).mechFaults, S.Battery.code) and has(bag(61).mechFaults, S.Parts.battery.code))
check('the owner client stalls the car', effects('dead', 2) == 1)
check('the driver is told', H.lastNote(2).text == Lang:t('service.down_battery'))
H.rolls = {}
prime('BAT0', { battery = 0 })
driven(62, 'BAT0')
Mech.Service.Drive(2, 'BAT0', S.RollEvery)
check('a flat-dead battery always dies', svc('BAT0').dead == true)
prime('BAT2', { battery = 50 })
driven(63, 'BAT2')
H.rolls = { 0.0, 0.0, 0.0 }
Mech.Service.Drive(2, 'BAT2', S.RollEvery * 3)
check('a good battery never dies', not svc('BAT2').dead)
H.rolls = {}

-- jump-starting it
check('no jump-start without cables', H.start(2, 'jumpstart', 61, {}) == nil and H.lastNote(2).text == Lang:t('service.no_cables'))
H.items[2].jumper_cables = 1
check('no jump-start for a battery that isn\'t dead', H.start(2, 'jumpstart', 63, {}) == nil and H.lastNote(2).text == Lang:t('service.battery_ok'))
check('a civilian with cables can jump-start (JumpNeedsJob = false)', H.start(2, 'jumpstart', 61, {}) == S.JumpTime)
H.finish(2, 'jumpstart', 1000)
check('finishing early does nothing', svc('BAT1').dead == true)
H.start(2, 'jumpstart', 61, {})
H.items[2].jumper_cables = 0
H.finish(2, 'jumpstart')
check('cables dropped mid-job: nothing happens', svc('BAT1').dead == true)
H.items[2].jumper_cables = 1
H.start(2, 'jumpstart', 61, {})
H.finish(2, 'jumpstart')
check('a jump-start brings the battery back', not svc('BAT1').dead and svc('BAT1').parts.battery == S.JumpCharge)
check('and keeps the cables', H.items[2].jumper_cables == 1)
check('the statebag is cleared', bag(61).mechBreakdown == nil)
check('the battery is still flagged as weak', bag(61).checkEngine == true and has(bag(61).mechFaults, S.Parts.battery.code) and not has(bag(61).mechFaults, S.Battery.code))
S.JumpNeedsJob = true
Mech.Actions.jumpstart.job = true
H.items[2].jumper_cables = 1
check('with JumpNeedsJob a civilian can\'t', H.start(2, 'jumpstart', 62, {}) == nil)
S.JumpNeedsJob = false
Mech.Actions.jumpstart.job = false
H.items[1].jumper_cables = 1
local xp = Mech.Skill.Get(1).xp
H.start(1, 'jumpstart', 62, {})
H.finish(1, 'jumpstart')
check('a mechanic jump-starting gets a little XP and bills it', Mech.Skill.Get(1).xp == xp + S.JumpXp and Mech.OpenWork(1).kinds.service_jump == 1)

-- overheating
prime('HOT1', { coolant = 10 })
driven(64, 'HOT1')
H.rolls = { 0.01 }
Mech.Service.Drive(2, 'HOT1', S.RollEvery)
check('low coolant can overheat', bag(64).mechBreakdown and bag(64).mechBreakdown.overheat == true and has(bag(64).mechFaults, S.Overheat.code))
local ev = H.lastSent(EFFECT)
check('the owner client drops the engine health', ev.args[2] == 'overheat' and ev.args[3].engine == S.Overheat.engine)
H.advance(S.Overheat.cooldown * 1000 - 5000)
Mech.Service.Scan()
check('it stays overheated during the cooldown', bag(64).mechBreakdown and bag(64).mechBreakdown.overheat == true)
H.advance(6000)
Mech.Service.Scan()
check('after the cooldown the driver can go again', bag(64).mechBreakdown == nil)
check('overheating isn\'t saved (it cools down over a restart too)', svc('HOT1').overheat == nil and svc('HOT1').overheatUntil == nil)
H.rolls = {}

-- flats
prime('FLAT1', { tyres = 15 })
driven(65, 'FLAT1')
H.rolls = { 0.01 }
Mech.Service.Drive(2, 'FLAT1', S.RollEvery)
ev = H.lastSent(EFFECT)
check('worn tyres can go flat (the server picks the wheel)', ev.args[2] == 'flat' and ev.args[3].wheel == S.Flat.wheels[1] and ev.target == 2)
H.rolls = { 0.01 }
Mech.Service.Drive(2, 'FLAT1', S.RollEvery)
check('not again straight away', effects('flat') == 1)
H.rolls = { 0.01, 0.01, 0.01, 0.01, 0.01, 0.01 }
Mech.Service.Drive(2, 'FLAT1', S.Flat.gap)
check('but again after the gap', effects('flat') == 2)
H.rolls = {}

-- limp mode and misfires follow the oil and plugs
prime('LIMP1', { oil = 5, plugs = 20 })
local limp = driven(66, 'LIMP1')
Mech.Service.Scan()
check('low oil puts the car in limp mode', bag(66).mechBreakdown and bag(66).mechBreakdown.limp == true and has(bag(66).mechFaults, S.Limp.code))
check('worn plugs misfire', bag(66).mechBreakdown.misfire == true and has(bag(66).mechFaults, S.Parts.plugs.code))

-- a client rewriting its own car's statebag is undone
Entity(66).state:set('checkEngine', nil, true)
Entity(66).state:set('mechBreakdown', { }, true)
Entity(66).state:set('mechFaults', nil, true)
Mech.Service.Scan()
check('a cleared statebag is put back', bag(66).checkEngine == true and bag(66).mechBreakdown.limp == true and has(bag(66).mechFaults, S.Limp.code))
-- the same plate on a new entity (respawned from a garage) gets its state again
local again = driven(67, 'LIMP1')
Mech.Service.Scan()
check('a respawned car gets its statebags back', bag(67).checkEngine == true and bag(67).mechBreakdown.limp == true)
again.seats[-1] = nil
limp.seats[-1] = GetPlayerPed(2)
lastDriven = 66

-- ── servicing ──────────────────────────────────────────────────────────────
local function cancel(src) H.from(src, 'vanta-mechanicjob:server:Cancel') end
for _, item in ipairs({ 'engine_oil', 'spark_plugs', 'car_battery', 'coolant', 'tyre_set', 'air_filter' }) do
    H.items[1][item], H.items[2][item], H.items[3][item], H.items[4][item] = 5, 5, 5, 5
end
check('a civilian can\'t service a car', H.start(2, 'service', 66, { part = 'oil' }) == nil)
check('nor an off-duty mechanic', H.start(4, 'service', 66, { part = 'oil' }) == nil)
check('an unknown part is refused', H.start(1, 'service', 66, { part = 'turbo' }) == nil)
check('so is a part that isn\'t a string', H.start(1, 'service', 66, { part = { 'oil' } }) == nil)
H.vehicle(68, 'FAR1', vector3(500, 0, 0))
check('a car across the map is refused', H.start(1, 'service', 68, { part = 'oil' }) == nil)
H.vehicle(69, 'BOAT1', vector3(0, 2, 0), { vtype = 'boat' })
check('boats are refused', H.start(1, 'service', 69, { part = 'oil' }) == nil)
check('plugs need skill level 2', H.start(1, 'service', 66, { part = 'plugs' }) == nil and H.lastNote(1).text:find('level 2') ~= nil)
prime('NEW1', {})
H.vehicle(70, 'NEW1', vector3(1, 0, 0))
check('a fresh part can\'t be replaced (no free XP)', H.start(3, 'service', 70, { part = 'oil' }) == nil and H.lastNote(3).text == Lang:t('service.not_needed', { part = Lang:t('service.part_oil') }))
H.items[1].engine_oil = 0
check('no oil, no oil change', H.start(1, 'service', 66, { part = 'oil' }) == nil)
H.items[1].engine_oil = 5
S.Tool = 'mech_toolkit'
check('a configured tool is needed', H.start(1, 'service', 66, { part = 'oil' }) == nil)
H.items[1].mech_toolkit = 1
check('and with it the job starts', H.start(1, 'service', 66, { part = 'oil' }) == S.Parts.oil.time)
cancel(1)
S.Tool = false

xp = Mech.Skill.Get(1).xp
H.start(1, 'service', 66, { part = 'oil' })
H.finish(1, 'service', 1000)
check('finishing early changes nothing', parts('LIMP1').oil == 5 and H.items[1].engine_oil == 5)
H.start(1, 'service', 66, { part = 'oil' })
H.move(1, vector3(100, 0, 0))
H.finish(1, 'service')
H.move(1, vector3(0, 0, 0))
check('walking off mid-job changes nothing', parts('LIMP1').oil == 5 and H.items[1].engine_oil == 5)
H.start(1, 'service', 66, { part = 'oil' })
H.finish(1, 'service')
check('an oil change uses one bottle', H.items[1].engine_oil == 4)
check('and puts the oil back to 100%', parts('LIMP1').oil == 100 and svc('LIMP1').parts.oil == 100)
check('limp mode is gone from the statebag', bag(66).mechBreakdown and not bag(66).mechBreakdown.limp and not has(bag(66).mechFaults, S.Limp.code))
check('the mechanic gets XP', Mech.Skill.Get(1).xp == xp + S.Parts.oil.xp)
check('and it\'s billed as an oil change', Mech.OpenWork(1).kinds.service_oil == 1 and Lang:t('work.service_oil') ~= 'work.service_oil')

H.start(3, 'service', 66, { part = 'plugs' })
H.finish(3, 'service')
check('a level 3 mechanic replaces the plugs, ending the misfire', parts('LIMP1').plugs == 100 and bag(66).mechBreakdown == nil and bag(66).checkEngine == nil)

prime('BAT3', { battery = 95 }, true)
H.vehicle(71, 'BAT3', vector3(1, 0, 0), { owner = 2 })
H.start(1, 'service', 71, { part = 'battery' })
H.finish(1, 'service')
check('a dead battery can always be replaced', not svc('BAT3').dead and svc('BAT3').parts.battery == 100)

prime('HOT2', { coolant = 5 })
driven(72, 'HOT2')
H.rolls = { 0.01 }
Mech.Service.Drive(2, 'HOT2', S.RollEvery)
H.rolls = {}
H.start(1, 'service', 72, { part = 'coolant' })
H.finish(1, 'service')
check('new coolant ends overheating at once', bag(72).mechBreakdown == nil)

prime('TYRE1', { tyres = 30 })
H.vehicle(73, 'TYRE1', vector3(1, 0, 0), { owner = 2 })
H.start(3, 'service', 73, { part = 'tyres' })
H.finish(3, 'service')
check('new tyres fix every wheel on the owner client', effects('tyres', 2) == 1 and parts('TYRE1').tyres == 100)

-- ── OBD scanner ────────────────────────────────────────────────────────────
local OBD = 'vanta-mechanicjob:server:ObdScan'
check('no scanner, no codes', H.call(OBD, 2, 61) == nil and H.lastNote(2).text == Lang:t('service.no_scanner'))
H.items[2].obd_scanner = 1
H.advance(2000)
check('not from across the map', H.call(OBD, 2, 68) == nil)
H.advance(2000)
local rep = H.call(OBD, 2, 61)
check('anyone with a scanner reads a car\'s codes', rep and rep.plate == 'BAT1' and #rep.faults > 0)
check('parts come in the configured order with their condition', rep.parts[1].id == 'oil' and rep.parts[3].id == 'battery' and rep.parts[3].value == S.JumpCharge and rep.parts[3].state == 'bad')
check('faults have their text', rep.faults[1].text ~= nil and not rep.faults[1].text:find('^service%.'))
check('a civilian gets no Replace buttons', rep.canService == false)
check('the scanner is rate limited', H.call(OBD, 2, 61) == nil)
H.items[1].obd_scanner = 1
H.advance(2000)
rep = H.call(OBD, 1, 61)
check('a mechanic does', rep and rep.canService == true)
S.ScannerNeedsJob = true
H.advance(2000)
check('with ScannerNeedsJob a civilian can\'t scan', H.call(OBD, 2, 61) == nil)
S.ScannerNeedsJob = false

-- ── usable items ───────────────────────────────────────────────────────────
H.useables.engine_oil(2)
check('a civilian using engine oil gets nothing', #H.sentTo('vanta-mechanicjob:client:servicePart', 2) == 0)
H.useables.engine_oil(1)
ev = H.sentTo('vanta-mechanicjob:client:servicePart', 1)[1]
check('a mechanic gets the oil change', ev and ev.args[1] == 'oil')
local count = 0
for _, part in pairs(S.Parts) do if H.useables[part.item] then count = count + 1 end end
check('every service part is a usable item', count == 6, count)
H.useables.jumper_cables(2)
check('jumper cables work for anyone', #H.sentTo('vanta-mechanicjob:client:jumpStart', 2) == 1)
H.useables.obd_scanner(2)
check('so does the scanner', #H.sentTo('vanta-mechanicjob:client:obdScan', 2) == 1)

-- ── /fix and exports ───────────────────────────────────────────────────────
prime('FIX1', { oil = 3, battery = 0 }, true)
local fixCar = driven(74, 'FIX1')
H.commands.fix.fn(2)
check('/fix resets the service parts too', parts('FIX1').oil == 100 and not svc('FIX1').dead)
Mech.Service.Scan()
check('and the light goes out', bag(74).checkEngine == nil)
fixCar.seats[-1] = nil
local state = export_GetServiceState(' bat1 ')
check('GetServiceState reads by plate', state and state.parts.battery == S.JumpCharge and state.checkEngine == true)
check('GetServiceState refuses junk', export_GetServiceState(42) == nil)

-- ── persistence ────────────────────────────────────────────────────────────
H.ownVehicle('KEEP1', 'C2')
prime('KEEP1', {})
driven(75, 'KEEP1')
Mech.Service.Drive(2, 'KEEP1', 500)
check('a short drive isn\'t written straight away', json.decode(H.mechdb.KEEP1).service.parts.oil == 100)
Mech.Service.Flush()
check('the flush writes it', json.decode(H.mechdb.KEEP1).service.parts.oil < 100)

-- ── config and text ────────────────────────────────────────────────────────
for _, name in ipairs(S.Order) do
    local part = S.Parts[name]
    check(name .. ' is configured', part and part.item and part.life > 0 and Config.Billing.Prices['service_' .. name])
    check(name .. ' has text', Lang:t('service.part_' .. name) ~= 'service.part_' .. name and Lang:t('service.code_' .. part.code) ~= 'service.code_' .. part.code and Lang:t('work.service_' .. name) ~= 'work.service_' .. name)
end
for _, code in ipairs({ S.Battery.code, S.Overheat.code, S.Limp.code }) do
    check(code .. ' has text', Lang:t('service.code_' .. code) ~= 'service.code_' .. code)
end
for _, kind in ipairs({ 'battery', 'overheat', 'flat', 'limp', 'misfire' }) do
    check('down_' .. kind .. ' has text', Lang:t('service.down_' .. kind) ~= 'service.down_' .. kind)
end
check('the page is registered', has(Config.UiModules, 'service'))
H.checkLangKeys({ 'server/modules/service.lua', 'client/modules/service.lua' })
H.done()

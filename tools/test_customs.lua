-- Tests for customs (config/modules/customs.lua, server/modules/customs.lua): the customs menu's
-- sessions, quotes and orders, the mechanic's install and payment, the dyno and stance.
-- Usage (from the repo root): lua tools/test_customs.lua
local H = dofile('tools/harness.lua')
local check = H.check

-- natives the core harness doesn't need
H.bags = {}
function Entity(e)
    return { state = { set = function(_, key, value) H.bags[e] = H.bags[e] or {} H.bags[e][key] = value end } }
end
function GetEntityVelocity(e)
    local v = H.ents[e].vel or { 0, 0, 0 }
    return vector3(v[1], v[2], v[3])
end
function GetAllVehicles() local l = {} for id, e in pairs(H.ents) do if e.type == 2 then l[#l + 1] = id end end return l end

H.loadServer({ 'config/modules/customs.lua' }, { 'server/modules/customs.lua' })
local Customs = Mech.Customs
local CC, D = Config.Customs, Config.Customs.Dyno
local APPLY = 'vanta-mechanicjob:client:Apply'

local deposits = {}
H.banking.AddMoney = function(_, account, amount) deposits[#deposits + 1] = { account = account, amount = amount } return true end

local function wallet(P, bank)
    P.PlayerData.money = { bank = bank, cash = 0 }
    function P.Functions.RemoveMoney(kind, n)
        if P.PlayerData.money[kind] < n then return false end
        P.PlayerData.money[kind] = P.PlayerData.money[kind] - n
        return true
    end
    function P.Functions.AddMoney(kind, n) P.PlayerData.money[kind] = P.PlayerData.money[kind] + n return true end
    return P
end

local M = CC.Shops.mechanic.menu
local DY = CC.Shops.mechanic.dyno
local function near(p, dx) return vector3(p.x + (dx or 0), p.y, p.z) end

local mech = wallet(H.join(1, near(M, 1), H.mechanic()), 0)                 -- on-duty LS Customs mechanic
local cust = wallet(H.join(2, near(M)), 10000)                             -- the customer
wallet(H.join(3, near(M, 2)), 10000)                                        -- someone else
H.join(4, near(M, 1), H.mechanic('mechanic', false))                        -- off duty
H.join(5, near(M, 1), H.mechanic('bennys'))                                 -- another shop's mechanic
H.ownVehicle('OWNED1', 'C2', { color1 = 3 })
local car = H.vehicle(50, 'OWNED1', near(M), { owner = 2 })
car.seats[-1] = GetPlayerPed(2)

local COUNTS = { mods = { [0] = 3, [1] = 2, [14] = 5, [48] = 2 }, wheels = { [0] = 10, [6] = 4 } }
local function open(src, net, counts) H.advance(2500) return Customs.Open(src, net or 50, counts or COUNTS) end
local function quote(src, list) H.advance(1100) return Customs.Quote(src, list) end
local function ext(slot, index) return { cat = 'exterior', data = { modType = slot, index = index } } end

-- ── opening the menu ───────────────────────────────────────────────────────
check('you need to be in the driver\'s seat', open(3) == nil)
H.ownVehicle('OWNED2', 'C2')
local other = H.vehicle(51, 'OWNED2', near(M, 1))
other.seats[-1] = GetPlayerPed(3)
check('only the owner can order customs for an owned car', open(3, 51) == nil and H.lastNote(3).text == Lang:t('customs.not_yours'))
local boat = H.vehicle(52, 'BOAT1', near(M, 2), { vtype = 'boat' })
boat.seats[-1] = GetPlayerPed(3)
check('boats are refused', open(3, 52) == nil)
local farCar = H.vehicle(53, 'FAR1', vector3(0, 0, 0))
farCar.seats[-1] = GetPlayerPed(3)
H.move(3, vector3(0, 0, 0))
check('not at a shop\'s customs spot: refused', open(3, 53) == nil and H.lastNote(3).text == Lang:t('customs.not_here'))
H.move(3, near(M, 2))
local info = open(2)
check('the owner driving it at the spot can browse', info and info.plate == 'OWNED1' and info.shop == 'mechanic')

-- ── quotes: every option checked against the lists, the car's counts, and priced by the server ──
check('no session, no quote', quote(3, { ext(0, 1) }) == nil)
check('an index the car doesn\'t have is refused', quote(2, { ext(0, 3) }) == nil)
check('a slot that isn\'t a customs option (engine) is refused', quote(2, { ext(11, 1) }) == nil)
check('an interior slot under exterior is refused', quote(2, { ext(14, 1) }) == nil)
check('an unknown category is refused', quote(2, { { cat = 'nitro', data = {} } }) == nil)
check('a wheel past that type\'s count is refused', quote(2, { { cat = 'wheels', data = { wheelType = 6, index = 4 } } }) == nil)
check('an unlisted wheel type is refused', quote(2, { { cat = 'wheels', data = { wheelType = 19, index = 0 } } }) == nil)
check('an unlisted neon colour is refused', quote(2, { { cat = 'neons', data = { color = 'Rainbow', left = true } } }) == nil)
check('an unlisted tint is refused', quote(2, { { cat = 'tint', data = { id = 99 } } }) == nil)
check('an unknown paint list is refused', quote(2, { { cat = 'paint', data = { mode = 'preset', category = 'Gold', primary = 1 } } }) == nil)
check('a bad custom colour is refused', quote(2, { { cat = 'paint', data = { mode = 'custom', section = 'primary', color = { r = 300, g = 0, b = 0 } } } }) == nil)
check('two options for the same slot are refused', quote(2, { ext(0, 1), ext(0, 2) }) == nil)
local many = {}
for i = 1, CC.MaxChanges + 1 do many[i] = ext(0, -1) end
check('too many options are refused', quote(2, many) == nil)
check('an empty order is refused', quote(2, {}) == nil)

local paintPrimary = { cat = 'paint', data = { mode = 'custom', section = 'primary', color = { r = 10, g = 20, b = 30 }, finish = 'matte' } }
local list = {
    ext(0, 2),                                                                   -- spoiler (its own price)
    { cat = 'interior', data = { modType = 14, index = 4 }, price = 1 },         -- a horn ("price" from the client is ignored)
    { cat = 'wheels', data = { wheelType = 6, index = 3 } },
    { cat = 'tint', data = { id = 1 } },
    { cat = 'xenons', data = { enabled = true, id = 2 } },
    paintPrimary,
    { cat = 'paint', data = { mode = 'preset', category = 'Metallic', secondary = 1, pearlescent = 2 } },
}
local P = CC.Prices
local expected = P.slots[0] + P.slots[14] + P.wheels + P.tint + P.xenons + P.paint * 3
local q = quote(2, list)
check('a good order is priced from the server config', q and q.total == expected, q and q.total)
check('with a line per option', q and #q.lines == #list)
check('a custom and a preset paint of the same section clash', quote(2, { paintPrimary, { cat = 'paint', data = { mode = 'preset', category = 'Metallic', primary = 1 } } }) == nil)
q = quote(2, list)

-- the counts are pinned when the menu opens (and capped)
H.from(2, 'vanta-mechanicjob:server:CustomsClose')
check('closing the menu ends the session', quote(2, { ext(0, 1) }) == nil)
open(2, 50, { mods = { [0] = 5000 } })
check('silly counts are capped (an index past them is refused)', quote(2, { ext(0, 5) }) == nil)
open(2)
H.advance(CC.SessionMinutes * 60000 + 1)
check('a session expires', quote(2, { ext(0, 1) }) == nil)
open(2)
car.coords = near(M, 20)
H.move(2, near(M, 20))
check('driving off the spot ends quoting', quote(2, { ext(0, 1) }) == nil and H.lastNote(2).text == Lang:t('customs.not_here'))
car.coords = near(M)
H.move(2, near(M))
car.seats[-1] = GetPlayerPed(3)
check('someone else in the driver\'s seat can\'t use the session', quote(2, { ext(0, 1) }) == nil)
car.seats[-1] = GetPlayerPed(2)
q = quote(2, list)

-- ── accepting: the exact total, a payment method, the customer's own quote ──
check('a wrong quote id is refused', Customs.Accept(2, q.id + 1, q.total, 'bank') == false)
check('a different total is refused', Customs.Accept(2, q.id, q.total - 1, 'bank') == false and H.lastNote(2).text == Lang:t('customs.price_changed'))
check('someone else can\'t accept it', Customs.Accept(3, q.id, q.total, 'bank') == false)
check('an unknown payment method is refused', Customs.Accept(2, q.id, q.total, 'cash') == false)
cust.PlayerData.money.bank = 10
check('paying by bank needs the money', Customs.Accept(2, q.id, q.total, 'bank') == false)
cust.PlayerData.money.bank = 10000
H.started['vanta-banking'] = nil
check('no ordering without vanta-banking', Customs.Accept(2, q.id, q.total, 'bank') == false)
H.started['vanta-banking'] = true
local notesBefore = #H.notes
check('the customer accepts', Customs.Accept(2, q.id, q.total, 'bank') == true and Customs.quotes.OWNED1 ~= nil)
local told = {}
for i = notesBefore + 1, #H.notes do told[H.notes[i].id] = true end
check('the shop\'s on-duty mechanics hear about it', told[1] and not told[4] and not told[5])
check('the money isn\'t taken yet', cust.PlayerData.money.bank == 10000)
check('the quote can\'t be accepted twice', Customs.Accept(2, q.id, q.total, 'bank') == false)

-- ── installing ─────────────────────────────────────────────────────────────
local install = { quote = q.id }
check('a civilian can\'t install', H.start(3, 'customs', 50, install) == nil)
check('nor an off-duty mechanic', H.start(4, 'customs', 50, install) == nil)
check('nor a mechanic of another shop', H.start(5, 'customs', 50, install) == nil)
check('a wrong order id is refused', H.start(1, 'customs', 50, { quote = q.id + 7 }) == nil)
cust.PlayerData.citizenid = 'C9' -- the customer's id now belongs to another character
check('the customer must still be the one who ordered', H.start(1, 'customs', 50, install) == nil and H.lastNote(1).text == Lang:t('customs.customer_gone'))
cust.PlayerData.citizenid = 'C2'
local info2 = H.call('vanta-mechanicjob:server:CustomsOrder', 1, 50)
check('the mechanic sees the order', info2 and info2.total == expected and info2.method == 'bank')
check('a civilian can\'t read it', H.call('vanta-mechanicjob:server:CustomsOrder', 3, 50) == nil)
local dur = H.start(1, 'customs', 50, install)
check('the server picks how long it takes', dur == math.min(CC.InstallTime.max, CC.InstallTime.base + CC.InstallTime.per * #list), dur)
H.finish(1, 'customs', 1000)
check('finishing early installs nothing and takes nothing', #H.sentTo(APPLY) == 0 and cust.PlayerData.money.bank == 10000 and Customs.quotes.OWNED1)
H.start(1, 'customs', 50, install)
H.finish(1, 'customs')
local applies = H.sentTo(APPLY)
local props = applies[#applies].args[2].props
check('the customer pays the quoted total', cust.PlayerData.money.bank == 10000 - expected)
check('into the shop\'s account', deposits[#deposits].account == 'mechanic' and deposits[#deposits].amount == expected)
check('the mods go to the vehicle\'s owner client', applies[#applies].target == 2 and applies[#applies].args[1] == 50)
check('with what was ordered', props.modSpoilers == 2 and props.modHorns == 4 and props.wheels == 6 and props.modFrontWheels == 3
    and props.modBackWheels == 3 and props.windowTint == 1 and props.xenonColor == 2 and props.color1[1] == 10)
check('the matte finish is sent too', applies[1].args[2].finish and applies[1].args[2].finish.index == 12)
check('and saved to player_vehicles.mods', H.decoded('OWNED1').modSpoilers == 2 and H.decoded('OWNED1').pearlescentColor ~= nil)
check('the order is used up', Customs.quotes.OWNED1 == nil and H.start(1, 'customs', 50, install) == nil)
check('the mechanic gets XP', Mech.Skill.Get(1).xp == math.min(CC.Xp.max, CC.Xp.per * #list))
check('and nothing is added to their open work (it\'s paid)', Mech.OpenWork(1) == nil)

-- the customer can't pay by the time it's installed
open(2)
q = quote(2, { ext(1, 1) })
Customs.Accept(2, q.id, q.total, 'bank')
cust.PlayerData.money.bank = 5
local sentBefore = #H.sentTo(APPLY)
H.start(1, 'customs', 50, { quote = q.id })
H.finish(1, 'customs')
check('no money at install: nothing is applied', #H.sentTo(APPLY) == sentBefore and cust.PlayerData.money.bank == 5)
check('and the order is dropped', Customs.quotes.OWNED1 == nil)
cust.PlayerData.money.bank = 10000

-- invoice
open(2)
q = quote(2, { ext(1, 1) })
Customs.Accept(2, q.id, q.total, 'invoice')
H.start(1, 'customs', 50, { quote = q.id })
H.finish(1, 'customs')
local inv = H.invoices[#H.invoices]
check('invoice: the customer is billed the total by the shop', inv and inv.recipient == 'C2' and inv.amount == P.slots[1] and inv.sender == 'mechanic')
check('invoice: nothing is taken from the bank', cust.PlayerData.money.bank == 10000)

-- an order expires, and the car must stay at the spot
open(2)
q = quote(2, { ext(1, 0) })
Customs.Accept(2, q.id, q.total, 'bank')
H.advance(CC.QuoteMinutes * 60000 + 1)
check('an old order can\'t be installed', H.start(1, 'customs', 50, { quote = q.id }) == nil)
open(2)
q = quote(2, { ext(1, 0) })
Customs.Accept(2, q.id, q.total, 'bank')
H.start(1, 'customs', 50, { quote = q.id })
car.coords = near(M, 30)
H.move(1, near(M, 30))
sentBefore = #H.sentTo(APPLY)
H.finish(1, 'customs')
check('a car driven off the spot during the job gets nothing', #H.sentTo(APPLY) == sentBefore and cust.PlayerData.money.bank == 10000)
car.coords = near(M)
H.move(1, near(M, 1))

-- a mechanic's own car: no XP
H.vehicle(54, 'MINE1', near(M, 1)).seats[-1] = GetPlayerPed(1)
mech.PlayerData.money.bank = 10000
open(1, 54)
q = quote(1, { { cat = 'plate', data = { id = 3 } } })
Customs.Accept(1, q.id, q.total, 'bank')
local xp = Mech.Skill.Get(1).xp
H.start(1, 'customs', 54, { quote = q.id })
H.finish(1, 'customs')
check('a mechanic tuning their own car pays but gets no XP', mech.PlayerData.money.bank == 10000 - P.plate and Mech.Skill.Get(1).xp == xp)

-- ── dyno ───────────────────────────────────────────────────────────────────
local dynoCar = H.vehicle(60, 'DYNO1', near(DY), { owner = 3 })
H.move(3, near(DY))
dynoCar.seats[-1] = GetPlayerPed(3)

local function run(profile, opts)
    opts = opts or {}
    H.advance(D.Cooldown + 1)
    dynoCar.vel = { 0, 0, 0 }
    local d = Customs.DynoStart(3, 60)
    if not d then return nil, 'start' end
    local steps = (opts.stopAt or d) // D.Sample
    for i = 1, steps do
        local t = i * D.Sample / 1000
        dynoCar.vel = { profile(t), 0, 0 }
        if opts.during then opts.during(t) end
        H.advance(D.Sample)
    end
    H.advance(opts.extra or 0)
    return Customs.DynoFinish(3, opts.result)
end
-- 0 to 40 m/s in 5 s, then flat: 100 km/h at 3.47 s
local function pull(t) return math.min(40, t * 8) end

check('a dyno run needs the dyno spot', (function() dynoCar.coords = near(M) local r = Customs.DynoStart(3, 60) dynoCar.coords = near(DY) return r end)() == nil)
dynoCar.seats[-1] = nil
H.advance(D.Cooldown + 1)
check('and the driver\'s seat', Customs.DynoStart(3, 60) == nil)
dynoCar.seats[-1] = GetPlayerPed(3)
dynoCar.vel = { 10, 0, 0 }
check('and a standing start', Customs.DynoStart(3, 60) == nil)
check('a run that ends too soon doesn\'t count', run(pull, { stopAt = 5000, result = { top = 40, accel = 3.5 } }) == nil)
check('a top speed the server didn\'t see doesn\'t count', run(pull, { result = { top = 80, accel = 3.5 } }) == nil)
check('an impossible 0-100 doesn\'t count', run(pull, { result = { top = 40, accel = 1.0 } }) == nil)
check('a 0-100 far from what the server saw doesn\'t count', run(pull, { result = { top = 40, accel = 2.0 } }) == nil)
check('a 0-100 when the car never got there doesn\'t count', run(function() return 20 end, { result = { top = 20, accel = 4.0 } }) == nil)
check('faster than any car doesn\'t count', run(function(t) return math.min(130, t * 30) end, { result = { top = 130 } }) == nil)
check('nor when the client shaves it under the limit', run(function(t) return math.min(130, t * 30) end, { result = { top = 119 } }) == nil)
check('a teleport during the run doesn\'t count', run(pull, { result = { top = 40, accel = 3.5 }, during = function(t) if t == 6 then dynoCar.coords = near(DY, 600) end end }) == nil)
dynoCar.coords = near(DY)
check('getting out during the run doesn\'t count', run(pull, { result = { top = 40, accel = 3.5 }, during = function(t) if t == 6 then dynoCar.seats[-1] = nil end end }) == nil)
dynoCar.seats[-1] = GetPlayerPed(3)
check('a late result doesn\'t count', run(pull, { result = { top = 40, accel = 3.5 }, extra = D.Grace + 500 }) == nil)
check('nonsense numbers don\'t count', run(pull, { result = { top = 0 / 0, accel = 3.5 } }) == nil)
local dyno = run(pull, { result = { top = 39.6, accel = 3.42 } })
check('a good run is saved per plate', dyno and dyno.last.top == 39.6 and dyno.last.accel == 3.42 and Mech.Vehicle.Get('DYNO1').customs.dyno.last.top == 39.6)
H.advance(1000)
dynoCar.vel = { 0, 0, 0 }
check('runs have a cooldown', Customs.DynoStart(3, 60) == nil and H.lastNote(3).text == Lang:t('error.slow_down'))
dyno = run(pull, { result = { top = 39.8 } })
check('a run without an upgrade replaces the latest', dyno and dyno.last.top == 39.8 and dyno.before == nil and dyno.last.accel == nil)
Mech.Vehicle.Save('DYNO1', { parts = { engine = 'B' } }) -- the tiered-parts module installs something
dyno = run(function(t) return math.min(45, t * 10) end, { result = { top = 45, accel = 2.8 } })
check('after an upgrade the old result is kept as "before"', dyno and dyno.before.top == 39.8 and dyno.last.top == 45)
D.Limits.sultan = 30.0
check('a model\'s limit caps the top speed', run(pull, { result = { top = 40, accel = 3.5 } }) == nil)
D.Limits.sultan = nil

-- ── stance ─────────────────────────────────────────────────────────────────
local good = { height = 0.08, camberFront = -6, camberRear = -8, offsetFront = 0.04, offsetRear = 0.06 }
local function with(k, v) local c = H.copy(good) c[k] = v return c end
check('stance needs the kit', H.start(1, 'stance', 50, good) == nil and H.lastNote(1).text == Lang:t('customs.no_kit'))
H.items[1].stance_kit = 1
H.items[3].stance_kit = 1
H.items[4].stance_kit = 1
check('a civilian can\'t adjust stance', H.start(3, 'stance', 50, good) == nil)
check('nor an off-duty mechanic', H.start(4, 'stance', 50, good) == nil)
check('a ride height past the limit is refused', H.start(1, 'stance', 50, with('height', 0.5)) == nil)
check('camber past the limit is refused', H.start(1, 'stance', 50, with('camberFront', -40)) == nil)
check('NaN is refused', H.start(1, 'stance', 50, with('offsetRear', 0 / 0)) == nil)
check('a missing value is refused', H.start(1, 'stance', 50, with('offsetFront', nil)) == nil)
check('a vehicle across the map is refused', H.start(1, 'stance', 53, good) == nil)
check('a good stance starts', H.start(1, 'stance', 50, good) == CC.Stance.Time)
H.finish(1, 'stance', 1000)
check('finishing early changes nothing', H.bags[50] == nil)
H.start(1, 'stance', 50, good)
H.items[1].stance_kit = 0
H.finish(1, 'stance')
check('dropping the kit mid-job changes nothing', H.bags[50] == nil)
H.items[1].stance_kit = 1
H.start(1, 'stance', 50, good)
H.finish(1, 'stance')
local saved = Mech.Vehicle.Get('OWNED1').stance
check('stance is saved per plate', saved and saved.height == 0.08 and saved.camberRear == -8 and json.decode(H.mechdb.OWNED1).stance.offsetRear == 0.06)
check('and put on the car\'s state bag for everyone', H.bags[50] and H.bags[50].mechStance.camberFront == -6)
check('the kit is a tool (kept)', H.items[1].stance_kit == 1)
check('the adjustment is billed', Mech.OpenWork(1) and Mech.OpenWork(1).kinds.stance == 1)

-- the same car spawned again gets its stance back
H.vehicle(70, 'OWNED1', vector3(500, 0, 0))
H.fire(nil, 'entityCreated', 70)
H.advance(600)
check('a respawned car gets its stance as it\'s created', H.bags[70] and H.bags[70].mechStance.height == 0.08)
local plateLater = H.vehicle(71, 'TEMP', vector3(500, 0, 0))
H.fire(nil, 'entityCreated', 71)
H.advance(600)
plateLater.plate = 'OWNED1'
H.advance(1600)
check('also when its plate is set a moment later', H.bags[71] and H.bags[71].mechStance.height == 0.08)
H.vehicle(72, 'RANDOM1', vector3(500, 0, 0))
H.fire(nil, 'entityCreated', 72)
H.advance(6000)
check('other cars get nothing', H.bags[72] == nil)

-- after a restart, from the database
local realQuery = MySQL.query.await
MySQL.query.await = function()
    return {
        { plate = 'SAVED1', data = json.encode({ stance = good }) },
        { plate = 'BAD1', data = json.encode({ stance = with('height', 9) }) },
    }
end
H.vehicle(73, 'SAVED1', vector3(600, 0, 0))
H.vehicle(74, 'BAD1', vector3(600, 0, 0))
Customs.LoadStances()
MySQL.query.await = realQuery
check('saved stances are loaded and put on cars already out', Customs.stanced.SAVED1 and H.bags[73] and H.bags[73].mechStance.offsetFront == 0.04)
check('a saved stance past the limits is ignored', Customs.stanced.BAD1 == nil and H.bags[74] == nil)

-- back to stock
H.start(1, 'stance', 50, { height = 0, camberFront = 0, camberRear = 0, offsetFront = 0, offsetRear = 0 })
H.finish(1, 'stance')
check('all zeros removes the stance', Mech.Vehicle.Get('OWNED1').stance == nil and H.bags[50].mechStance == nil and Customs.stanced.OWNED1 == nil)

check('a civilian can\'t read a car\'s stance', H.call('vanta-mechanicjob:server:StanceInfo', 3, 50) == nil)
check('a mechanic next to it can', H.call('vanta-mechanicjob:server:StanceInfo', 1, 50).plate == 'OWNED1')
H.useables.stance_kit(3)
check('a civilian using the kit gets nothing', #H.sentTo('vanta-mechanicjob:client:Stance', 3) == 0)
H.useables.stance_kit(1)
check('a mechanic gets the stance page', #H.sentTo('vanta-mechanicjob:client:Stance', 1) == 1)

-- ── leaving ────────────────────────────────────────────────────────────────
open(2)
q = quote(2, { ext(1, 1) })
Customs.Accept(2, q.id, q.total, 'bank')
H.leave(2)
check('a customer who leaves drops their order', Customs.quotes.OWNED1 == nil and Customs.sessions[2] == nil)

-- ── config ─────────────────────────────────────────────────────────────────
for name, s in pairs(CC.Shops) do
    check(name .. ' is a shop with both spots', Config.Shops[name] and s.menu and s.dyno)
end
check('customs is a page module', (function() for _, n in ipairs(Config.UiModules) do if n == 'customs' then return true end end end)())
for _, k in ipairs({ 'height', 'camberFront', 'camberRear', 'offsetFront', 'offsetRear' }) do
    local lim = CC.Stance.Limits[k]
    check('stance ' .. k .. ' allows stock', lim and lim[1] <= 0 and lim[2] >= 0)
end

H.checkLangKeys({ 'server/modules/customs.lua', 'client/modules/customs.lua' })
H.done()

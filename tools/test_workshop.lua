-- Tests for the workshop module: calls, the tablet's work orders and commission, parts ordering,
-- roadside repairs, the flatbed and the tow rope (config/modules/workshop.lua, server/modules/workshop.lua).
-- Usage (from the repo root): lua tools/test_workshop.lua
local H = dofile('tools/harness.lua')
local check = H.check
H.loadServer({ 'config/modules/workshop.lua' }, { 'server/modules/workshop.lua' })
local W = Mech.Workshop
local C = Config.Workshop
local CB = 'vanta-mechanicjob:server:Workshop'

-- ── fakes this module needs beyond the harness ──
function H.Core.Functions.GetPlayerByCitizenId(cid)
    for _, P in pairs(H.players) do if P.PlayerData.citizenid == cid then return P end end
end
local bankOf = {} -- personal bank money given by AddMoney('bank')
local accounts = { mechanic = 100000, beeker = 0 }
H.banking.RemoveMoney = function(_, acct, amount)
    if (accounts[acct] or 0) < amount then return false end
    accounts[acct] = accounts[acct] - amount
    return true
end
H.banking.AddMoney = function(_, acct, amount) accounts[acct] = (accounts[acct] or 0) + amount return true end
H.banking.GetAccountBalance = function(_, acct) return accounts[acct] or 0 end
local invoiceStatus = {}
local realScalar = MySQL.scalar.await
MySQL.scalar.await = function(q, p)
    if q:find('vbank_invoices') then return invoiceStatus[p[1]] end
    return realScalar(q, p)
end
local keys = {}
H.exports['vanta-vehiclekeys'].HasKeys = function(_, src, plate) return keys[src .. plate] == true end

local G = Config.Shops.mechanic.vehicles.withdraw
local function at(dx, dy) return vector3(G.x + dx, G.y + dy, G.z) end
local function join(id, pos, job)
    local P = H.join(id, pos, job)
    P.PlayerData.charinfo = { firstname = 'P', lastname = tostring(id) }
    P.Functions.AddMoney = function(kind, amount) if kind == 'bank' then bankOf[id] = (bankOf[id] or 0) + amount end return true end
    return P
end
local function boss() local j = H.mechanic() j.grade = { level = 4 } j.isboss = true return j end

join(1, at(0, 0), H.mechanic())                -- on-duty mechanic, grade 0
join(2, at(40, 0))                              -- a customer / caller
join(3, at(1, 0))                               -- another civilian
join(4, at(0, 1), H.mechanic('mechanic', false)) -- off duty
join(5, at(2, 2), boss())                       -- the boss of LS Customs

local function act(src, action, data) return H.call(CB, src, action, data) end
local function lastSentTo(name, target)
    local l = H.sentTo(name, target)
    return l[#l]
end

-- ══ Calls ══════════════════════════════════════════════════════════════════
H.from(2, 'vanta-mechanicjob:server:CallMechanic', 'Flat' .. string.char(10) .. 'tyre on the' .. string.char(13, 9) .. 'highway', { x = 9999, y = 9999, z = 0 })
local call = W.calls[1]
check('a call is made', call ~= nil)
check('the caller\'s position comes from the server, not the client', call and call.coords.x == at(40, 0).x and call.coords.y == at(40, 0).y)
check('control characters are taken out of the message', call and not call.message:find('[%c]'), call and call.message)
check('on-duty mechanics are told', #H.sentTo('vanta-mechanicjob:client:NewCall', 1) == 1)
check('off-duty mechanics and civilians are not', #H.sentTo('vanta-mechanicjob:client:NewCall', 4) == 0 and #H.sentTo('vanta-mechanicjob:client:NewCall', 3) == 0)
H.advance(1000)
H.from(2, 'vanta-mechanicjob:server:CallMechanic', 'again')
check('one open call per caller', W.calls[2] == nil)
H.from(3, 'vanta-mechanicjob:server:CallMechanic', ('x'):rep(500))
check('the message is capped', W.calls[2] and #W.calls[2].message == C.Calls.MaxMessage)
H.advance(1000)
H.from(3, 'vanta-mechanicjob:server:CallMechanic', { 'not', 'text' })
check('a caller with a call can\'t spam more (rate limit)', W.calls[3] == nil)
check('the export works for other resources', type(export_CallMechanic) == 'function')

-- accepting
check('a civilian can\'t open the tablet', act(3, 'tablet') == nil)
check('nor an off-duty mechanic', act(4, 'tablet') == nil)
check('a civilian can\'t accept a call', act(2, 'acceptCall', { id = 2 }) == nil and W.calls[2].status == 'open')
local tab = act(1, 'tablet')
check('the mechanic sees the open calls', tab and #tab.tablet.calls == 2)
check('with a distance worked out on the server', tab and tab.tablet.calls[2].distance == 40)
H.advance(500)
local r = act(1, 'acceptCall', { id = 1 })
check('the mechanic accepts call 1', r and r.ok and W.calls[1].status == 'accepted' and W.calls[1].mechanic == 1)
local route = lastSentTo('vanta-mechanicjob:client:CallRoute', 1)
check('and gets a route to where the caller called from', route and route.args[1] == 1 and route.args[2].x == at(40, 0).x)
check('the caller is told', H.lastNote(2).text == Lang:t('workshop.call_accepted'))
H.advance(500)
r = act(5, 'acceptCall', { id = 1 })
check('another mechanic can\'t take an accepted call', r and not r.ok and W.calls[1].mechanic == 1)
H.advance(500)
r = act(5, 'closeCall', { id = 1 })
check('only the mechanic who accepted it can close it', r and not r.ok and W.calls[1] ~= nil)

-- no mechanics on duty
join(6, at(-50, 0))
H.players[1].PlayerData.job.onduty, H.players[5].PlayerData.job.onduty = false, false
H.from(6, 'vanta-mechanicjob:server:CallMechanic', 'help')
check('no call when nobody is on duty', W.calls[3] == nil and H.lastNote(6).text == Lang:t('workshop.call_none'))
H.players[1].PlayerData.job.onduty, H.players[5].PlayerData.job.onduty = true, true
H.from(6, 'vanta-mechanicjob:server:CallMechanic', 'help')
check('calls are rate limited per player', W.calls[3] == nil)
H.advance(C.Calls.Cooldown * 1000)
H.from(6, 'vanta-mechanicjob:server:CallMechanic', 'help')
check('after the cooldown they can call', W.calls[3] ~= nil)
H.advance(C.Calls.Expire * 60000 + 1000)
act(1, 'tablet')
check('unanswered calls expire', W.calls[3] == nil and W.calls[2] == nil and W.calls[1] ~= nil)

-- ══ Work orders ════════════════════════════════════════════════════════════
H.move(2, at(3, 0)) -- the customer walks over
H.advance(5000)
check('a civilian can\'t quote', act(3, 'quote', { customer = 2, lines = { labour = 1 } }) == nil and W.orders[1] == nil)
act(1, 'quote', { customer = 1, lines = { labour = 1 } })
check('a mechanic can\'t quote themselves', W.orders[1] == nil)
H.advance(5000)
act(1, 'quote', { customer = 6, lines = { labour = 1 } })
check('a far customer can\'t be quoted', W.orders[1] == nil)
H.advance(5000)
act(1, 'quote', { customer = 2, lines = { wings = 1 } })
check('an unknown service is refused', W.orders[1] == nil)
H.advance(5000)
act(1, 'quote', { customer = 2, lines = { labour = C.Orders.MaxQty + 1 } })
check('too many of a line is refused', W.orders[1] == nil)
H.advance(5000)
act(1, 'quote', { customer = 2, lines = { labour = 1.5 } })
check('fractions are refused', W.orders[1] == nil)
H.advance(5000)
act(1, 'quote', { customer = 2, lines = { labour = -2 } })
check('negative amounts are refused', W.orders[1] == nil)
H.advance(5000)
act(1, 'quote', { customer = 2, lines = { labour = 2, diagnostic = 1 }, total = 1, price = 1 })
local o = W.orders[1]
check('the quote is priced on the server', o and o.total == 2 * C.Services.labour.price + C.Services.diagnostic.price, o and o.total)
local q = lastSentTo('vanta-mechanicjob:client:Quote', 2)
check('the customer gets the quote', q and q.args[1].id == 1 and q.args[1].total == o.total)
H.advance(5000)
act(1, 'quote', { customer = 2, lines = { repairkit = 1 } })
check('billing jobs can be quoted at their server price', W.orders[2] and W.orders[2].total == Config.Billing.Prices.repairkit)

H.from(3, 'vanta-mechanicjob:server:RespondQuote', { id = 1, accept = true })
check('someone else can\'t accept a customer\'s quote', o.status == 'quoted')
H.from(1, 'vanta-mechanicjob:server:RespondQuote', { id = 1, accept = true })
check('nor can the mechanic', o.status == 'quoted')
H.advance(500)
act(1, 'startOrder', { id = 1 })
check('a job can\'t start before the customer accepts', o.status == 'quoted')
H.from(2, 'vanta-mechanicjob:server:RespondQuote', { id = 1, accept = true })
check('the customer accepts', o.status == 'accepted')
H.advance(500)
act(5, 'startOrder', { id = 1 })
check('another mechanic can\'t start someone\'s order', o.status == 'accepted')
H.advance(500)
act(1, 'completeOrder', { id = 1 })
check('an order can\'t be invoiced before the job starts', o.status == 'accepted' and #H.invoices == 0)
H.advance(500)
act(1, 'startOrder', { id = 1 })
check('the mechanic starts the job', o.status == 'working')
H.advance(1000)
act(1, 'completeOrder', { id = 1 })
check('the job must run long enough before it\'s invoiced', o.status == 'working' and #H.invoices == 0)
H.advance(C.Orders.MinJobSeconds * 1000)
H.players[1].PlayerData.job.onduty = false
act(1, 'completeOrder', { id = 1 })
check('an off-duty mechanic can\'t invoice', o.status == 'working' and #H.invoices == 0)
H.players[1].PlayerData.job.onduty = true
act(5, 'completeOrder', { id = 1 })
check('another mechanic can\'t invoice it', o.status == 'working' and #H.invoices == 0)
H.advance(500)
act(1, 'completeOrder', { id = 1 })
local inv = H.invoices[1]
check('the order is invoiced', o.status == 'invoiced' and inv ~= nil)
check('from the shop\'s account to the customer, at the quoted total', inv and inv.sender == 'mechanic' and inv.senderType == 'job' and inv.recipient == 'C2' and inv.amount == o.total)
check('the mechanic gets XP', Mech.Skill.Get(1).xp == C.Orders.XP)
H.advance(500)
act(1, 'completeOrder', { id = 1 })
check('an order is invoiced once', #H.invoices == 1)

-- commission
local percent = C.Commission.Percent
local commission = math.floor(o.total * percent / 100)
local before = accounts.mechanic
W.CheckPaid()
check('no commission before the customer pays', not o.commissionPaid and (bankOf[1] or 0) == 0 and accounts.mechanic == before)
invoiceStatus[inv] = nil
invoiceStatus[1] = 'paid'
W.CheckPaid()
check('commission is paid once the invoice is paid', o.commissionPaid and bankOf[1] == commission, bankOf[1])
check('out of the shop\'s account', accounts.mechanic == before - commission)
W.CheckPaid()
TriggerEvent('vanta-banking:server:InvoicePaid', 1)
check('and only once', bankOf[1] == commission and accounts.mechanic == before - commission)

-- the paid event path, and a quote that expired
H.from(2, 'vanta-mechanicjob:server:RespondQuote', { id = 2, accept = true })
H.advance(500)
act(1, 'startOrder', { id = 2 })
H.advance(C.Orders.MinJobSeconds * 1000 + 500)
act(1, 'completeOrder', { id = 2 })
local o2 = W.orders[2]
TriggerEvent('vanta-banking:server:InvoicePaid', o2.invoice)
check('a paid event for an unpaid invoice pays nothing', not o2.commissionPaid)
invoiceStatus[o2.invoice] = 'paid'
TriggerEvent('vanta-banking:server:InvoicePaid', o2.invoice)
check('the paid event pays the commission at once', o2.commissionPaid and bankOf[1] == commission + math.floor(o2.total * percent / 100))
check('the paid event is not a net event (clients can\'t fire it)', H.net['vanta-banking:server:InvoicePaid'] == nil)

H.advance(5000)
act(1, 'quote', { customer = 2, lines = { labour = 1 } })
H.advance(C.Orders.QuoteExpire * 60000 + 1000)
H.from(2, 'vanta-mechanicjob:server:RespondQuote', { id = 3, accept = true })
check('an expired quote can\'t be accepted', W.orders[3].status ~= 'accepted')

-- ══ Supplier ═══════════════════════════════════════════════════════════════
local bal = accounts.mechanic
act(1, 'orderParts', { items = { engine_oil = 5 } })
check('a low grade can\'t order parts', accounts.mechanic == bal and next(W.deliveries) == nil)
check('and doesn\'t see the supplier', act(1, 'tablet').tablet.supplier == nil)
check('the boss does', act(5, 'tablet').tablet.supplier ~= nil)
H.advance(500)
act(5, 'orderParts', { items = { weapon_pistol = 1 } })
check('only supplier items can be ordered', accounts.mechanic == bal and next(W.deliveries) == nil)
H.advance(500)
act(5, 'orderParts', { items = { engine_oil = C.Supplier.MaxItems + 1 } })
check('an order is capped', accounts.mechanic == bal and next(W.deliveries) == nil)
H.advance(500)
act(5, 'orderParts', { items = { engine_oil = 0.5 } })
check('fractions are refused', accounts.mechanic == bal and next(W.deliveries) == nil)
H.advance(500)
act(5, 'orderParts', { items = { engine_oil = 5, tyre_set = 2 }, cost = 1 })
local cost = 5 * C.Supplier.Items.engine_oil + 2 * C.Supplier.Items.tyre_set
check('the order is paid from the shop account at server prices', accounts.mechanic == bal - cost, bal - accounts.mechanic)
check('nothing arrives before the delay', (H.items.mechanic_stash or {}).engine_oil == nil)
H.advance(C.Supplier.Delay * 1000)
check('then it is in the shop stash', H.items.mechanic_stash and H.items.mechanic_stash.engine_oil == 5 and H.items.mechanic_stash.tyre_set == 2)
check('the delivery is done', next(W.deliveries) == nil)
H.advance(C.Supplier.Cooldown * 1000)
act(5, 'orderParts', { items = { engine_oil = 1 } })
check('orders are rate limited per player', next(W.deliveries) ~= nil)
H.advance(500)
act(5, 'orderParts', { items = { engine_oil = 1 } })
local pending = 0 for _ in pairs(W.deliveries) do pending = pending + 1 end
check('a second order straight away is refused', pending == 1)
for _ = 1, C.Supplier.MaxPending + 1 do H.advance(C.Supplier.Cooldown * 1000) act(5, 'orderParts', { items = { engine_oil = 1 } }) end
pending = 0 for _ in pairs(W.deliveries) do pending = pending + 1 end
check('deliveries on the way are capped per shop', pending == C.Supplier.MaxPending, pending)
H.advance(C.Supplier.Delay * 1000)
local poor = boss() poor.name = 'beeker'
join(7, at(5, 5), poor)
act(7, 'orderParts', { items = { engine_oil = 1 } })
check('a shop account without the money pays nothing and gets nothing', accounts.beeker == 0 and next(W.deliveries) == nil and H.lastNote(7).text:find('%$40') ~= nil)
local other = boss() other.name = 'tuners'
join(8, at(5, 6), other)
H.advance(C.Supplier.Cooldown * 1000)
act(8, 'orderParts', { items = { engine_oil = 1 } })
check('a mechanic job without a shop stash can\'t order', next(W.deliveries) == nil)

-- ══ Roadside ═══════════════════════════════════════════════════════════════
local APPLY = 'vanta-mechanicjob:client:Apply'
local callSpot = at(40, 0)
H.vehicle(60, 'ROAD1', vector3(callSpot.x + 2, callSpot.y, callSpot.z), { engine = 200.0, body = 300.0, owner = 2 })
H.move(1, vector3(callSpot.x + 1, callSpot.y, callSpot.z))
check('no roadside repair without the toolkit', H.start(1, 'roadside', 60) == nil and H.lastNote(1).text == Lang:t('workshop.roadside_no_tool'))
H.items[1].mech_toolkit = 1
H.move(5, vector3(callSpot.x, callSpot.y + 1, callSpot.z))
H.items[5].mech_toolkit = 1
check('a mechanic who didn\'t accept the call can\'t', H.start(5, 'roadside', 60) == nil and H.lastNote(5).text == Lang:t('workshop.roadside_no_call'))
H.items[3].mech_toolkit = 1
H.move(3, vector3(callSpot.x, callSpot.y - 1, callSpot.z))
check('nor a civilian', H.start(3, 'roadside', 60) == nil)
H.vehicle(61, 'ROAD2', at(-60, 0), { engine = 200.0 })
H.move(1, at(-61, 0))
check('nor a car away from the call', H.start(1, 'roadside', 61) == nil)
H.move(1, vector3(callSpot.x + 1, callSpot.y, callSpot.z))
local d = H.start(1, 'roadside', 60)
check('the server times the roadside repair', d == C.Roadside.Time)
H.finish(1, 'roadside', 1000)
check('finishing early does nothing', #H.sentTo(APPLY) == 0)
H.start(1, 'roadside', 60)
H.finish(1, 'roadside', C.Roadside.Time)
local a = H.lastSent(APPLY)
check('the car is patched up by its owner client', a and a.target == 2 and a.args[2].props.engineHealth == C.Roadside.Engine and a.args[2].props.bodyHealth == C.Roadside.Body)
check('the toolkit is not used up', H.items[1].mech_toolkit == 1)
check('billed as a roadside repair', Mech.OpenWork(1).kinds.roadside == 1)
r = act(1, 'closeCall', { id = 1 })
check('the mechanic closes the call', r and r.ok and W.calls[1] == nil)

-- ══ Flatbed ════════════════════════════════════════════════════════════════
H.move(1, at(0, 0))
local flatNet = H.call('vanta-mechanicjob:server:TakeVehicle', 1, 'mechanic', 'flatbed')
check('a flatbed is taken from the shop garage', flatNet and H.ents[flatNet] ~= nil)
H.ents[flatNet].seats = {}
local fakeFlat = 70
H.vehicle(fakeFlat, 'FLAT2', at(-3, 2), { model = 'flatbed' })
H.vehicle(71, 'BROKE1', at(2, 3), { engine = 100.0, owner = 3 })
H.vehicle(72, 'GOOD1', at(-2, 3), { engine = 1000.0 })
H.vehicle(73, 'BROKE2', at(1, -4), { engine = 100.0 })
H.ents[73].seats[-1] = 1000 + 3
H.vehicle(74, 'FAR1', at(4, 25), { engine = 100.0 })
H.move(4, at(4, 24))
H.players[4].PlayerData.job.onduty = true

check('a civilian can\'t load a flatbed', H.start(3, 'tow', 71, { flatbed = flatNet }) == nil)
check('a flatbed that isn\'t a shop vehicle is refused', H.start(1, 'tow', 71, { flatbed = fakeFlat }) == nil and H.lastNote(1).text == Lang:t('workshop.tow_not_shop'))
check('a car that isn\'t a flatbed can\'t carry one', H.start(1, 'tow', 71, { flatbed = 72 }) == nil)
check('a working car that nobody called about is refused', H.start(1, 'tow', 72, { flatbed = flatNet }) == nil and H.lastNote(1).text == Lang:t('workshop.tow_not_broken'))
check('an occupied car is refused', H.start(1, 'tow', 73, { flatbed = flatNet }) == nil and H.lastNote(1).text == Lang:t('workshop.tow_occupied'))
check('a car far from the flatbed is refused', H.start(4, 'tow', 74, { flatbed = flatNet }) == nil)
d = H.start(1, 'tow', 71, { flatbed = flatNet })
check('a broken car next to a shop flatbed can be loaded', d == C.Tow.LoadTime)
H.finish(1, 'tow', 500)
check('not before the time is up', W.carrying[flatNet] == nil)
H.start(1, 'tow', 71, { flatbed = flatNet })
H.ents[71].seats[-1] = 1000 + 3
H.finish(1, 'tow')
check('someone getting in meanwhile stops the load', W.carrying[flatNet] == nil and #H.sentTo('vanta-mechanicjob:client:TowAttach') == 0)
H.ents[71].seats = {}
H.start(1, 'tow', 71, { flatbed = flatNet })
H.finish(1, 'tow')
local attach = lastSentTo('vanta-mechanicjob:client:TowAttach')
check('the car is loaded', W.carrying[flatNet] == 71)
check('the attach goes to the client that owns the car', attach and attach.target == 3 and attach.args[1] == 71 and attach.args[2] == flatNet)
check('towing is billed', Mech.OpenWork(1).kinds.tow == 1)
H.ents[73].seats = {}
check('a loaded flatbed takes no second car', H.start(1, 'tow', 73, { flatbed = flatNet }) == nil and H.lastNote(1).text == Lang:t('workshop.tow_full'))
check('the client can ask whether a flatbed is loaded', H.call('vanta-mechanicjob:server:FlatbedLoaded', 1, flatNet) == true)
check('civilians can\'t ask', H.call('vanta-mechanicjob:server:FlatbedLoaded', 3, flatNet) == nil)

-- police on scene (impound): a working car can be towed
check('civilians can\'t unload', H.start(3, 'unload', flatNet) == nil)
H.start(1, 'unload', flatNet)
H.finish(1, 'unload')
local detach = lastSentTo('vanta-mechanicjob:client:TowDetach')
check('unloading detaches it', W.carrying[flatNet] == nil and detach and detach.args[1] == 71)
check('an empty flatbed has nothing to unload', H.start(1, 'unload', flatNet) == nil and H.lastNote(1).text == Lang:t('workshop.tow_empty'))
join(9, at(-2, 6), { name = 'police', type = 'leo', onduty = true })
check('with police on scene a working car can be impounded', H.start(1, 'tow', 72, { flatbed = flatNet }) == C.Tow.LoadTime)
H.from(1, 'vanta-mechanicjob:server:Cancel')
H.players[9].PlayerData.job.onduty = false
check('off-duty police don\'t count', H.start(1, 'tow', 72, { flatbed = flatNet }) == nil)

-- ══ Tow rope ═══════════════════════════════════════════════════════════════
H.vehicle(80, 'TOWER1', at(10, 0), { owner = 3 })
H.vehicle(81, 'BROKE3', at(10, -6), { engine = 100.0, owner = 6 })
H.vehicle(82, 'MINE1', at(14, -6), { engine = 1000.0 })
H.vehicle(83, 'AWAY1', at(10, -30), { engine = 100.0 })
H.move(3, at(10, 0))
H.items[3].tow_rope = 0
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 81)
check('you must drive the towing car', next(W.ropes) == nil and H.lastNote(3).text == Lang:t('workshop.rope_drive'))
H.ents[80].seats[0] = 1000 + 3
H.items[3].tow_rope = 1
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 81)
check('a passenger can\'t tie a car on', next(W.ropes) == nil and H.lastNote(3).text == Lang:t('workshop.rope_drive'))
H.items[3].tow_rope = 0
H.ents[80].seats = { [-1] = 1000 + 3 }
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 81)
check('you need a tow rope', next(W.ropes) == nil)
H.items[3].tow_rope = 1
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 83)
check('a car too far away is refused', next(W.ropes) == nil)
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 82)
check('a working car you have no keys to is refused', next(W.ropes) == nil and H.lastNote(3).text == Lang:t('workshop.tow_not_broken'))
H.ents[81].seats[0] = 1000 + 6
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 81)
check('an occupied car is refused', next(W.ropes) == nil)
H.ents[81].seats = {}
H.from(3, 'vanta-mechanicjob:server:Rope', 81)
check('rope attempts are rate limited', next(W.ropes) == nil)
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 81)
local ra = lastSentTo('vanta-mechanicjob:client:RopeAttach')
check('a broken car is tied on', W.ropes[80] and W.ropes[80].target == 81)
check('by the client that owns it', ra and ra.target == 6 and ra.args[1] == 81 and ra.args[2] == 80)
check('players close by draw the rope', #H.sentTo('vanta-mechanicjob:client:RopeVisual', 3) == 1)
check('the rope isn\'t used up', H.items[3].tow_rope == 1)
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 82)
check('using it again unties the car', W.ropes[80] == nil and lastSentTo('vanta-mechanicjob:client:RopeDetach').args[1] == 81)
keys['3MINE1'] = true
H.advance(3000)
H.from(3, 'vanta-mechanicjob:server:Rope', 82)
check('a working car you have keys to can be towed', W.ropes[80] and W.ropes[80].target == 82)
check('a roped car can\'t go on a flatbed', H.start(1, 'tow', 82, { flatbed = flatNet }) == nil)

-- ══ Items, commands and text ═══════════════════════════════════════════════
H.useables.mech_tablet(3)
check('a civilian using a tablet gets nothing', #H.sentTo('vanta-mechanicjob:client:OpenTablet', 3) == 0)
H.useables.mech_tablet(1)
check('a mechanic gets the tablet', #H.sentTo('vanta-mechanicjob:client:OpenTablet', 1) == 1)
H.commands[C.TabletCommand].fn(4)
H.players[4].PlayerData.job.onduty = false
H.commands[C.TabletCommand].fn(4)
check('the tablet command is for on-duty mechanics', #H.sentTo('vanta-mechanicjob:client:OpenTablet', 4) == 1)
H.useables.tow_rope(3)
check('anyone can use a tow rope', #H.sentTo('vanta-mechanicjob:client:UseTowRope', 3) == 1)
check('the tablet callback refuses unknown actions', act(1, 'payMe', {}) == nil)
check('the workshop has a page', (function() for _, m in ipairs(Config.UiModules) do if m == 'workshop' then return true end end end)())
for key in pairs(C.Supplier.Items) do check('supplier item ' .. key .. ' exists', H.Core.Shared.Items[key] ~= nil) end

H.checkLangKeys({ 'server/modules/workshop.lua', 'client/modules/workshop.lua' })
for _, file in ipairs({ 'server/modules/workshop.lua', 'client/modules/workshop.lua' }) do
    local f = assert(io.open(file, 'rb'))
    local src = f:read('a')
    f:close()
    for key in src:gmatch("'(workshop%.[%w_]+)'") do check(file .. ': English has ' .. key, Lang:t(key) ~= key) end
    for key in src:gmatch("'(error%.[%w_]+)'") do check(file .. ': English has ' .. key, Lang:t(key) ~= key) end
end
H.done()

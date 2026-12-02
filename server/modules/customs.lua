-- Customs on the server: the customs menu's quotes and orders, the mechanic's install job, the dyno and
-- stance. Clients only ask:
--   * A customer in the driver's seat at a shop's customs spot opens a session (the server pins the mod
--     counts the client reports for that car). A quote is built only from options that pass the same
--     checks as the cosmetic kits and paint booth (Mech.Cosmetic, Mech.PaintJob), fit those counts and
--     are priced from Config.Customs.Prices. The customer accepts that exact total and a payment method.
--   * An on-duty mechanic of that shop installs it (Mech.Actions.customs, timed like every job). Only
--     then is the customer charged (bank, or a vanta-banking invoice), and the mods are applied through
--     the vehicle's owner client and saved to player_vehicles.mods.
--   * Dyno: the server times the run and samples the car's own velocity; the client's numbers are kept
--     only if they match. Results are saved per plate under 'customs'.
--   * Stance: stance_kit + on-duty mechanic; values within Config.Customs.Stance.Limits, saved per plate
--     under 'stance' and put on the vehicle's 'mechStance' state bag (also when the car spawns again).

local C = Config.Customs
local D = C.Dyno

local sessions = {} -- [src] = { netId, plate, shop, counts, expires, quote }
local quotes = {}   -- [plate] = an accepted order waiting for a mechanic
local runs = {}     -- [src] = a dyno run
local stanced = {}  -- [plate] = stance values (so a car spawned later gets its stance back)
local nextQuote = 0

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return math.floor(v)
end

local function num(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v or v < lo or v > hi then return nil end -- (v ~= v: NaN)
    return v
end

local function byId(list, id)
    for _, v in ipairs(list) do if v.id == id then return v end end
end

--- The shop whose `key` spot ('menu' / 'dyno') these coords are at.
local function spotFor(coords, key, radius)
    if not coords then return nil end
    for name, spot in pairs(C.Shops) do
        if Config.Shops[name] and spot[key] and Mech.Dist(coords, spot[key]) <= radius then return name end
    end
end

local function driving(src, veh)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and GetPedInVehicleSeat(veh, -1) == ped
end

local function speedOf(veh)
    local v = GetEntityVelocity(veh)
    return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
end

local function ownerOf(plate)
    local ok, row = pcall(MySQL.single.await, 'SELECT citizenid FROM player_vehicles WHERE plate = ? LIMIT 1', { plate })
    return ok and type(row) == 'table' and row.citizenid or nil
end

local function customsOf(plate) return Mech.Vehicle.Get(plate).customs or {} end

-- ── Mod counts (pinned per session) ────────────────────────────────────────
-- The server can't read how many options a model has, so the client reports them when it opens the
-- menu; they're capped and then fixed for the session (an index past them is refused).

local MOD_CAT = {}
for _, c in ipairs(Config.ExteriorCategories) do MOD_CAT[c.id] = 'exterior' end
for _, c in ipairs(Config.InteriorCategories) do MOD_CAT[c.id] = 'interior' end

local function readCounts(raw)
    local counts = { mods = {}, wheels = {} }
    if type(raw) ~= 'table' then return counts end
    local mods, wheels = type(raw.mods) == 'table' and raw.mods or {}, type(raw.wheels) == 'table' and raw.wheels or {}
    for slot in pairs(MOD_CAT) do counts.mods[slot] = int(mods[slot] or mods[tostring(slot)], 0, 400) or 0 end
    for _, w in ipairs(Config.WheelCategories) do counts.wheels[w.id] = int(wheels[w.id] or wheels[tostring(w.id)], 0, 400) or 0 end
    return counts
end

local function fits(count, index) return index == -1 or index < (count or 0) end

-- ── Building an order: every option checked and priced on the server ───────

local P = C.Prices
local BUILD = {}

local function modOption(kind)
    return function(d, s)
        local patch = Mech.Cosmetic['veh_' .. kind]({ modType = d.modType, index = d.index })
        if not patch then return nil end
        local slot, index = math.floor(tonumber(d.modType)), math.floor(tonumber(d.index))
        if MOD_CAT[slot] ~= kind or not fits(s.counts.mods[slot], index) then return nil end
        local cat = byId(kind == 'exterior' and Config.ExteriorCategories or Config.InteriorCategories, slot)
        return { keys = { 'mod:' .. slot }, patch = patch, price = P.slots[slot] or P[kind], label = cat.label }
    end
end

BUILD.exterior = modOption('exterior')
BUILD.interior = modOption('interior')

function BUILD.wheels(d, s)
    local patch = Mech.Cosmetic.veh_wheels({ wheelType = d.wheelType, index = d.index }) -- (never the smoke branch)
    if not patch then return nil end
    if not fits(s.counts.wheels[patch.wheels], patch.modFrontWheels) then return nil end
    local keys = { 'wheels', 'mod:23' }
    if patch.modBackWheels then keys[3] = 'mod:24' end
    return { keys = keys, patch = patch, price = P.wheels, label = Lang:t('customs.wheels') }
end

function BUILD.smoke(d)
    local patch, toggles = Mech.Cosmetic.veh_wheels({ kind = 'smoke', enabled = d.enabled, preset = d.preset, color = d.color })
    if not patch then return nil end
    return { keys = { 'smoke' }, patch = patch, toggles = toggles, price = P.smoke, label = Lang:t('customs.smoke') }
end

local function simple(item, key, price)
    return function(d)
        local patch, toggles = Mech.Cosmetic[item](d)
        if not patch then return nil end
        return { keys = { key }, patch = patch, toggles = toggles, price = price, label = Lang:t('customs.' .. key) }
    end
end

BUILD.neons = simple('veh_neons', 'neons', P.neons)
BUILD.xenons = simple('veh_xenons', 'xenons', P.xenons)
BUILD.tint = simple('veh_tint', 'tint', P.tint)
BUILD.plate = simple('veh_plates', 'plate', P.plate)

function BUILD.paint(d)
    local job = Mech.PaintJob(d)
    if not job then return nil end
    local keys = {}
    if d.mode == 'custom' then
        keys[1] = 'paint:' .. d.section
    else
        for _, section in ipairs({ 'primary', 'secondary', 'pearlescent', 'wheel' }) do
            if d[section] ~= nil then keys[#keys + 1] = 'paint:' .. section end
        end
    end
    return { keys = keys, patch = job.patch, finish = job.finish, price = P.paint * job.sections, label = Lang:t('customs.paint') }
end

--- The order for a list of { cat, data } options, or nil if any of them isn't allowed.
local function buildOrder(s, list)
    if type(list) ~= 'table' or #list == 0 or #list > C.MaxChanges then return nil end
    local order = { patch = {}, toggles = {}, finishes = {}, lines = {}, total = 0, count = #list }
    local used = {}
    for i = 1, #list do
        local e = list[i]
        local build = type(e) == 'table' and type(e.cat) == 'string' and BUILD[e.cat]
        if not build or type(e.data) ~= 'table' then return nil end
        local r = build(e.data, s)
        if not r then return nil end
        for _, key in ipairs(r.keys) do
            if used[key] then return nil end -- two options for the same slot
            used[key] = true
        end
        for k, v in pairs(r.patch) do order.patch[k] = v end
        for k, v in pairs(r.toggles or {}) do order.toggles[k] = v end
        if r.finish then order.finishes[#order.finishes + 1] = r.finish end
        order.lines[i] = { label = r.label, price = r.price }
        order.total = order.total + r.price
    end
    return order
end

-- ── The customs menu: session, quote, accept ───────────────────────────────

local function refuse(src, key) Mech.Notify(src, key, 'error') return nil end

--- The vehicle of a session, if the customer is still driving it at the same shop's spot.
local function sessionVehicle(src, s)
    local veh, plate = Mech.FindVehicle(src, s.netId, 5.0)
    if not veh or plate ~= s.plate or not driving(src, veh) then return nil end
    if spotFor(GetEntityCoords(veh), 'menu', C.MenuRadius) ~= s.shop then return nil end
    return veh
end

local function dynoOf(plate) return customsOf(plate).dyno end

local function summary(q)
    return { id = q.id, plate = q.plate, lines = q.order.lines, total = q.order.total, method = q.method }
end

local Customs = {}
Mech.Customs = Customs

--- Opens the menu for the car src is driving. counts: the model's mod counts (see readCounts).
function Customs.Open(src, netId, counts)
    local Player = Core.Functions.GetPlayer(src)
    if not Player or not Mech.RateLimit(src, 'customs_open', 2000) then return nil end
    local veh, plate = Mech.FindVehicle(src, netId, 5.0)
    if not veh or not plate or Mech.Ignored(veh) then return refuse(src, 'error.no_vehicle') end
    if not driving(src, veh) then return refuse(src, 'error.not_driving') end
    local shop = spotFor(GetEntityCoords(veh), 'menu', C.MenuRadius)
    if not shop then return refuse(src, 'customs.not_here') end
    local owner = ownerOf(plate)
    if owner and owner ~= Player.PlayerData.citizenid then return refuse(src, 'customs.not_yours') end
    sessions[src] = { netId = tonumber(netId), plate = plate, shop = shop, counts = readCounts(counts), expires = Mech.Now() + C.SessionMinutes * 60000 }
    local q = quotes[plate]
    return { plate = plate, shop = shop, dyno = dynoOf(plate), order = q and q.src == src and summary(q) or nil }
end

--- Prices a list of options for the open session. Returns { id, lines, total } or nil.
function Customs.Quote(src, list)
    local s = sessions[src]
    if not s or Mech.Now() > s.expires or not Mech.RateLimit(src, 'customs_quote', 1000) then return nil end
    if not sessionVehicle(src, s) then return refuse(src, 'customs.not_here') end
    local order = buildOrder(s, list)
    if not order then return refuse(src, 'customs.bad_order') end
    nextQuote = nextQuote + 1
    s.quote = { id = nextQuote, order = order }
    return { id = nextQuote, lines = order.lines, total = order.total }
end

--- The customer accepts quote `id` at the total they were shown, paying by `method` ('bank'/'invoice').
function Customs.Accept(src, id, total, method)
    local s = sessions[src]
    local pending = s and s.quote
    if not pending or pending.id ~= tonumber(id) or Mech.Now() > s.expires then return false end
    if tonumber(total) ~= pending.order.total then refuse(src, 'customs.price_changed') return false end
    if type(method) ~= 'string' or not C.Payment[method] then return false end
    if GetResourceState('vanta-banking') ~= 'started' then refuse(src, 'error.no_billing') return false end
    if not sessionVehicle(src, s) then refuse(src, 'customs.not_here') return false end
    local Player = Core.Functions.GetPlayer(src)
    if not Player then return false end
    if method == 'bank' and (tonumber(Player.PlayerData.money and Player.PlayerData.money.bank) or 0) < pending.order.total then
        Mech.Notify(src, 'customs.no_funds', 'error', { amount = pending.order.total })
        return false
    end
    local q = {
        id = pending.id, src = src, citizenid = Player.PlayerData.citizenid, plate = s.plate, shop = s.shop,
        order = pending.order, method = method, expires = Mech.Now() + C.QuoteMinutes * 60000,
    }
    quotes[s.plate] = q
    sessions[src] = nil
    Mech.Notify(src, 'customs.ordered', 'success', { amount = q.order.total })
    local shopLabel = Config.Shops[q.shop].shopLabel or q.shop
    for _, id2 in ipairs(GetPlayers()) do
        id2 = tonumber(id2)
        if id2 ~= src and Mech.ShopAccess(id2, q.shop) then
            Mech.Notify(id2, 'customs.new_order', 'primary', { shop = shopLabel, plate = q.plate, amount = q.order.total })
        end
    end
    return true
end

Core.Functions.CreateCallback('vanta-mechanicjob:server:CustomsOpen', function(source, cb, netId, counts)
    cb(Customs.Open(source, netId, counts))
end)

Core.Functions.CreateCallback('vanta-mechanicjob:server:CustomsQuote', function(source, cb, list)
    cb(Customs.Quote(source, list))
end)

Core.Functions.CreateCallback('vanta-mechanicjob:server:CustomsAccept', function(source, cb, id, total, method)
    cb(Customs.Accept(source, id, total, method))
end)

RegisterNetEvent('vanta-mechanicjob:server:CustomsClose', function()
    sessions[source] = nil
end)

-- ── Installing an order (on-duty mechanic of that shop) ────────────────────

local function customerOf(q)
    local Customer = Core.Functions.GetPlayer(q.src)
    if not Customer or Customer.PlayerData.citizenid ~= q.citizenid then return nil end
    return Customer
end

--- A valid order for this plate, dropping it if it has expired.
local function orderFor(plate, id)
    local q = quotes[plate]
    if not q then return nil end
    if Mech.Now() > q.expires then quotes[plate] = nil return nil end
    if id ~= nil and q.id ~= tonumber(id) then return nil end
    return q
end

-- Charges the customer. Bank: taken now and paid into the shop's account (given back if that fails).
local function pay(src, job, Customer, q)
    if GetResourceState('vanta-banking') ~= 'started' then return refuse(src, 'error.no_billing') end
    local amount = q.order.total
    local reason = ('Customs %s'):format(q.plate)
    if q.method == 'bank' then
        if not Customer.Functions.RemoveMoney('bank', amount, 'vanta-mechanicjob:customs') then
            Mech.Notify(src, 'customs.cant_pay', 'error', { amount = amount })
            Mech.Notify(q.src, 'customs.no_funds', 'error', { amount = amount })
            return false
        end
        local ok, res = pcall(function() return exports['vanta-banking']:AddMoney(job.name, amount, reason) end)
        if not ok or res == false then
            Customer.Functions.AddMoney('bank', amount, 'vanta-mechanicjob:customs-refund')
            return refuse(src, 'error.no_billing')
        end
        Mech.Notify(q.src, 'customs.paid', 'success', { amount = amount })
        return true
    end
    local ok, id = pcall(function()
        return exports['vanta-banking']:CreateInvoice({
            kind = 'invoice', senderType = 'job', sender = job.name, senderName = job.label or job.name,
            recipient = q.citizenid, amount = amount, reason = reason,
        })
    end)
    if not ok or not id then return refuse(src, 'error.no_billing') end
    Mech.Notify(src, 'customs.invoiced', 'success', { amount = amount })
    return true
end

local function markUpgraded(plate)
    local c = customsOf(plate)
    if not (c.dyno and c.dyno.last) or c.upgraded then return end
    c.upgraded = true -- the next dyno run moves the current result to "before"
    Mech.Vehicle.Save(plate, { customs = c })
end

Mech.Actions.customs = {
    job = true,
    check = function(src, veh, plate, data)
        local q = orderFor(plate, data.quote)
        if not q then return nil, 'customs.order_none' end
        local shop = spotFor(GetEntityCoords(veh), 'menu', C.MenuRadius)
        if shop ~= q.shop or not Mech.ShopAccess(src, shop) then return nil, 'customs.not_here' end
        if not customerOf(q) then return nil, 'customs.customer_gone' end
        local t = C.InstallTime
        return { duration = math.min(t.max, t.base + t.per * q.order.count), quote = q.id }
    end,
    finish = function(src, veh, plate, job)
        local q = orderFor(plate, job.quote)
        if not q then Mech.Notify(src, 'customs.expired', 'error') return 'customs_order' end
        if spotFor(GetEntityCoords(veh), 'menu', C.MenuRadius) ~= q.shop then Mech.Notify(src, 'customs.not_here', 'error') return 'customs_order' end
        local Customer = customerOf(q)
        if not Customer then Mech.Notify(src, 'customs.customer_gone', 'error') return 'customs_order' end
        local mjob, Mechanic = Mech.MechanicJob(src, true)
        quotes[plate] = nil -- one install per order, before any money moves
        if not pay(src, mjob, Customer, q) then return 'customs_order' end

        local order = q.order
        for _, finish in ipairs(order.finishes) do Mech.Apply(src, veh, { finish = finish }) end
        Mech.Apply(src, veh, { props = order.patch, toggles = next(order.toggles) and order.toggles or nil })
        Mech.SaveProps(plate, order.patch)
        markUpgraded(plate)
        if Mechanic.PlayerData.citizenid ~= q.citizenid then -- no XP for your own car
            Mech.Skill.AddXP(src, math.min(C.Xp.max, C.Xp.per * order.count), 'customs ' .. plate)
        end
        Mech.Notify(src, 'customs.installed_done', 'success', { plate = plate })
        if q.src ~= src then Mech.Notify(q.src, 'customs.installed_done', 'success', { plate = plate }) end
        return 'customs_order' -- paid above, so nothing goes on the mechanic's open work
    end,
}

-- What a mechanic sees for the car next to them
Core.Functions.CreateCallback('vanta-mechanicjob:server:CustomsOrder', function(source, cb, netId)
    if not Mech.JobOk(source, true) then return cb(nil) end
    local veh, plate = Mech.FindVehicle(source, netId, Config.WorkDistance)
    local q = veh and orderFor(plate)
    cb(q and summary(q) or nil)
end)

-- Parts installed by the tiered-parts module count as an upgrade for the dyno too
AddEventHandler('vanta-mechanicjob:server:VehicleSaved', function(plate, patch)
    if type(patch) == 'table' and patch.parts ~= nil then markUpgraded(plate) end
end)

-- ── Dyno ───────────────────────────────────────────────────────────────────

--- The fastest the car may go: Config.Customs.Dyno.Limits for its model, never more than MaxSpeed.
local function limitFor(veh)
    local model = GetEntityModel(veh)
    for name, top in pairs(D.Limits or {}) do
        if joaat(name) == model then return math.min(D.MaxSpeed, top) end
    end
    return D.MaxSpeed
end

local function sample(src, run)
    if runs[src] ~= run or not run.ok then return end
    local t = Mech.Now() - run.startedAt
    if t > D.Duration + D.Sample then return end
    if not DoesEntityExist(run.veh) or GetPedInVehicleSeat(run.veh, -1) ~= GetPlayerPed(src) then run.ok = false return end
    local pos = GetEntityCoords(run.veh)
    local last = run.samples[#run.samples]
    -- moved faster than anything can drive between two samples: a teleport
    if last and t > last.t and Mech.Dist(pos, last.pos) / ((t - last.t) / 1000) > D.MaxSpeed then run.ok = false return end
    run.samples[#run.samples + 1] = { t = t, v = speedOf(run.veh), pos = pos }
    SetTimeout(D.Sample, function() sample(src, run) end)
end

--- Starts a dyno run for the car src drives at a dyno spot. Returns its duration (ms) or nil.
function Customs.DynoStart(src, netId)
    if runs[src] then return nil end
    local veh, plate = Mech.FindVehicle(src, netId, 5.0)
    if not veh or not plate or Mech.Ignored(veh) then return refuse(src, 'error.no_vehicle') end
    if not driving(src, veh) then return refuse(src, 'error.not_driving') end
    if not spotFor(GetEntityCoords(veh), 'dyno', D.Radius) then return refuse(src, 'customs.not_here') end
    if speedOf(veh) > D.StartSpeed then return refuse(src, 'customs.not_moving') end
    if not Mech.RateLimit(src, 'dyno', D.Cooldown) then return refuse(src, 'error.slow_down') end
    local run = { veh = veh, plate = plate, startedAt = Mech.Now(), samples = {}, ok = true }
    runs[src] = run
    sample(src, run)
    SetTimeout(D.Duration + D.Grace + 1000, function() if runs[src] == run then runs[src] = nil end end)
    return D.Duration
end

local function saveDyno(plate, result)
    local c = customsOf(plate)
    local dyno = c.dyno or {}
    if c.upgraded and dyno.last then dyno.before = dyno.last end
    dyno.last = result
    c.dyno, c.upgraded = dyno, nil
    Mech.Vehicle.Save(plate, { customs = c })
    return dyno
end

--- The client's measurements { accel = s or nil, top = m/s }. Returns the plate's dyno results or nil.
function Customs.DynoFinish(src, result)
    local run = runs[src]
    runs[src] = nil
    if not run then return nil end
    local elapsed = Mech.Now() - run.startedAt
    local function fail() return refuse(src, 'customs.dyno_failed') end
    if elapsed < D.Duration - 300 or elapsed > D.Duration + D.Grace then return fail() end
    if not run.ok or #run.samples < math.floor(D.Duration / D.Sample / 2) then return fail() end
    if type(result) ~= 'table' then return fail() end

    -- what the server saw
    local serverTop, serverAccel = 0, nil
    for _, s in ipairs(run.samples) do
        if s.v > serverTop then serverTop = s.v end
        if not serverAccel and s.v >= D.Target then serverAccel = s.t / 1000 end
    end
    local limit = limitFor(run.veh)
    if serverTop > limit or (serverAccel and serverAccel < D.MinAccel) then return fail() end

    -- the client's numbers must be possible and match it
    local top = num(result.top, 0, limit)
    if not top or math.abs(top - serverTop) > math.max(D.Tolerance.speedAbs, serverTop * D.Tolerance.speed) then return fail() end
    local accel = nil
    if result.accel ~= nil then
        accel = num(result.accel, D.MinAccel, D.Duration / 1000)
        if not accel or not serverAccel or math.abs(accel - serverAccel) > D.Tolerance.accel + D.Sample / 1000 then return fail() end
        accel = math.floor(accel * 100 + 0.5) / 100
    end
    return saveDyno(run.plate, { top = math.floor(top * 10 + 0.5) / 10, accel = accel, at = os.time() })
end

Core.Functions.CreateCallback('vanta-mechanicjob:server:DynoStart', function(source, cb, netId)
    cb(Customs.DynoStart(source, netId))
end)

Core.Functions.CreateCallback('vanta-mechanicjob:server:DynoFinish', function(source, cb, result)
    cb(Customs.DynoFinish(source, result))
end)

-- ── Stance ─────────────────────────────────────────────────────────────────

local STANCE_FIELDS = { 'height', 'camberFront', 'camberRear', 'offsetFront', 'offsetRear' }

--- Checked stance values (rounded), and whether any of them isn't zero. nil if anything is off limits.
local function readStance(d)
    if type(d) ~= 'table' then return nil end
    local out, any = {}, false
    for _, k in ipairs(STANCE_FIELDS) do
        local lim = C.Stance.Limits[k]
        local v = num(d[k], lim[1], lim[2])
        if not v then return nil end
        v = math.floor(v * 1000 + 0.5) / 1000
        out[k] = v
        if v ~= 0 then any = true end
    end
    return out, any
end

local function setStance(veh, plate, values)
    stanced[plate] = values or nil
    Mech.Vehicle.Save(plate, { stance = values or false })
    Entity(veh).state:set('mechStance', values or nil, true)
end

Mech.Actions.stance = {
    job = true,
    check = function(src, veh, _, data)
        if Mech.Ignored(veh) then return nil end
        if not Mech.HasItems(src, { stance_kit = 1 }) then return nil, 'customs.no_kit' end
        local values, any = readStance(data)
        if not values then return nil end
        return { duration = C.Stance.Time, items = C.Stance.ConsumeKit and { stance_kit = 1 } or nil, stance = any and values or false }
    end,
    finish = function(src, veh, plate, job)
        -- the kit is a tool: it must still be there at the end
        if not C.Stance.ConsumeKit and not Mech.HasItems(src, { stance_kit = 1 }) then
            Mech.Notify(src, 'customs.no_kit', 'error')
            return 'stance_none'
        end
        setStance(veh, plate, job.stance)
        Mech.Skill.AddXP(src, C.Stance.Xp, 'stance ' .. plate)
        Mech.Notify(src, job.stance and 'customs.stance_done' or 'customs.stance_reset', 'success')
    end,
}

-- The stance page's current values for the car next to the mechanic
Core.Functions.CreateCallback('vanta-mechanicjob:server:StanceInfo', function(source, cb, netId)
    if not Mech.JobOk(source, true) then return cb(nil) end
    local veh, plate = Mech.FindVehicle(source, netId, Config.WorkDistance)
    if not veh or not plate or Mech.Ignored(veh) then return cb(nil) end
    cb({ plate = plate, stance = Mech.Vehicle.Get(plate).stance or false })
end)

Core.Functions.CreateUseableItem('stance_kit', function(source)
    if not Mech.JobOk(source, true) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
    TriggerClientEvent('vanta-mechanicjob:client:Stance', source)
end)

--- Puts a plate's saved stance on a vehicle entity (when it spawns, or after a restart).
function Customs.RestoreStance(veh)
    if not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return false end
    local plate = Mech.Plate(GetVehicleNumberPlateText(veh))
    local values = plate and stanced[plate]
    if not values then return false end
    Entity(veh).state:set('mechStance', values, true)
    return true
end

-- A car with a saved stance that spawns again (garage, impound...) gets it back. Its plate may be set
-- a moment after it's created, so look a few times.
AddEventHandler('entityCreated', function(entity)
    if next(stanced) == nil or not DoesEntityExist(entity) or GetEntityType(entity) ~= 2 then return end
    local tries = 0
    local function look()
        if Customs.RestoreStance(entity) or not DoesEntityExist(entity) then return end
        tries = tries + 1
        if tries < 3 then SetTimeout(1500 * tries, look) end
    end
    SetTimeout(500, look)
end)

--- Loads every saved stance (owned cars) and puts it on the cars that are already out.
function Customs.LoadStances()
    local ok, rows = pcall(MySQL.query.await, "SELECT plate, data FROM vanta_mech_vehicles WHERE data LIKE '%\"stance\"%'")
    for _, row in ipairs(ok and type(rows) == 'table' and rows or {}) do
        local okj, data = pcall(json.decode, row.data or '')
        local plate = Mech.Plate(row.plate)
        if okj and type(data) == 'table' and plate and readStance(data.stance) then stanced[plate] = data.stance end
    end
    for _, veh in ipairs(GetAllVehicles and GetAllVehicles() or {}) do Customs.RestoreStance(veh) end
end

CreateThread(function()
    Wait(3000) -- after server/api.lua has created the table
    Customs.LoadStances()
end)

AddEventHandler('playerDropped', function()
    local src = source
    sessions[src], runs[src] = nil, nil
    for plate, q in pairs(quotes) do
        if q.src == src then quotes[plate] = nil end
    end
end)

-- for the tests
Customs.sessions, Customs.quotes, Customs.stanced = sessions, quotes, stanced

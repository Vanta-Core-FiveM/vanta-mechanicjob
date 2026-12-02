-- Workshop management, roadside calls and towing on the server (config/modules/workshop.lua).
-- The tablet, phone and radial menu only ask: the server keeps the calls, work orders, deliveries and
-- tows, checks job/duty/grade/distance/items/timing itself, prices everything from the config and moves
-- money only through vanta-banking's server exports.

local W = {}
Mech.Workshop = W -- for the tests

local C = Config.Workshop
local calls, orders, deliveries = {}, {}, {}
local nextCall, nextOrder = 0, 0
local carrying, carriedBy = {}, {}   -- flatbeds: [flatbed] = target, [target] = flatbed
local ropes, roped = {}, {}          -- tow ropes: [tower] = { target, by }, [target] = tower
W.calls, W.orders, W.deliveries, W.carrying, W.ropes = calls, orders, deliveries, carrying, ropes

local function now() return Mech.Now() end
local function bankingUp() return GetResourceState('vanta-banking') == 'started' end
local function banking() return exports['vanta-banking'] end

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return math.floor(v)
end

local function nameOf(src)
    local Player = Core.Functions.GetPlayer(src)
    local info = Player and Player.PlayerData.charinfo
    if info and info.firstname then return (('%s %s'):format(info.firstname, info.lastname or '')):gsub('%s+$', '') end
    return GetPlayerName(src) or ('#' .. tostring(src))
end

local function cidOf(src)
    local Player = Core.Functions.GetPlayer(src)
    return Player and Player.PlayerData.citizenid
end

local function srcOfCid(cid)
    if not cid or not Core.Functions.GetPlayerByCitizenId then return nil end
    local Player = Core.Functions.GetPlayerByCitizenId(cid)
    return Player and Player.PlayerData.source, Player
end

--- Text from players: a string, no control characters, trimmed and capped.
local function clean(text, max)
    if type(text) ~= 'string' then return nil end
    text = text:gsub('[%c]', ' '):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    if text == '' then return nil end
    return text:sub(1, max)
end

local function gradeOf(job)
    local g = job and job.grade
    return type(g) == 'table' and (tonumber(g.level) or 0) or (tonumber(g) or 0)
end

local function onDutyMechanics()
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if Mech.MechanicJob(id, true) then list[#list + 1] = id end
    end
    return list
end

local function vec(c) return { x = c.x, y = c.y, z = c.z } end

-- ── Calls ──────────────────────────────────────────────────────────────────

local function expired(call) return now() - call.at > C.Calls.Expire * 60000 end

local function prune()
    local open, oldest = 0, nil
    for id, call in pairs(calls) do
        if call.status == 'open' and expired(call) then calls[id] = nil
        elseif call.status == 'accepted' and now() - call.at > C.Calls.Expire * 3 * 60000 then calls[id] = nil -- never closed
        elseif call.status == 'open' then
            open = open + 1
            if not oldest or call.at < calls[oldest].at then oldest = id end
        end
    end
    if open > C.Calls.MaxOpen and oldest then calls[oldest] = nil end
end

local function callFor(src)
    for _, call in pairs(calls) do if call.caller == src then return call end end
end

--- A player calls a mechanic to where they are standing (the server reads the position). Returns ok, error key.
function W.Call(src, message)
    src = tonumber(src)
    local Player = src and Core.Functions.GetPlayer(src)
    local here = Player and Mech.Coords(src)
    if not here then return false, 'error.no_player' end
    prune()
    if callFor(src) then
        Mech.Notify(src, 'workshop.call_wait', 'error')
        return false, 'workshop.call_wait'
    end
    if not Mech.RateLimit(src, 'mechcall', C.Calls.Cooldown * 1000) then
        Mech.Notify(src, 'workshop.call_wait', 'error')
        return false, 'workshop.call_wait'
    end
    local mechanics = onDutyMechanics()
    if #mechanics == 0 then
        Mech.Notify(src, 'workshop.call_none', 'error')
        return false, 'workshop.call_none'
    end
    nextCall = nextCall + 1
    local ped = GetPlayerPed(src)
    local veh = ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    local call = {
        id = nextCall, caller = src, cid = Player.PlayerData.citizenid, name = nameOf(src),
        message = clean(message, C.Calls.MaxMessage) or Lang:t('workshop.no_message'),
        coords = vec(here), at = now(), status = 'open',
        plate = veh ~= 0 and Mech.Plate(GetVehicleNumberPlateText(veh)) or nil,
    }
    calls[call.id] = call
    prune()
    for _, id in ipairs(mechanics) do
        TriggerClientEvent('vanta-mechanicjob:client:NewCall', id, { id = call.id, message = call.message, coords = call.coords })
    end
    Mech.Notify(src, 'workshop.call_sent', 'success')
    return true
end

exports('CallMechanic', function(src, message) return W.Call(src, message) end)

RegisterNetEvent('vanta-mechanicjob:server:CallMechanic', function(message)
    W.Call(source, message)
end)

Core.Commands.Add(C.CallCommand, Lang:t('commands.callmechanic'), { { name = 'message', help = Lang:t('commands.message') } }, false, function(source, args)
    W.Call(source, table.concat(args or {}, ' '))
end)

local function acceptedBy(src)
    local n = 0
    for _, call in pairs(calls) do if call.status == 'accepted' and call.mechanic == src then n = n + 1 end end
    return n
end

--- An accepted call of src's within `radius` of these coords (or for this plate).
function W.CallAt(src, coords, radius, plate)
    for _, call in pairs(calls) do
        if call.status == 'accepted' and call.mechanic == src
            and ((plate and call.plate == plate) or Mech.Dist(call.coords, coords) <= radius) then
            return call
        end
    end
end

-- ── Towable? ───────────────────────────────────────────────────────────────

local MAX_SEAT = 14
local function occupied(veh)
    for seat = -1, MAX_SEAT do
        local ped = GetPedInVehicleSeat(veh, seat)
        if ped and ped ~= 0 then return true end
    end
    return false
end

local function broken(veh)
    return GetVehicleEngineHealth(veh) <= C.Tow.BrokenEngine or GetVehicleBodyHealth(veh) <= C.Tow.BrokenBody
end

local function policeNear(coords)
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local Player = Core.Functions.GetPlayer(id)
        local job = Player and Player.PlayerData.job
        if job and job.onduty and (job.type == 'leo' or C.Tow.PoliceJobs[job.name])
            and Mech.Dist(Mech.Coords(id), coords) <= C.Tow.PoliceDistance then
            return true
        end
    end
    return false
end

local function hasKeys(src, plate)
    if GetResourceState('vanta-vehiclekeys') ~= 'started' then return false end
    local ok, yes = pcall(function() return exports['vanta-vehiclekeys']:HasKeys(src, plate) end)
    return ok and yes == true
end

--- May src tow this car? Broken, at a call they accepted, police on scene (impound), or the config allows any.
function W.Towable(src, veh, plate, opts)
    if C.Tow.AnyVehicle or broken(veh) then return true end
    local here = GetEntityCoords(veh)
    if Mech.MechanicJob(src, true) and W.CallAt(src, here, C.Tow.CallRadius, plate) then return true end
    if policeNear(here) then return true end
    return opts and opts.keys and hasKeys(src, plate) or false
end

-- ── Work orders ────────────────────────────────────────────────────────────

--- The price and label of a quote line, from the server config only.
local function priceOf(key)
    if type(key) ~= 'string' then return nil end
    local s = C.Services[key]
    if s then return s.price, s.label end
    local billed = C.Orders.QuoteBillingPrices and Config.Billing.Prices[key]
    if billed and billed > 0 then return billed, Lang:t('work.' .. key) end
end

local function serviceList()
    local list = {}
    for key, s in pairs(C.Services) do list[#list + 1] = { key = key, label = s.label, price = s.price } end
    if C.Orders.QuoteBillingPrices then
        for key, price in pairs(Config.Billing.Prices) do
            if not C.Services[key] and price > 0 then list[#list + 1] = { key = key, label = Lang:t('work.' .. key), price = price } end
        end
    end
    table.sort(list, function(a, b) return a.label < b.label end)
    return list
end

local function commissionPercent(job)
    local cfg = C.Commission
    if not cfg.Enabled then return 0 end
    return cfg.ByGrade[gradeOf(job)] or cfg.Percent
end

local function orderView(o)
    return {
        id = o.id, status = o.status, total = o.total, lines = o.lines, customer = o.customerName,
        mechanic = o.mechanicName, mine = nil, at = o.at,
    }
end

local function openOrders(cid)
    local n = 0
    for _, o in pairs(orders) do
        if o.mechanicCid == cid and (o.status == 'quoted' or o.status == 'accepted' or o.status == 'working') then n = n + 1 end
    end
    return n
end

--- Players close enough to be quoted (worked out on the server).
local function nearbyCustomers(src)
    local here, list = Mech.Coords(src), {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if id ~= src and Core.Functions.GetPlayer(id) and Mech.Dist(here, Mech.Coords(id)) <= C.Orders.QuoteDistance then
            list[#list + 1] = { id = id, name = nameOf(id) }
        end
    end
    return list
end

function W.Quote(src, data)
    local job, Player = Mech.MechanicJob(src, true)
    if not job then return Mech.Notify(src, 'error.not_mechanic', 'error') end
    if type(data) ~= 'table' or type(data.lines) ~= 'table' then return Mech.Notify(src, 'workshop.quote_bad', 'error') end
    local target = int(data.customer, 1, 1e6)
    local Customer = target and target ~= src and Core.Functions.GetPlayer(target)
    if not Customer or Mech.Dist(Mech.Coords(src), Mech.Coords(target)) > C.Orders.QuoteDistance then
        return Mech.Notify(src, 'workshop.quote_far', 'error')
    end
    if openOrders(Player.PlayerData.citizenid) >= C.Orders.MaxOpenPerMechanic then return Mech.Notify(src, 'workshop.quote_many', 'error') end
    if not Mech.RateLimit(src, 'quote', 3000) then return Mech.Notify(src, 'error.slow_down', 'error') end

    local lines, total, count = {}, 0, 0
    for key, qty in pairs(data.lines) do
        local price, label = priceOf(key)
        qty = int(qty, 1, C.Orders.MaxQty)
        if not price or not qty then return Mech.Notify(src, 'workshop.quote_bad', 'error') end
        count = count + 1
        if count > C.Orders.MaxLines then return Mech.Notify(src, 'workshop.quote_bad', 'error') end
        lines[#lines + 1] = { key = key, label = label, qty = qty, price = price }
        total = total + price * qty
    end
    if count == 0 or total <= 0 or total > C.Orders.MaxTotal then return Mech.Notify(src, 'workshop.quote_bad', 'error') end
    table.sort(lines, function(a, b) return a.key < b.key end)

    nextOrder = nextOrder + 1
    local o = {
        id = nextOrder, shop = job.name, shopLabel = job.label or job.name, status = 'quoted', at = now(),
        mechanicCid = Player.PlayerData.citizenid, mechanicName = nameOf(src),
        customerCid = Customer.PlayerData.citizenid, customerName = nameOf(target),
        lines = lines, total = total, percent = commissionPercent(job),
    }
    orders[o.id] = o
    TriggerClientEvent('vanta-mechanicjob:client:Quote', target, {
        id = o.id, shop = o.shopLabel, mechanic = o.mechanicName, lines = lines, total = total,
    })
    Mech.Notify(target, 'workshop.quote_received', 'primary', { shop = o.shopLabel, total = total })
    Mech.Notify(src, 'workshop.quote_sent', 'success', { id = o.id, total = total })
    return o.id
end

--- The customer (and only the customer) accepts or declines a quote.
function W.Respond(src, data)
    local o = type(data) == 'table' and orders[int(data.id, 1, 1e9) or 0]
    local cid = cidOf(src)
    if not o or not cid or o.customerCid ~= cid or o.status ~= 'quoted' then return false end
    if now() - o.at > C.Orders.QuoteExpire * 60000 then
        o.status = 'expired'
        return false
    end
    local mech = srcOfCid(o.mechanicCid)
    if data.accept == true then
        o.status, o.acceptedAt = 'accepted', now()
        if mech then Mech.Notify(mech, 'workshop.quote_accepted', 'success', { id = o.id }) end
    else
        o.status = 'declined'
        if mech then Mech.Notify(mech, 'workshop.quote_declined', 'error', { id = o.id }) end
    end
    return true
end

RegisterNetEvent('vanta-mechanicjob:server:RespondQuote', function(data)
    W.Respond(source, data)
end)

--- The order's own mechanic, still on duty with the same job.
local function myOrder(src, data)
    local job, Player = Mech.MechanicJob(src, true)
    local o = job and type(data) == 'table' and orders[int(data.id, 1, 1e9) or 0]
    if not o or o.mechanicCid ~= Player.PlayerData.citizenid or o.shop ~= job.name then return nil end
    return o, job, Player
end

function W.StartOrder(src, data)
    local o = myOrder(src, data)
    if not o or o.status ~= 'accepted' then return Mech.Notify(src, 'workshop.order_bad', 'error') end
    o.status, o.startedAt = 'working', now()
    Mech.Notify(src, 'workshop.order_started', 'success', { id = o.id })
    return true
end

function W.CancelOrder(src, data)
    local o = myOrder(src, data)
    if not o or (o.status ~= 'quoted' and o.status ~= 'accepted' and o.status ~= 'working') then return Mech.Notify(src, 'workshop.order_bad', 'error') end
    o.status = 'cancelled'
    Mech.Notify(src, 'workshop.order_cancelled', 'primary', { id = o.id })
    return true
end

local function payCommission(o)
    if o.commissionPaid or not o.invoice or (o.percent or 0) <= 0 then return false end
    local amount = math.floor(o.total * o.percent / 100)
    if amount <= 0 then o.commissionPaid = true return false end
    local mech, Mechanic = srcOfCid(o.mechanicCid)
    if not mech or not Mechanic or not bankingUp() then return false end -- tried again later
    local reason = ('Commission: work order #%d'):format(o.id)
    local ok, paid = pcall(function() return banking():RemoveMoney(o.shop, amount, reason) end)
    if not ok or not paid then return false end
    o.commissionPaid = true
    Mechanic.Functions.AddMoney('bank', amount, reason)
    Mech.Notify(mech, 'workshop.commission', 'success', { id = o.id, amount = amount })
    return true
end
W.PayCommission = payCommission

--- Invoices a finished job to the customer from the shop's account (vanta-banking).
function W.CompleteOrder(src, data)
    local o, job = myOrder(src, data)
    if not o or o.status ~= 'working' then return Mech.Notify(src, 'workshop.order_bad', 'error') end
    if now() - o.startedAt < C.Orders.MinJobSeconds * 1000 then return Mech.Notify(src, 'workshop.order_soon', 'error') end
    if not bankingUp() then return Mech.Notify(src, 'workshop.no_banking', 'error') end
    local parts = {}
    for _, l in ipairs(o.lines) do parts[#parts + 1] = ('%s x%d'):format(l.label, l.qty) end
    o.status = 'invoicing' -- nothing else can touch it meanwhile
    local ok, id = pcall(function()
        return banking():CreateInvoice({
            kind = 'invoice', senderType = 'job', sender = o.shop, senderName = job.label or o.shop,
            recipient = o.customerCid, amount = o.total,
            reason = (('Work order #%d: %s'):format(o.id, table.concat(parts, ', '))):sub(1, 120),
        })
    end)
    if not ok or not id then
        o.status = 'working'
        return Mech.Notify(src, 'workshop.no_banking', 'error')
    end
    o.status, o.invoice, o.invoicedAt = 'invoiced', id, now()
    Mech.Skill.AddXP(src, C.Orders.XP, ('work order %d'):format(o.id))
    Mech.Notify(src, 'workshop.order_invoiced', 'success', { id = o.id, total = o.total })
    TriggerEvent('qb-log:server:CreateLog', 'mechanic', 'Work order invoice', 'green',
        ('%s (%s) invoiced %s $%d for order #%d'):format(GetPlayerName(src) or '?', o.mechanicCid, o.customerCid, o.total, o.id))
    if C.Commission.On == 'invoice' then payCommission(o) end
    return true
end

--- Is this vanta-banking invoice paid? (vanta-banking has no paid event: read its table.)
local function invoicePaid(id)
    local ok, status = pcall(function() return MySQL.scalar.await('SELECT status FROM vbank_invoices WHERE id = ? LIMIT 1', { id }) end)
    return ok and status == 'paid'
end

--- Pays commission for invoiced orders whose invoice has been paid (and retries ones that couldn't be paid).
function W.CheckPaid()
    if not C.Commission.Enabled then return end
    for _, o in pairs(orders) do
        if o.status == 'invoiced' and not o.commissionPaid then
            if C.Commission.On == 'invoice' or o.paid or invoicePaid(o.invoice) then
                o.paid = true
                payCommission(o)
            end
        end
    end
end

-- If vanta-banking adds TriggerEvent('vanta-banking:server:InvoicePaid', id) after a payment, commission is
-- paid at once. It is a server-only event (not a net event), and the status is still read back.
AddEventHandler('vanta-banking:server:InvoicePaid', function(id)
    id = tonumber(id)
    for _, o in pairs(orders) do
        if o.invoice == id and o.status == 'invoiced' and invoicePaid(id) then
            o.paid = true
            payCommission(o)
        end
    end
end)

CreateThread(function()
    while true do
        Wait(C.Commission.CheckSeconds * 1000)
        W.CheckPaid()
    end
end)

-- ── Supplier ───────────────────────────────────────────────────────────────

local function canOrderParts(job)
    return C.Supplier.Enabled and job ~= nil and (job.isboss == true or gradeOf(job) >= C.Supplier.MinGrade)
end

local function pendingFor(shop)
    local n = 0
    for _, d in pairs(deliveries) do if d.shop == shop then n = n + 1 end end
    return n
end

local function stashOf(shop) return shop .. '_stash' end

local function deliver(key)
    local d = deliveries[key]
    if not d then return end
    deliveries[key] = nil
    local inv, stash, refund = Mech.Inventory(), stashOf(d.shop), 0
    pcall(function() inv:CreateInventory(stash, { label = stash, maxweight = 4000000, slots = 100 }) end)
    for item, qty in pairs(d.items) do
        local ok, added = pcall(function() return inv:AddItem(stash, item, qty, false, {}, 'vanta-mechanicjob:supplier') end)
        if not ok or not added then refund = refund + C.Supplier.Items[item] * qty end
    end
    -- what didn't fit goes back to the shop's account
    if refund > 0 and bankingUp() then pcall(function() banking():AddMoney(d.shop, refund, 'Parts order refund') end) end
    for _, id in ipairs(onDutyMechanics()) do
        local job = Mech.MechanicJob(id, true)
        if job and job.name == d.shop then Mech.Notify(id, 'workshop.parts_arrived', 'success') end
    end
end
W.Deliver = deliver

--- Orders parts from the supplier: priced from the config, paid from the shop's job account.
function W.OrderParts(src, data)
    local job, Player = Mech.MechanicJob(src, true)
    if not job then return Mech.Notify(src, 'error.not_mechanic', 'error') end
    if not canOrderParts(job) then return Mech.Notify(src, 'workshop.parts_rank', 'error') end
    if not Config.Shops[job.name] then return Mech.Notify(src, 'workshop.parts_no_stash', 'error') end
    if type(data) ~= 'table' or type(data.items) ~= 'table' then return Mech.Notify(src, 'workshop.parts_bad', 'error') end
    local items, cost, count = {}, 0, 0
    for item, qty in pairs(data.items) do
        local price = type(item) == 'string' and C.Supplier.Items[item]
        qty = int(qty, 1, C.Supplier.MaxItems)
        if not price or not qty then return Mech.Notify(src, 'workshop.parts_bad', 'error') end
        items[item] = qty
        count = count + qty
        cost = cost + price * qty
    end
    if count == 0 or count > C.Supplier.MaxItems then return Mech.Notify(src, 'workshop.parts_bad', 'error') end
    if pendingFor(job.name) >= C.Supplier.MaxPending then return Mech.Notify(src, 'workshop.parts_pending', 'error') end
    if not Mech.RateLimit(src, 'supplier', C.Supplier.Cooldown * 1000) then return Mech.Notify(src, 'error.slow_down', 'error') end
    if not bankingUp() then return Mech.Notify(src, 'workshop.no_banking', 'error') end
    local ok, paid = pcall(function() return banking():RemoveMoney(job.name, cost, 'Parts order') end)
    if not ok or not paid then return Mech.Notify(src, 'workshop.parts_funds', 'error', { cost = cost }) end

    local key = ('%s:%d:%d'):format(job.name, now(), src)
    deliveries[key] = { shop = job.name, items = items, cost = cost, due = now() + C.Supplier.Delay * 1000, by = Player.PlayerData.citizenid }
    SetTimeout(C.Supplier.Delay * 1000, function() deliver(key) end)
    Mech.Notify(src, 'workshop.parts_ordered', 'success', { cost = cost, min = math.ceil(C.Supplier.Delay / 60) })
    TriggerEvent('qb-log:server:CreateLog', 'mechanic', 'Parts order', 'green',
        ('%s (%s) ordered parts for %s: $%d'):format(GetPlayerName(src) or '?', Player.PlayerData.citizenid, job.name, cost))
    return true
end

-- ── Tablet ─────────────────────────────────────────────────────────────────

--- Everything the tablet shows for this mechanic (nil if they aren't an on-duty mechanic).
function W.Tablet(src)
    local job, Player = Mech.MechanicJob(src, true)
    if not job then return nil end
    prune()
    local here, cid = Mech.Coords(src), Player.PlayerData.citizenid
    local callList = {}
    for _, call in pairs(calls) do
        if call.status == 'open' or call.mechanic == src then
            callList[#callList + 1] = {
                id = call.id, message = call.message, name = call.name, status = call.status, mine = call.mechanic == src,
                distance = math.floor(Mech.Dist(here, call.coords)), age = math.floor((now() - call.at) / 1000),
            }
        end
    end
    table.sort(callList, function(a, b) return a.id > b.id end)
    local orderList = {}
    for _, o in pairs(orders) do
        if o.shop == job.name then
            local v = orderView(o)
            v.mine = o.mechanicCid == cid
            orderList[#orderList + 1] = v
        end
    end
    table.sort(orderList, function(a, b) return a.id > b.id end)
    while #orderList > 30 do table.remove(orderList) end

    local supplier = nil
    if canOrderParts(job) and Config.Shops[job.name] then
        local items, pending = {}, {}
        for item, price in pairs(C.Supplier.Items) do
            local info = Core.Shared.Items[item]
            items[#items + 1] = { name = item, label = info and info.label or item, price = price }
        end
        table.sort(items, function(a, b) return a.label < b.label end)
        for _, d in pairs(deliveries) do
            if d.shop == job.name then pending[#pending + 1] = { cost = d.cost, eta = math.max(0, math.ceil((d.due - now()) / 1000)) } end
        end
        local balance = 0
        if bankingUp() then
            local ok, b = pcall(function() return banking():GetAccountBalance(job.name) end)
            balance = ok and tonumber(b) or 0
        end
        supplier = { items = items, deliveries = pending, balance = balance, max = C.Supplier.MaxItems }
    end

    return {
        me = { name = nameOf(src), shop = job.label or job.name, commission = commissionPercent(job) },
        calls = callList,
        orders = orderList,
        services = serviceList(),
        customers = nearbyCustomers(src),
        supplier = supplier,
        limits = { lines = C.Orders.MaxLines, qty = C.Orders.MaxQty },
    }
end

function W.AcceptCall(src, data)
    if not Mech.MechanicJob(src, true) then return Mech.Notify(src, 'error.not_mechanic', 'error') end
    local call = type(data) == 'table' and calls[int(data.id, 1, 1e9) or 0]
    if not call or call.status ~= 'open' or expired(call) then return Mech.Notify(src, 'workshop.call_gone', 'error') end
    if acceptedBy(src) >= C.Calls.AcceptedMax then return Mech.Notify(src, 'workshop.call_max', 'error', { max = C.Calls.AcceptedMax }) end
    call.status, call.mechanic, call.acceptedAt = 'accepted', src, now()
    Mech.Notify(call.caller, 'workshop.call_accepted', 'success')
    for _, id in ipairs(onDutyMechanics()) do
        if id ~= src then TriggerClientEvent('vanta-mechanicjob:client:CallTaken', id, call.id) end
    end
    TriggerClientEvent('vanta-mechanicjob:client:CallRoute', src, call.id, call.coords)
    return true
end

--- Route again to a call you accepted.
function W.Route(src, data)
    local call = type(data) == 'table' and calls[int(data.id, 1, 1e9) or 0]
    if not call or call.mechanic ~= src or not Mech.MechanicJob(src, true) then return false end
    TriggerClientEvent('vanta-mechanicjob:client:CallRoute', src, call.id, call.coords)
    return true
end

--- The mechanic who accepted it closes it (done).
function W.CloseCall(src, data)
    local call = type(data) == 'table' and calls[int(data.id, 1, 1e9) or 0]
    if not call or call.mechanic ~= src then return false end
    calls[call.id] = nil
    TriggerClientEvent('vanta-mechanicjob:client:CallClosed', src, call.id)
    Mech.Notify(src, 'workshop.call_closed', 'primary', { id = call.id })
    return true
end

-- Tablet actions: one callback, each action checks its own rights. Mechanic actions return the fresh tablet.
local ACTIONS = {
    tablet = function() return true end,
    acceptCall = W.AcceptCall,
    route = W.Route,
    closeCall = W.CloseCall,
    quote = W.Quote,
    startOrder = W.StartOrder,
    completeOrder = W.CompleteOrder,
    cancelOrder = W.CancelOrder,
    orderParts = W.OrderParts,
}

Core.Functions.CreateCallback('vanta-mechanicjob:server:Workshop', function(source, cb, action, data)
    local fn = type(action) == 'string' and ACTIONS[action]
    if not fn or not Mech.MechanicJob(source, true) then return cb(nil) end
    if action ~= 'tablet' and not Mech.RateLimit(source, 'tablet', 300) then return cb(nil) end
    local ok = fn(source, type(data) == 'table' and data or {})
    cb({ ok = ok and true or false, tablet = W.Tablet(source) })
end)

Core.Functions.CreateUseableItem('mech_tablet', function(source)
    if not Mech.MechanicJob(source, true) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
    TriggerClientEvent('vanta-mechanicjob:client:OpenTablet', source)
end)

Core.Commands.Add(C.TabletCommand, Lang:t('commands.mechtablet'), {}, false, function(source)
    if not Mech.MechanicJob(source, true) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
    TriggerClientEvent('vanta-mechanicjob:client:OpenTablet', source)
end)

-- ── Roadside repair (a Mech.Actions job) ───────────────────────────────────

Mech.Actions.roadside = {
    job = true,
    check = function(src, veh, plate)
        if Mech.Ignored(veh) then return nil end
        if not W.CallAt(src, GetEntityCoords(veh), C.Roadside.Radius, plate) then return nil, 'workshop.roadside_no_call' end
        if not Mech.HasItems(src, { [C.Roadside.Tool] = 1 }) then return nil, 'workshop.roadside_no_tool' end
        return { duration = C.Roadside.Time } -- the toolkit is checked, not used up
    end,
    finish = function(src, veh)
        if not Mech.HasItems(src, { [C.Roadside.Tool] = 1 }) then return 'none' end
        Mech.Apply(src, veh, { props = {
            engineHealth = math.max(GetVehicleEngineHealth(veh), C.Roadside.Engine),
            bodyHealth = math.max(GetVehicleBodyHealth(veh), C.Roadside.Body),
        } })
        Mech.Skill.AddXP(src, C.Roadside.XP, 'roadside')
        Mech.Notify(src, 'workshop.roadside_done', 'success')
        return 'roadside'
    end,
}

-- ── Flatbed (Mech.Actions jobs: 'tow' on the car, 'unload' on the flatbed) ─

local function owner(veh, src)
    local o = NetworkGetEntityOwner(veh)
    return (o and o > 0) and o or src
end

local function flatbedCfg(veh)
    local model = GetEntityModel(veh)
    for name, cfg in pairs(C.Tow.Flatbeds) do
        if joaat(name) == model then return cfg end
    end
end

local function cleanTows()
    for flat, target in pairs(carrying) do
        if not DoesEntityExist(flat) or not DoesEntityExist(target) then carrying[flat], carriedBy[target] = nil, nil end
    end
    for tower, r in pairs(ropes) do
        if not DoesEntityExist(tower) or not DoesEntityExist(r.target) then ropes[tower], roped[r.target] = nil, nil end
    end
end

--- Checks a flatbed load. Returns the flatbed entity and its config, or nil and an error key.
local function checkLoad(src, veh, plate, flatNet)
    cleanTows()
    local flat = Mech.FindVehicle(src, flatNet, C.Tow.LoadDistance + Config.WorkDistance)
    local cfg = flat and flatbedCfg(flat)
    if not flat or flat == veh or not cfg then return nil, 'workshop.tow_no_flatbed' end
    if C.Tow.NeedShopVehicle and not Mech.ShopVehicle(flat) then return nil, 'workshop.tow_not_shop' end
    if carrying[flat] then return nil, 'workshop.tow_full' end
    if carriedBy[veh] or roped[veh] or ropes[veh] or carrying[veh] then return nil, 'workshop.tow_busy' end
    if Mech.Dist(GetEntityCoords(flat), GetEntityCoords(veh)) > C.Tow.LoadDistance then return nil, 'workshop.tow_far' end
    if Mech.Ignored(veh) or flatbedCfg(veh) then return nil end
    if occupied(veh) then return nil, 'workshop.tow_occupied' end
    if not W.Towable(src, veh, plate) then return nil, 'workshop.tow_not_broken' end
    return flat, cfg
end

Mech.Actions.tow = {
    job = true,
    check = function(src, veh, plate, data)
        local flat, err = checkLoad(src, veh, plate, data.flatbed)
        if not flat then return nil, err end
        return { duration = C.Tow.LoadTime, flatNet = NetworkGetNetworkIdFromEntity(flat) }
    end,
    finish = function(src, veh, plate, job)
        local flat, cfg = checkLoad(src, veh, plate, job.flatNet)
        if not flat then return 'none' end -- something changed meanwhile: nothing loaded, nothing billed
        carrying[flat], carriedBy[veh] = veh, flat
        TriggerClientEvent('vanta-mechanicjob:client:TowAttach', owner(veh, src), NetworkGetNetworkIdFromEntity(veh), job.flatNet, cfg)
        Mech.Notify(src, 'workshop.tow_loaded', 'success')
        return 'tow'
    end,
}

Mech.Actions.unload = {
    job = true,
    check = function(src, veh)
        cleanTows()
        if not flatbedCfg(veh) then return nil, 'workshop.tow_no_flatbed' end
        if not carrying[veh] then return nil, 'workshop.tow_empty' end
        return { duration = C.Tow.UnloadTime }
    end,
    finish = function(src, veh)
        local target = carrying[veh]
        if not target then return 'none' end
        carrying[veh], carriedBy[target] = nil, nil
        if DoesEntityExist(target) then
            TriggerClientEvent('vanta-mechanicjob:client:TowDetach', owner(target, src), NetworkGetNetworkIdFromEntity(target), NetworkGetNetworkIdFromEntity(veh))
        end
        Mech.Notify(src, 'workshop.tow_unloaded', 'success')
        return 'none'
    end,
}

--- Is this flatbed carrying a car? (for the client to pick load or unload)
Core.Functions.CreateCallback('vanta-mechanicjob:server:FlatbedLoaded', function(source, cb, netId)
    if not Mech.MechanicJob(source, true) then return cb(nil) end
    cleanTows()
    local flat = Mech.FindVehicle(source, netId, C.Tow.LoadDistance + Config.WorkDistance)
    cb(flat and carrying[flat] ~= nil or false)
end)

-- ── Tow rope (driver of the towing car, with a tow_rope) ───────────────────

local function nearbyPlayers(coords, range)
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if Mech.Dist(Mech.Coords(id), coords) <= range then list[#list + 1] = id end
    end
    return list
end

local function ropeVisual(tower, target, on)
    for _, id in ipairs(nearbyPlayers(GetEntityCoords(tower), C.Rope.VisualRange)) do
        TriggerClientEvent('vanta-mechanicjob:client:RopeVisual', id, NetworkGetNetworkIdFromEntity(tower), NetworkGetNetworkIdFromEntity(target), on, C.Rope.Length)
    end
end

function W.RopeDetach(src, tower)
    local r = ropes[tower]
    if not r then return false end
    ropes[tower], roped[r.target] = nil, nil
    if DoesEntityExist(r.target) then
        TriggerClientEvent('vanta-mechanicjob:client:RopeDetach', owner(r.target, src), NetworkGetNetworkIdFromEntity(r.target))
        ropeVisual(tower, r.target, false)
    end
    Mech.Notify(src, 'workshop.rope_off', 'primary')
    return true
end

--- The driver of `tower` ties the car `targetNet` behind it (or unties it if already towing).
function W.Rope(src, targetNet)
    if not Mech.JobOk(src, C.Rope.NeedJob) then return Mech.Notify(src, 'error.not_mechanic', 'error') end
    if not Mech.RateLimit(src, 'rope', 2000) then return false end
    cleanTows()
    local ped = GetPlayerPed(src)
    local tower = ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    if tower == 0 or GetPedInVehicleSeat(tower, -1) ~= ped then return Mech.Notify(src, 'workshop.rope_drive', 'error') end
    if ropes[tower] then return W.RopeDetach(src, tower) end
    if not Mech.HasItems(src, { [C.Rope.Item] = 1 }) then return Mech.Notify(src, 'error.no_materials', 'error') end
    local target, plate = Mech.FindVehicle(src, targetNet, C.Rope.Distance + 6.0)
    if not target or target == tower or Mech.Ignored(target) or Mech.Ignored(tower) then return Mech.Notify(src, 'workshop.rope_none', 'error') end
    if Mech.Dist(GetEntityCoords(tower), GetEntityCoords(target)) > C.Rope.Distance then return Mech.Notify(src, 'workshop.tow_far', 'error') end
    if carriedBy[target] or roped[target] or ropes[target] or roped[tower] or carriedBy[tower] then return Mech.Notify(src, 'workshop.tow_busy', 'error') end
    if occupied(target) then return Mech.Notify(src, 'workshop.tow_occupied', 'error') end
    if not W.Towable(src, target, plate, { keys = true }) then return Mech.Notify(src, 'workshop.tow_not_broken', 'error') end
    ropes[tower], roped[target] = { target = target, by = src }, tower
    TriggerClientEvent('vanta-mechanicjob:client:RopeAttach', owner(target, src), NetworkGetNetworkIdFromEntity(target), NetworkGetNetworkIdFromEntity(tower), C.Rope.Length)
    ropeVisual(tower, target, true)
    Mech.Notify(src, 'workshop.rope_on', 'success')
    return true
end

RegisterNetEvent('vanta-mechanicjob:server:Rope', function(targetNet)
    W.Rope(source, targetNet)
end)

Core.Functions.CreateUseableItem(C.Rope.Item, function(source)
    if not Mech.JobOk(source, C.Rope.NeedJob) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
    TriggerClientEvent('vanta-mechanicjob:client:UseTowRope', source)
end)

-- /tow and /roadside for mechanics without the radial menu or target
Core.Commands.Add('tow', Lang:t('commands.tow'), {}, false, function(source)
    if not Mech.MechanicJob(source, true) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
    TriggerClientEvent('vanta-mechanicjob:client:Tow', source)
end)

Core.Commands.Add('roadside', Lang:t('commands.roadside'), {}, false, function(source)
    if not Mech.MechanicJob(source, true) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
    TriggerClientEvent('vanta-mechanicjob:client:Roadside', source)
end)

AddEventHandler('playerDropped', function()
    local src = source
    for id, call in pairs(calls) do
        if call.caller == src then calls[id] = nil
        elseif call.mechanic == src then call.status, call.mechanic = 'open', nil end
    end
end)

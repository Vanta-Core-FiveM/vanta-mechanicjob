-- vanta-mechanicjob server: shared helpers, the shops (duty is vanta-core's, stash, job vehicles), billing
-- and the admin /fix. Clients only ask: the server checks the job, duty, distance, items and timing itself.
-- server/status.lua keeps vehicle wear per plate, server/work.lua runs every repair, upgrade and paint job.

Core = exports['vanta-core']:GetCoreObject()
AddEventHandler('Vanta:Server:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

Mech = {} -- shared by the server files (and the tests)

function Mech.Now() return GetGameTimer() end

local function invName() return Core.Config.Integrations and Core.Config.Integrations.Inventory or 'vanta-inventory' end
function Mech.Inventory() return exports[invName()] end

function Mech.ItemBox(src, name, kind)
    local item = Core.Shared.Items[name]
    if item then TriggerClientEvent(invName() .. ':client:ItemBox', src, item, kind) end
end

function Mech.Notify(src, key, kind, subs)
    if not src or src == 0 then return end
    Core.Functions.Notify(src, Lang:t(key, subs), kind or 'primary')
end

function Mech.Plate(plate)
    if type(plate) ~= 'string' then return nil end
    plate = plate:gsub('^%s+', ''):gsub('%s+$', ''):upper()
    return plate ~= '' and plate or nil
end

function Mech.Coords(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    return GetEntityCoords(ped)
end

function Mech.Dist(a, b)
    if not a or not b then return math.huge end
    return #(vector3(a.x, a.y, a.z) - vector3(b.x, b.y, b.z))
end

local lastAction = {}
--- false if src did `kind` less than `ms` ago
function Mech.RateLimit(src, kind, ms)
    local t = lastAction[src] or {}
    lastAction[src] = t
    if t[kind] and Mech.Now() - t[kind] < ms then return false end
    t[kind] = Mech.Now()
    return true
end

-- ── Jobs ───────────────────────────────────────────────────────────────────

--- The player's job if they're a mechanic (job type 'mechanic' or one of the shop jobs), optionally on duty.
function Mech.MechanicJob(src, needDuty)
    local Player = Core.Functions.GetPlayer(src)
    local job = Player and Player.PlayerData.job
    if not job then return nil end
    if job.type ~= 'mechanic' and not Config.Shops[job.name] then return nil end
    if needDuty and not job.onduty then return nil end
    return job, Player
end

--- Can this player use this shop's stash, garage and paint booth? (Managed shops: only that job.)
function Mech.ShopAccess(src, shopName)
    local shop = Config.Shops[shopName]
    local job = Mech.MechanicJob(src, true)
    if not shop or not job then return false end
    if shop.managed and job.name ~= shopName then return false end
    return true
end

--- Does this action need an on-duty mechanic (Config.RequireJob), and is the player one?
function Mech.JobOk(src, needsJob)
    if not needsJob then return Core.Functions.GetPlayer(src) ~= nil end
    return Mech.MechanicJob(src, true) ~= nil
end

-- ── Vehicles ───────────────────────────────────────────────────────────────

local ignoredModels = {}
for _, name in ipairs(Config.IgnoreModels or {}) do ignoredModels[joaat(name)] = true end

function Mech.Ignored(veh)
    return Config.IgnoreTypes[GetVehicleType(veh) or ''] == true or ignoredModels[GetEntityModel(veh)] == true
end

--- The vehicle for a network id, with its plate, if it exists and is within maxDist of src.
--- Also callable as Mech.Vehicle(src, netId, maxDist); Mech.Vehicle.Get / Save are the per-plate
--- store in server/api.lua.
function Mech.FindVehicle(src, netId, maxDist)
    netId = tonumber(netId)
    if not netId then return nil end
    local veh = NetworkGetEntityFromNetworkId(netId)
    if not veh or veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return nil end
    if maxDist and Mech.Dist(Mech.Coords(src), GetEntityCoords(veh)) > maxDist then return nil end
    return veh, Mech.Plate(GetVehicleNumberPlateText(veh))
end

Mech.Vehicle = setmetatable({}, { __call = function(_, src, netId, maxDist) return Mech.FindVehicle(src, netId, maxDist) end })

--- Sends a change to the client that owns the vehicle (only the owner's changes stick and sync).
function Mech.Apply(src, veh, payload)
    local owner = NetworkGetEntityOwner(veh)
    if not owner or owner <= 0 then owner = src end
    TriggerClientEvent('vanta-mechanicjob:client:Apply', owner, NetworkGetNetworkIdFromEntity(veh), payload)
end

--- Saves a (server-built) property change into player_vehicles.mods, for player-owned vehicles.
function Mech.SaveProps(plate, patch)
    if not plate or type(patch) ~= 'table' then return false end
    local row = MySQL.scalar.await('SELECT mods FROM player_vehicles WHERE plate = ? LIMIT 1', { plate })
    if not row then return false end
    local ok, mods = pcall(json.decode, row)
    if not ok or type(mods) ~= 'table' then mods = {} end
    for k, v in pairs(patch) do mods[k] = v end
    MySQL.update('UPDATE player_vehicles SET mods = ? WHERE plate = ?', { json.encode(mods), plate })
    return true
end

-- ── Shops: stash and job vehicles ──────────────────────────────────────────

local function nearShop(src, shopName, point, maxDist)
    local shop = Config.Shops[shopName]
    local spot = shop and point(shop)
    return spot ~= nil and Mech.Dist(Mech.Coords(src), spot) <= maxDist
end

RegisterNetEvent('vanta-mechanicjob:server:OpenStash', function(shopName)
    local src = source
    if type(shopName) ~= 'string' or not Mech.ShopAccess(src, shopName) then return end
    if not nearShop(src, shopName, function(s) return s.stash end, 3.0) then return end
    Mech.Inventory():OpenInventory(src, shopName .. '_stash', { maxweight = 4000000, slots = 100 })
end)

local shopVehicles = {} -- [entity] = shopName: only these can be put back in a shop garage

--- The shop a vehicle was taken out of by this resource (nil for any other vehicle).
function Mech.ShopVehicle(veh) return shopVehicles[veh] end

Core.Functions.CreateCallback('vanta-mechanicjob:server:TakeVehicle', function(source, cb, shopName, model)
    local shop = Config.Shops[shopName]
    local garage = shop and shop.vehicles
    if not garage or type(model) ~= 'string' or not Mech.ShopAccess(source, shopName) then return cb(nil) end
    if Mech.Dist(Mech.Coords(source), garage.withdraw) > 10.0 then return cb(nil) end
    local listed = false
    for _, name in ipairs(garage.list) do if name == model then listed = true end end
    if not listed or not Mech.RateLimit(source, 'vehicle', 5000) then return cb(nil) end

    local veh = Core.Functions.SpawnVehicle(source, model, garage.spawn, true)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return cb(nil) end
    local plate = 'MECH' .. tostring(math.random(1000, 9999))
    SetVehicleNumberPlateText(veh, plate)
    shopVehicles[veh] = shopName
    -- keys come from the server (vanta-vehiclekeys refuses keys a client asks for on its own)
    for _, keys in ipairs({ 'vanta-vehiclekeys', 'qb-vehiclekeys' }) do
        if GetResourceState(keys) == 'started' then
            pcall(function() exports[keys]:GiveKeys(source, plate) end)
            break
        end
    end
    cb(NetworkGetNetworkIdFromEntity(veh))
end)

-- Parking a shop vehicle: only one this resource spawned, that you're driving, at that shop's garage
RegisterNetEvent('vanta-mechanicjob:server:StoreVehicle', function(shopName)
    local src = source
    local shop = Config.Shops[shopName]
    if not shop or not shop.vehicles or not Mech.ShopAccess(src, shopName) then return end
    local ped = GetPlayerPed(src)
    local veh = GetVehiclePedIsIn(ped, false)
    if not veh or veh == 0 or not shopVehicles[veh] or GetPedInVehicleSeat(veh, -1) ~= ped then
        return Mech.Notify(src, 'error.not_shop_vehicle', 'error')
    end
    if Mech.Dist(GetEntityCoords(veh), shop.vehicles.withdraw) > 15.0 then return end
    shopVehicles[veh] = nil
    DeleteEntity(veh)
end)

-- ── Billing (vanta-banking invoices) ───────────────────────────────────────

local work = {} -- [src] = { total, count, kinds = { [kind] = n }, at }

--- Adds a finished job to the mechanic's open work, priced from the server config.
function Mech.AddWork(src, kind)
    local price = Config.Billing.Enabled and Config.Billing.Prices[kind]
    if not price or price <= 0 or not Mech.MechanicJob(src, true) then return end
    local w = work[src]
    if not w or Mech.Now() - w.at > Config.Billing.Expire * 60000 then w = { total = 0, count = 0, kinds = {} } end
    w.total = w.total + price
    w.count = w.count + 1
    w.kinds[kind] = (w.kinds[kind] or 0) + 1
    w.at = Mech.Now()
    work[src] = w
end

function Mech.OpenWork(src)
    local w = work[src]
    if not w or Mech.Now() - w.at > Config.Billing.Expire * 60000 then return nil end
    return w
end

--- Bills the player `target` (next to the mechanic) for the mechanic's open work. Returns the invoice id.
function Mech.Bill(src, target)
    local job, Player = Mech.MechanicJob(src, true)
    if not job then return Mech.Notify(src, 'error.not_mechanic', 'error') end
    if not Config.Billing.Enabled or GetResourceState('vanta-banking') ~= 'started' then return Mech.Notify(src, 'error.no_billing', 'error') end
    if not Mech.RateLimit(src, 'bill', 5000) then return Mech.Notify(src, 'error.slow_down', 'error') end
    local w = Mech.OpenWork(src)
    if not w or w.total <= 0 then return Mech.Notify(src, 'error.no_work', 'error') end
    target = tonumber(target)
    local Customer = target and Core.Functions.GetPlayer(target)
    if not Customer or target == src then return Mech.Notify(src, 'error.no_player', 'error') end
    if Mech.Dist(Mech.Coords(src), Mech.Coords(target)) > Config.Billing.Distance then return Mech.Notify(src, 'error.no_player', 'error') end

    local parts = {}
    for kind, n in pairs(w.kinds) do parts[#parts + 1] = ('%s x%d'):format(Lang:t('work.' .. kind), n) end
    table.sort(parts)
    local ok, id = pcall(function()
        return exports['vanta-banking']:CreateInvoice({
            kind = 'invoice', senderType = 'job', sender = job.name, senderName = job.label or job.name,
            recipient = Customer.PlayerData.citizenid, amount = w.total,
            reason = (Lang:t('work.reason') .. ': ' .. table.concat(parts, ', ')):sub(1, 120),
        })
    end)
    if not ok or not id then return Mech.Notify(src, 'error.no_billing', 'error') end
    work[src] = nil
    Mech.Notify(src, 'success.billed', 'success', { amount = w.total })
    TriggerEvent('qb-log:server:CreateLog', 'mechanic', 'Mechanic invoice', 'green',
        ('%s (%s) billed %s $%d'):format(GetPlayerName(src) or '?', Player.PlayerData.citizenid, Customer.PlayerData.citizenid, w.total))
    return id
end

RegisterNetEvent('vanta-mechanicjob:server:Bill', function(target)
    Mech.Bill(source, target)
end)

Core.Functions.CreateCallback('vanta-mechanicjob:server:OpenWork', function(source, cb)
    local w = Mech.MechanicJob(source, true) and Mech.OpenWork(source)
    cb(w and w.total or 0)
end)

Core.Commands.Add('mechbill', Lang:t('commands.mechbill'), { { name = 'id', help = Lang:t('commands.player_id') } }, true, function(source, args)
    Mech.Bill(source, args[1])
end)

-- ── Admin ──────────────────────────────────────────────────────────────────

Core.Commands.Add('fix', Lang:t('commands.fix'), {}, false, function(source)
    local ped = GetPlayerPed(source)
    local veh = ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    if veh == 0 then return end
    Mech.ResetStatus(Mech.Plate(GetVehicleNumberPlateText(veh)))
    Mech.Apply(source, veh, { repair = 'everything' })
end, 'admin')

AddEventHandler('playerDropped', function()
    local src = source
    lastAction[src], work[src] = nil, nil
end)

-- Tiered parts on the server: the 'tier' job (Start / Finish in server/work.lua), the usable
-- veh_<part>_<tier> items and the info the install page shows. The server checks the part, the tier,
-- the item and the mechanic's skill; the client only says which vehicle and how many mod levels it has.

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return math.floor(v)
end

local function itemFor(part, tier) return ('veh_%s_%s'):format(part, tier:lower()) end

local function tiersOf(plate) return Mech.Vehicle.Get(plate).parts or {} end

Mech.Actions.tier = {
    job = Config.RequireJob,
    check = function(src, veh, plate, data)
        local part = type(data.part) == 'string' and Config.TieredParts[data.part]
        local tier = type(data.tier) == 'string' and Config.Tiers[data.tier]
        if not part or not tier or Mech.Ignored(veh) then return nil end
        if Mech.Skill.Level(src) < tier.level then return nil, 'skill.too_low', { level = tier.level } end
        if tiersOf(plate)[data.part] == data.tier then return nil, 'parts.already' end
        local job = { items = { [itemFor(data.part, data.tier)] = 1 }, duration = tier.time, part = data.part, tier = data.tier }
        if part.toggle then
            job.patch, job.toggles = { modTurbo = true }, { [part.slot] = true }
        else
            -- the client may only lower the level (a model with fewer mod levels than the tier's)
            local max = int(data.max, 0, 50) or tier.mod
            job.patch = { [Config.ModKeys[part.slot]] = math.min(tier.mod, max) }
        end
        return job
    end,
    finish = function(src, veh, plate, job)
        Mech.Apply(src, veh, { props = job.patch, toggles = job.toggles })
        Mech.SaveProps(plate, job.patch)
        local tiers = tiersOf(plate)
        tiers[job.part] = job.tier
        Mech.Vehicle.Save(plate, { parts = tiers })
        Mech.Skill.AddXP(src, Config.Tiers[job.tier].xp, ('tier %s %s'):format(job.part, job.tier))
        Mech.Notify(src, 'parts.installed', 'success', { part = Lang:t('work.' .. job.part), tier = job.tier })
        return 'tier_' .. job.tier:lower() -- billed at Config.Billing.Prices.tier_<tier>
    end,
}

-- What the install page shows: the vehicle's tiers and the mechanic's own skill
Core.Functions.CreateCallback('vanta-mechanicjob:server:PartsInfo', function(source, cb, netId)
    if not Mech.JobOk(source, Config.RequireJob) then return cb(nil) end
    local veh, plate = Mech.FindVehicle(source, netId, Config.WorkDistance)
    if not veh or not plate or Mech.Ignored(veh) then return cb(nil) end
    cb({ plate = plate, tiers = tiersOf(plate), skill = Mech.Skill.Get(source) })
end)

for part in pairs(Config.TieredParts) do
    for tier in pairs(Config.Tiers) do
        Core.Functions.CreateUseableItem(itemFor(part, tier), function(source)
            if not Mech.JobOk(source, Config.RequireJob) then return Mech.Notify(source, 'error.not_mechanic', 'error') end
            TriggerClientEvent('vanta-mechanicjob:client:installTier', source, part, tier)
        end)
    end
end

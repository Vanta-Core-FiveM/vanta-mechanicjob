-- Tests for tiered parts (config/modules/parts.lua, server/modules/parts.lua).
-- Usage (from the repo root): lua tools/test_parts.lua
local H = dofile('tools/harness.lua')
local check = H.check
H.loadServer({ 'config/modules/parts.lua' }, { 'server/modules/parts.lua' })

local APPLY = 'vanta-mechanicjob:client:Apply'
H.join(1, vector3(0, 0, 0), H.mechanic())                -- on-duty mechanic, skill level 1
H.join(2, vector3(1, 0, 0))                              -- the customer, a civilian
H.join(4, vector3(2, 0, 0), H.mechanic('mechanic', false)) -- off duty
H.ownVehicle('OWNED1', 'C2', { modEngine = -1, color1 = 3 })
local car = H.vehicle(50, 'OWNED1', vector3(2, 0, 0), { owner = 2 })
local function xpTo(src, xp) H.players[src].PlayerData.metadata.mechskill = xp end
local function applies() return #H.sentTo(APPLY) end

-- ── who may install ──
H.items[1].veh_engine_c = 1
H.items[2].veh_engine_c = 1
H.items[4].veh_engine_c = 1
check('a civilian can\'t install a tiered part', H.start(2, 'tier', 50, { part = 'engine', tier = 'C' }) == nil)
check('nor an off-duty mechanic', H.start(4, 'tier', 50, { part = 'engine', tier = 'C' }) == nil)
check('an unknown part is refused', H.start(1, 'tier', 50, { part = 'wings', tier = 'C' }) == nil)
check('an unknown tier is refused', H.start(1, 'tier', 50, { part = 'engine', tier = 'X' }) == nil)
check('tiers are exact (no lower case)', H.start(1, 'tier', 50, { part = 'engine', tier = 'c' }) == nil)
check('a part you don\'t carry is refused', H.start(1, 'tier', 50, { part = 'brakes', tier = 'C' }) == nil)
H.vehicle(51, 'FAR1', vector3(300, 0, 0))
check('a vehicle across the map is refused', H.start(1, 'tier', 51, { part = 'engine', tier = 'C' }) == nil)
H.vehicle(53, 'BOAT1', vector3(0, 2, 0), { vtype = 'boat' })
check('boats are refused', H.start(1, 'tier', 53, { part = 'engine', tier = 'C' }) == nil)

-- ── skill ──
H.items[1].veh_engine_a = 1
check('an A part needs skill level 3', H.start(1, 'tier', 50, { part = 'engine', tier = 'A' }) == nil)
check('and the mechanic is told which level', H.lastNote(1).text:find('level 3') ~= nil, H.lastNote(1).text)
check('a C part only needs level 1', H.start(1, 'tier', 50, { part = 'engine', tier = 'C' }) == Config.Tiers.C.time)
H.from(1, 'vanta-mechanicjob:server:Cancel')

-- ── installing ──
xpTo(1, Config.Skill.Levels[3]) -- level 3
local d = H.start(1, 'tier', 50, { part = 'engine', tier = 'A', max = 3 })
check('the server picks how long it takes', d == Config.Tiers.A.time, d)
H.finish(1, 'tier', 1000)
check('finishing early installs nothing and keeps the part', H.items[1].veh_engine_a == 1 and applies() == 0)
H.start(1, 'tier', 50, { part = 'engine', tier = 'A', max = 3 })
H.finish(1, 'tier', Config.Tiers.A.time)
local apply = H.lastSent(APPLY)
check('after the time the part is used', H.items[1].veh_engine_a == 0)
check('the change goes to the client that owns the vehicle', apply and apply.target == 2 and apply.args[1] == 50)
check('with the tier\'s mod level', apply and apply.args[2].props.modEngine == Config.Tiers.A.mod)
check('saved into the owned vehicle\'s mods', H.decoded('OWNED1').modEngine == Config.Tiers.A.mod and H.decoded('OWNED1').color1 == 3)
check('and the tier is saved per plate', Mech.Vehicle.Get('OWNED1').parts.engine == 'A' and json.decode(H.mechdb.OWNED1).parts.engine == 'A')
check('the mechanic gets the tier\'s XP', Mech.Skill.Get(1).xp == Config.Skill.Levels[3] + Config.Tiers.A.xp)
local work = Mech.OpenWork(1)
check('billed at the tier\'s price', work and work.total == Config.Billing.Prices.tier_a and work.kinds.tier_a == 1)
check('the bill reason has text for it', Lang:t('work.tier_a') ~= 'work.tier_a')

H.items[1].veh_engine_a = 1
check('the same tier again is refused', H.start(1, 'tier', 50, { part = 'engine', tier = 'A' }) == nil and H.lastNote(1).text == Lang:t('parts.already'))

-- the client can only lower the mod level (a model with fewer levels), never raise it
xpTo(1, Config.Skill.Levels[4])
H.items[1].veh_engine_s = 3
H.start(1, 'tier', 50, { part = 'engine', tier = 'S', max = 1 })
H.finish(1, 'tier')
check('a model with fewer levels gets its top level', H.lastSent(APPLY).args[2].props.modEngine == 1)
H.items[1].veh_engine_b = 1
H.start(1, 'tier', 50, { part = 'engine', tier = 'B', max = 50 })
H.finish(1, 'tier')
check('a big max doesn\'t raise the level past the tier', H.lastSent(APPLY).args[2].props.modEngine == Config.Tiers.B.mod)
H.start(1, 'tier', 50, { part = 'engine', tier = 'S', max = 'lots' })
H.finish(1, 'tier')
check('nonsense max falls back to the tier', H.lastSent(APPLY).args[2].props.modEngine == Config.Tiers.S.mod)

H.items[1].veh_turbo_c = 1
H.start(1, 'tier', 50, { part = 'turbo', tier = 'C' })
H.finish(1, 'tier')
apply = H.lastSent(APPLY)
check('turbo tiers switch the turbo on', apply.args[2].toggles[18] == true and apply.args[2].props.modTurbo == true and Mech.Vehicle.Get('OWNED1').parts.turbo == 'C')
check('other parts keep their tier', Mech.Vehicle.Get('OWNED1').parts.engine == 'S')

-- walking off or swapping the vehicle mid-job
H.items[1].veh_brakes_b = 1
H.start(1, 'tier', 50, { part = 'brakes', tier = 'B' })
H.move(1, vector3(100, 0, 0))
H.finish(1, 'tier')
check('walking away before it\'s done installs nothing', H.items[1].veh_brakes_b == 1 and Mech.Vehicle.Get('OWNED1').parts.brakes == nil)
H.move(1, vector3(0, 0, 0))
H.start(1, 'tier', 50, { part = 'brakes', tier = 'B' })
car.plate = 'OTHER1'
H.finish(1, 'tier')
car.plate = 'OWNED1'
check('a different vehicle at the end installs nothing', H.items[1].veh_brakes_b == 1)

-- an old level kit replaces the tier in that slot
H.items[1].veh_engine = 1
H.start(1, 'performance', 50, { mod = 'engine', level = 0 })
H.finish(1, 'performance')
check('a veh_engine level kit still works', H.lastSent(APPLY).args[2].props.modEngine == 0 and H.items[1].veh_engine == 0)
check('and clears the engine tier (the car no longer has it)', Mech.Vehicle.Get('OWNED1').parts.engine == nil and Mech.Vehicle.Get('OWNED1').parts.turbo == 'C')

-- ── the install page's info ──
check('a civilian can\'t read a car\'s tiers', H.call('vanta-mechanicjob:server:PartsInfo', 2, 50) == nil)
check('nor from across the map', H.call('vanta-mechanicjob:server:PartsInfo', 1, 51) == nil)
local info = H.call('vanta-mechanicjob:server:PartsInfo', 1, 50)
check('a mechanic next to it sees its tiers and their own skill', info and info.plate == 'OWNED1' and info.tiers.turbo == 'C' and info.skill.level == Mech.Skill.Level(1))

-- ── usable items ──
local count = 0
for part in pairs(Config.TieredParts) do
    for tier in pairs(Config.Tiers) do
        local item = ('veh_%s_%s'):format(part, tier:lower())
        if H.useables[item] then count = count + 1 end
    end
end
check('every part and tier is a usable item', count == 20, count)
H.useables.veh_brakes_a(2)
check('a civilian using one gets nothing', #H.sentTo('vanta-mechanicjob:client:installTier', 2) == 0)
H.useables.veh_brakes_a(1)
local ev = H.sentTo('vanta-mechanicjob:client:installTier', 1)[1]
check('a mechanic gets the install page for that part and tier', ev and ev.args[1] == 'brakes' and ev.args[2] == 'A')

-- ── config sanity ──
for _, tier in ipairs(Config.TierOrder) do
    check('tier ' .. tier .. ' is configured', Config.Tiers[tier] and Config.Billing.Prices['tier_' .. tier:lower()])
end
for part, cfg in pairs(Config.TieredParts) do
    check(part .. ' has a mod key and text', (cfg.toggle or Config.ModKeys[cfg.slot]) and Lang:t('work.' .. part) ~= 'work.' .. part)
end

H.checkLangKeys({ 'server/modules/parts.lua', 'client/modules/parts.lua' })
H.done()

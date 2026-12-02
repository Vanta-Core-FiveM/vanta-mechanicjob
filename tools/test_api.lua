-- Tests for the shared server API (server/api.lua): Mech.Skill and the Mech.Vehicle per-plate store,
-- plus the module layout (Config.UiModules and its page scripts).
-- Usage (from the repo root): lua tools/test_api.lua
local H = dofile('tools/harness.lua')
local check = H.check
H.loadServer({ 'config/modules/parts.lua' }, { 'server/modules/parts.lua' })

-- ── skill ──
local P1 = H.join(1, vector3(0, 0, 0), H.mechanic())
H.join(2, vector3(1, 0, 0))
local levels = Config.Skill.Levels

check('a new character is level 1 with 0 XP', Mech.Skill.Get(1).xp == 0 and Mech.Skill.Level(1) == 1)
check('nobody loaded is level 0', Mech.Skill.Level(99) == 0 and Mech.Skill.Get(99) == nil)
check('levels come from Config.Skill.Levels', Mech.Skill.LevelFor(levels[2] - 1) == 1 and Mech.Skill.LevelFor(levels[2]) == 2
    and Mech.Skill.LevelFor(10 ^ 8) == #levels)
check('Get says what the next level needs', Mech.Skill.Get(1).next == levels[2] and Mech.Skill.Get(1).max == #levels)

local xp, level, up = Mech.Skill.AddXP(1, 100, 'test')
check('AddXP adds and saves in the mechskill metadata', xp == 100 and P1.PlayerData.metadata.mechskill == 100 and level == 1 and up == false)
for _, bad in ipairs({ 0, -50, 'lots', 0 / 0, nil }) do
    check('AddXP refuses ' .. tostring(bad), Mech.Skill.AddXP(1, bad) == nil and Mech.Skill.Get(1).xp == 100)
end
xp = Mech.Skill.AddXP(1, 10 ^ 9)
check('one AddXP is capped at Config.Skill.MaxPerAction', xp == 100 + Config.Skill.MaxPerAction, xp)
check('reaching a level tells the player', Mech.Skill.Level(1) == 2 and H.lastNote(1).text:find('level 2') ~= nil)
check('fractions are rounded down', Mech.Skill.AddXP(1, 2.9) == 100 + Config.Skill.MaxPerAction + 2)
P1.PlayerData.metadata.mechskill = 'junk'
check('junk metadata reads as 0', Mech.Skill.Get(1).xp == 0)
P1.PlayerData.metadata.mechskill = -40
check('negative metadata reads as 0', Mech.Skill.Get(1).xp == 0)
local changed
AddEventHandler('vanta-mechanicjob:server:SkillChanged', function(src, x, l, reason) changed = { src, x, l, reason } end)
Mech.Skill.AddXP(1, 5, 'why')
check('other server code hears about XP changes', changed and changed[1] == 1 and changed[2] == 5 and changed[4] == 'why')

check('a player can read their own skill', H.call('vanta-mechanicjob:server:GetSkill', 2).level == 1)
check('/setmechxp is admin only', H.commands.setmechxp.perm == 'admin')
H.commands.setmechxp.fn(9, { '1', tostring(levels[3]) })
check('/setmechxp sets it', Mech.Skill.Level(1) == 3)
H.commands.setmechxp.fn(9, { '1', '-5' })
check('/setmechxp refuses nonsense', Mech.Skill.Level(1) == 3)
check('/mechskill exists for everyone', H.commands.mechskill and H.commands.mechskill.perm == nil)

-- ── per-plate vehicle store ──
check('an unknown plate has no data', next(Mech.Vehicle.Get('NPC1')) == nil)
check('bad input is refused', Mech.Vehicle.Get(nil) == nil and not Mech.Vehicle.Save(nil, {}) and not Mech.Vehicle.Save('NPC1', 'x'))
local inserts = #H.queries
check('saving an unowned plate works in memory', Mech.Vehicle.Save('NPC1', { parts = { engine = 'C' } }) and Mech.Vehicle.Get('npc1 ').parts.engine == 'C')
local wrote = false
for i = inserts + 1, #H.queries do if H.queries[i]:find('INSERT INTO vanta_mech_vehicles') then wrote = true end end
check('but isn\'t written to the database', not wrote and H.mechdb.NPC1 == nil)
local copy = Mech.Vehicle.Get('NPC1')
copy.parts.engine = 'S'
check('Get returns a copy (changes need Save)', Mech.Vehicle.Get('NPC1').parts.engine == 'C')

H.ownVehicle('OWNED1', 'C2')
H.mechdb.OWNED1 = json.encode({ parts = { brakes = 'B' }, stance = { height = -0.02 } })
check('an owned plate loads what was saved', Mech.Vehicle.Get('OWNED1').parts.brakes == 'B' and Mech.Vehicle.Owned('owned1'))
Mech.Vehicle.Save('OWNED1', { service = { oil = 80 } })
local saved = json.decode(H.mechdb.OWNED1)
check('Save merges one key per module and writes owned vehicles', saved.service.oil == 80 and saved.parts.brakes == 'B' and saved.stance.height == -0.02)
Mech.Vehicle.Save('OWNED1', { stance = false, [1] = 'x' })
saved = json.decode(H.mechdb.OWNED1)
check('false removes a key; non-string keys are ignored', saved.stance == nil and saved[1] == nil and saved.parts.brakes == 'B')
local heard
AddEventHandler('vanta-mechanicjob:server:VehicleSaved', function(plate, patch) heard = { plate, patch } end)
Mech.Vehicle.Save('OWNED1', { parts = { brakes = 'A' } })
check('other server code hears about saves', heard and heard[1] == 'OWNED1' and heard[2].parts.brakes == 'A')
H.ownVehicle('NPC1', 'C5') -- bought after the first look
Mech.Vehicle.Save('NPC1', { parts = { engine = 'B' } })
check('a plate bought since is saved from then on', H.mechdb.NPC1 and json.decode(H.mechdb.NPC1).parts.engine == 'B')

-- Mech.Vehicle is still the vehicle finder too
H.vehicle(50, 'OWNED1', vector3(2, 0, 0), { owner = 2 })
local veh, plate = Mech.Vehicle(1, 50, Config.WorkDistance)
check('Mech.Vehicle(src, netId, dist) still finds vehicles', veh == 50 and plate == 'OWNED1')
check('so does Mech.FindVehicle', Mech.FindVehicle(1, 50, Config.WorkDistance) == 50 and Mech.FindVehicle(1, 50, 0.5) == nil)

-- ── exports and shared helpers ──
check('read-only exports', _G.export_GetSkill(1).level == 3 and _G.export_GetVehicleData('OWNED1').parts.brakes == 'A')
check('item helpers are shared with the modules', type(Mech.HasItems) == 'function' and type(Mech.TakeItems) == 'function')
check('modules can add jobs', type(Mech.Actions) == 'table' and Mech.Actions.tier ~= nil)

-- ── module layout ──
local function exists(path) local f = io.open(path, 'rb') if f then f:close() return true end return false end
check('modules list their pages in Config.UiModules', #Config.UiModules >= 1)
for _, name in ipairs(Config.UiModules) do
    check('page module ' .. name .. ' has a safe name', type(name) == 'string' and name:match('^[a-z0-9_-]+$') ~= nil)
    check('html/modules/' .. name .. '.js exists', exists('html/modules/' .. name .. '.js'))
end
local f = assert(io.open('fxmanifest.lua', 'rb'))
local manifest = f:read('a')
f:close()
for _, glob in ipairs({ "'config/modules/*.lua'", "'client/modules/*.lua'", "'server/modules/*.lua'", "'html/**'", "'server/api.lua'" }) do
    check('fxmanifest loads ' .. glob, manifest:find(glob, 1, true) ~= nil)
end
local idx = assert(io.open('html/index.html', 'rb')):read('a')
check('index.html doesn\'t list module scripts one by one', not idx:find('modules/'))

H.checkLangKeys({ 'server/api.lua' })
H.done()

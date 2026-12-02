-- The shared server API the feature modules build on (see API.md):
--   Mech.Skill:   a mechanic's XP and level, per character (metadata 'mechskill').
--   Mech.Vehicle: a per-plate store for parts, tiers, service, stance... Each module keeps its own key
--                 (e.g. data.parts, data.service). Owned vehicles are saved in vanta_mech_vehicles.
-- Everything here runs on the server; clients can only read their own skill.

-- ── Skill ──────────────────────────────────────────────────────────────────

Mech.Skill = {}

local function xpOf(Player)
    local meta = Player and Player.PlayerData.metadata
    local xp = tonumber(meta and meta.mechskill)
    return xp and math.max(0, math.floor(xp)) or 0
end

--- The level `xp` reaches (1 to #Config.Skill.Levels).
function Mech.Skill.LevelFor(xp)
    local level = 1
    for i, need in ipairs(Config.Skill.Levels) do
        if xp >= need then level = i end
    end
    return level
end

--- { xp, level, max, next } for a player (next = the XP the next level needs, nil at the top), or nil.
function Mech.Skill.Get(src)
    local Player = Core.Functions.GetPlayer(src)
    if not Player then return nil end
    local xp = xpOf(Player)
    local level = Mech.Skill.LevelFor(xp)
    return { xp = xp, level = level, max = #Config.Skill.Levels, next = Config.Skill.Levels[level + 1] }
end

--- The player's level (0 if they aren't loaded).
function Mech.Skill.Level(src)
    local skill = Mech.Skill.Get(src)
    return skill and skill.level or 0
end

local function setXp(src, Player, xp, reason)
    local before = Mech.Skill.LevelFor(xpOf(Player))
    Player.Functions.SetMetaData('mechskill', xp)
    local level = Mech.Skill.LevelFor(xp)
    if level > before then Mech.Notify(src, 'skill.level_up', 'success', { level = level }) end
    TriggerEvent('vanta-mechanicjob:server:SkillChanged', src, xp, level, reason)
    return xp, level, level > before
end

--- Adds XP (a whole number from 1 to Config.Skill.MaxPerAction; more is capped). Only server code calls
--- this, for work the server saw finished. Returns the new xp, level and whether the level went up.
function Mech.Skill.AddXP(src, amount, reason)
    local Player = Core.Functions.GetPlayer(src)
    amount = tonumber(amount)
    if not Player or not amount or amount ~= amount or amount < 1 then return nil end
    amount = math.min(math.floor(amount), Config.Skill.MaxPerAction)
    return setXp(src, Player, xpOf(Player) + amount, reason)
end

--- Sets a player's XP outright (the admin command).
function Mech.Skill.Set(src, xp, reason)
    local Player = Core.Functions.GetPlayer(src)
    xp = tonumber(xp)
    if not Player or not xp or xp ~= xp or xp < 0 or xp > 1e9 then return nil end
    return setXp(src, Player, math.floor(xp), reason or 'admin')
end

-- A player reads their own skill (for the pages); nobody else's.
Core.Functions.CreateCallback('vanta-mechanicjob:server:GetSkill', function(source, cb)
    cb(Mech.Skill.Get(source))
end)

Core.Commands.Add('mechskill', Lang:t('commands.mechskill'), {}, false, function(source)
    local skill = Mech.Skill.Get(source)
    if skill then Mech.Notify(source, 'skill.status', 'primary', { level = skill.level, xp = skill.xp }) end
end)

Core.Commands.Add('setmechxp', Lang:t('commands.setmechxp'), {
    { name = 'id', help = Lang:t('commands.player_id') }, { name = 'xp', help = 'XP' },
}, true, function(source, args)
    local target = tonumber(args[1])
    if not target or not Mech.Skill.Set(target, args[2], 'admin') then return Mech.Notify(source, 'error.no_player', 'error') end
    Mech.Notify(source, 'skill.set', 'success', { level = Mech.Skill.Level(target) })
end, 'admin')

-- ── Per-plate vehicle store ────────────────────────────────────────────────

local store = {} -- [plate] = { data = {}, owned = bool }

local function copy(v)
    if type(v) ~= 'table' then return v end
    local c = {}
    for k, x in pairs(v) do c[k] = copy(x) end
    return c
end

local function query(kind, sql, params)
    local ok, result = pcall(MySQL[kind].await, sql, params)
    if ok then return result end
end

local function isOwned(plate)
    return query('scalar', 'SELECT 1 FROM player_vehicles WHERE plate = ? LIMIT 1', { plate }) ~= nil
end

local function entry(plate)
    local e = store[plate]
    if e then return e end
    e = { data = {}, owned = isOwned(plate) }
    if e.owned then
        local raw = query('scalar', 'SELECT data FROM vanta_mech_vehicles WHERE plate = ? LIMIT 1', { plate })
        local ok, saved = pcall(json.decode, raw or '')
        if ok and type(saved) == 'table' then e.data = saved end
    end
    store[plate] = e
    return e
end

--- A copy of everything the modules saved for this plate ({} if nothing). Change it with Save.
function Mech.Vehicle.Get(plate)
    plate = Mech.Plate(plate)
    if not plate then return nil end
    return copy(entry(plate).data)
end

--- Merges `patch` into the plate's data, one key per module (data.parts, data.service, ...); a key
--- set to false is removed. Saved to the database for player-owned vehicles, kept in memory for others.
function Mech.Vehicle.Save(plate, patch)
    plate = Mech.Plate(plate)
    if not plate or type(patch) ~= 'table' then return false end
    local e = entry(plate)
    for key, value in pairs(patch) do
        if type(key) == 'string' then
            if value == false then e.data[key] = nil else e.data[key] = copy(value) end
        end
    end
    if not e.owned then e.owned = isOwned(plate) end -- bought since we first looked
    if e.owned then
        MySQL.insert('INSERT INTO vanta_mech_vehicles (plate, data) VALUES (?, ?) ON DUPLICATE KEY UPDATE data = VALUES(data)',
            { plate, json.encode(e.data) })
    end
    TriggerEvent('vanta-mechanicjob:server:VehicleSaved', plate, copy(patch))
    return true
end

--- Is this plate a player-owned vehicle (in player_vehicles)?
function Mech.Vehicle.Owned(plate)
    plate = Mech.Plate(plate)
    return plate ~= nil and entry(plate).owned
end

CreateThread(function()
    local ok, err = exports['vanta-core']:ExecuteSqlFile(GetCurrentResourceName(), 'schema.sql')
    if not ok then print(('^1vanta-mechanicjob: database setup failed: %s^0'):format(tostring(err))) end
end)

-- ── Exports (read only) ────────────────────────────────────────────────────

exports('GetSkill', function(src) return Mech.Skill.Get(tonumber(src)) end)
exports('GetVehicleData', function(plate) return Mech.Vehicle.Get(plate) end)

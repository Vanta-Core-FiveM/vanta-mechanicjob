# vanta-mechanicjob: module layout and shared API

Feature modules (tiered parts, service, workshop, crafting, customs...) live in their own files and build
on a small shared API. Everything that matters is decided on the server; clients only ask.

## Module layout

A feature called `<name>` adds only its own files:

| File | Loaded | What goes there |
| --- | --- | --- |
| `config/modules/<name>.lua` | shared, after `config/config.lua` and `const.lua` | its `Config.*`, its page name in `Config.UiModules`, its text (`Lang:extend`), its billing prices |
| `server/modules/<name>.lua` | server, after `server/main.lua`, `api.lua`, `status.lua`, `work.lua` | jobs (`Mech.Actions.<kind>`), callbacks, usable items, commands |
| `client/modules/<name>.lua` | client, after the core client files | item events, `Work()` calls, page callbacks |
| `html/modules/<name>.js` (+ `<name>.css`) | the page loads it when the client says so | its page, registered with `Mech.register` |
| `tools/test_<name>.lua` | `sh tools/run_tests.sh` runs every `tools/test_*.lua` | its tests, using `tools/harness.lua` |

fxmanifest loads the folders with globs (`config/modules/*.lua`, `client/modules/*.lua`,
`server/modules/*.lua`, `files { 'html/**' }`), so nothing shared needs editing. Modules load in
alphabetical order and must not depend on each other's load order.

### Config (`config/modules/<name>.lua`)

```lua
Config.UiModules[#Config.UiModules + 1] = 'service'      -- only if it has a page
Config.Service = { ... }
Config.Billing.Prices.service_oil = 150                     -- if finish returns 'service_oil'
Lang:extend({ service = { title = 'Service' }, work = { service_oil = 'Oil change' } })
```

Text keys go under the module's name (`service.*`), plus `work.<billKind>` for invoice lines.
`Lang:extend` works in every locale (missing translations fall back to English).

### Server jobs (`Mech.Actions`)

Timed work uses the same two steps as every other job: the client calls `Work(kind, vehicle, data, opts)`,
the server runs `Mech.Start` (checks job and duty, rate limit, vehicle within `Config.WorkDistance`, then
the action's `check`, then the items), the client shows the progress bar for the duration the server
picked, and `Mech.Finish` (time passed, same vehicle still close, job still OK, items taken) runs the
action's `finish`.

```lua
Mech.Actions.oil = {
    job = Config.RequireJob,               -- true: on-duty mechanic only; false: anyone
    check = function(src, veh, plate, data) -- data comes from the client: validate every field
        if bad then return nil, 'service.no_oil', { subs } end -- nil = refused (text key + substitutions)
        return { items = { engine_oil = 1 }, duration = 8000, anything = 'kept for finish' }
    end,
    start = function(src, veh, job) end,   -- optional (e.g. freeze the car)
    stop = function(src, veh, job) end,    -- optional: runs on finish, cancel or leaving
    finish = function(src, veh, plate, job)
        Mech.Apply(src, veh, { props = { ... } })
        return 'service_oil'               -- optional: bill as this Config.Billing.Prices key (default: the kind)
    end,
}
```

### Client

Core client helpers (global): `Work(kind, vehicle, data, opts, onDone)`, `ClosestVehicle(maxDist)`,
`GetClosestWheel(vehicle)`, `IsNearBone(vehicle, bone)`, `ToggleHood(vehicle)`, `Anims`, `IsMechanic()`,
`HasShop(shop)`, `OpenMenu(title, items, onSelect, onClose)`, `OpenForm(title, fields, onSubmit, onClose)`,
`Util.Notify`, `Util.Progress`, `Util.LoadModel`, `Util.LoadAnimDict`, `Util.ClosestPlayer`.
The server's changes reach the vehicle through the `vanta-mechanicjob:client:Apply` event (owner client).

Pages:

```lua
Util.OpenModule('service', data, onClose) -- shows it with the mouse; onClose runs on X / Escape
Util.CloseModule('service')               -- hides it and drops the mouse
Util.ModuleUi('service', 'update', data)  -- any other message, to the page's onMessage
RegisterNUICallback('service:confirm', function(data, cb) cb('ok') ... end) -- name callbacks '<module>:<action>'
```

### Page (`html/modules/<name>.js`)

```js
(() => {
    const { esc, post, head, $ } = window.Mech;   // shared helpers (esc = escape any text from players)
    window.Mech.css('service');                   // loads html/modules/service.css
    window.Mech.register('service', {
        open(data, el) { el.innerHTML = `<div class="v-panel mech-card">${head(data.title)}...</div>`; },
        close(el) { el.innerHTML = ''; },
        onMessage({ kind, data }, el) {},
        preview: () => ({ title: 'Sample' }),     // browser preview: index.html?mod=service
    });
})();
```

`el` is the module's own container (`#mod-<name>`, hidden while closed). `post('service:confirm', data)`
calls the client; `Mech.close('service')` asks the client to close it. Escape closes open modules. The
Vanta components (`vanta.css`) and the shared classes in `mechanic.css` (`mech-card`, `mech-head`,
`mech-list`, `mech-item`...) are available. In a normal browser, `index.html?mod=<name>` loads the module
and opens its `preview()` data.

## Shared server API

### Skill (`server/api.lua`)

Per character XP, saved in the `mechskill` metadata. Levels: `Config.Skill.Levels` (XP each level needs).

```lua
Mech.Skill.Get(src)                  -- { xp, level, max, next } or nil (next: XP the next level needs; nil at the top)
Mech.Skill.Level(src)                -- level (1..max), 0 if not loaded
Mech.Skill.AddXP(src, amount, reason) -- whole XP, 1..Config.Skill.MaxPerAction (capped); returns xp, level, leveledUp (or nil)
Mech.Skill.Set(src, xp, reason)      -- outright (admin)
Mech.Skill.LevelFor(xp)              -- the level an XP total reaches
```

Server event `vanta-mechanicjob:server:SkillChanged (src, xp, level, reason)`. Client callback
`vanta-mechanicjob:server:GetSkill` returns the caller's own skill. Commands: `/mechskill`, `/setmechxp id xp` (admin).

### Per-plate vehicle store

```lua
Mech.Vehicle.Get(plate)         -- a copy of the plate's data ({} if none); nil for a bad plate
Mech.Vehicle.Save(plate, patch) -- merges patch's keys (one per module); a key set to false is removed
Mech.Vehicle.Owned(plate)       -- is it in player_vehicles
```

Player-owned vehicles are saved in `vanta_mech_vehicles` (plate, JSON data; `schema.sql`, created on start
through vanta-core's `ExecuteSqlFile`); other vehicles are kept in memory. Each module keeps one key:
`parts` (tiered parts: `{ engine = 'A', turbo = 'C' }`), and by convention `service`, `workshop`,
`crafting`, `customs`, `stance`. Get returns a copy: change it and Save the key back. Server event
`vanta-mechanicjob:server:VehicleSaved (plate, patch)`.

`Mech.Vehicle(src, netId, maxDist)` is still the vehicle finder (same as `Mech.FindVehicle`).

### Existing helpers

| Helper | |
| --- | --- |
| `Mech.MechanicJob(src, needDuty)` | the job (and Player) if a mechanic (job type `mechanic` or a shop job) |
| `Mech.JobOk(src, needsJob)` | on-duty mechanic when `needsJob`, else any loaded player |
| `Mech.ShopAccess(src, shop)` | may use that shop's stash/garage/booth |
| `Mech.FindVehicle(src, netId, maxDist)` | vehicle entity and plate, if it exists and is that close |
| `Mech.Ignored(veh)` | boats, aircraft, bicycles... |
| `Mech.Coords(src)`, `Mech.Dist(a, b)`, `Mech.Plate(text)` | position, distance, normalised plate |
| `Mech.RateLimit(src, kind, ms)` | false if done less than ms ago |
| `Mech.HasItems(src, { item = n })`, `Mech.TakeItems(src, list, reason)` | inventory checks / removal |
| `Mech.Inventory()`, `Mech.ItemBox(src, item, 'add'/'remove')` | vanta-inventory |
| `Mech.Apply(src, veh, { props, toggles, repair, finish })` | send a change to the vehicle's owner client |
| `Mech.SaveProps(plate, patch)` | merge into `player_vehicles.mods` (owned vehicles) |
| `Mech.Notify(src, key, kind, subs)` | translated notification |
| `Mech.AddWork(src, kind)`, `Mech.OpenWork(src)`, `Mech.Bill(src, target)` | billing (`Config.Billing.Prices`) |
| `Mech.Status(plate)`, `Mech.SetPart(plate, part, value)`, `Mech.AddDistance(src, plate, m)` | wear and server-measured distance |
| `Mech.Start`, `Mech.Finish`, `Mech.Cancel`, `Mech.Actions` | the job runner |

Exports for other resources (read only): `GetSkill(src)`, `GetVehicleData(plate)`, plus `GetVehicleStatus`,
`GetDrivingDistance`, `IsTuned`.

## Tests

```lua
local H = dofile('tools/harness.lua')
H.loadServer({ 'config/modules/service.lua' }, { 'server/modules/service.lua' })
H.join(1, vector3(0, 0, 0), H.mechanic())     -- players; H.vehicle(id, plate, pos, { owner = 2 }); H.ownVehicle(plate)
H.items[1].engine_oil = 1
H.check('refused without skill', H.start(1, 'oil', 50, {}) == nil)
H.finish(1, 'oil')                            -- H.advance(ms), H.from(src, event, ...), H.call(callback, src, ...)
H.checkLangKeys({ 'server/modules/service.lua', 'client/modules/service.lua' })
H.done()
```

`sh tools/run_tests.sh` runs every test, compiles every Lua file and `node --check`s every page script.

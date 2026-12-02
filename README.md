# vanta-mechanicjob

The mechanic job for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core). Forked from qb-mechanicjob.

- **Shops:** LS Customs (city, Harmony, airport), Benny's and Beeker's, each with a blip, duty point, stash,
  paint booth and (except Benny's) a garage of shop vehicles (flatbed, tow truck, van, car). Uses vanta-target,
  or `[E]` prompts with `setr UseTarget false`.
- **Repair kits:** `repairkit` (engine and body +250), `advancedrepairkit` (full repair), `tirerepairkit` (the
  wheel you stand at) and `cleaningkit`. Anyone can use them (`Config.RepairKitsNeedJob`).
- **Wear:** the server measures how far each vehicle is driven and wears its parts (radiator, axle, brakes,
  clutch, fuel) and engine. Worn parts misbehave while driving. Wear and distance are saved per plate.
- **Toolbox** (`veh_toolbox`): engine, body and tank health, distance driven and every part's wear; repair
  a part with the materials in `Config.WearableParts` (steel, aluminium, copper, plastic).
- **Performance parts:** `veh_engine`, `veh_brakes`, `veh_transmission`, `veh_suspension`, `veh_armor`
  (pick the level) and `veh_turbo`.
- **Tiered parts:** `veh_<engine|brakes|transmission|suspension|turbo>_<c|b|a|s>`. Each tier needs a
  mechanic skill level (C 1, B 2, A 3, S 4), installs the matching mod level and is saved per plate. An
  install page shows the car's tiers and your skill.
- **Mechanic skill:** XP per character for finished work (`/mechskill` shows it, `/setmechxp` for admins).
- **Cosmetic kits:** `veh_interior`, `veh_exterior`, `veh_wheels` (rims and tyre smoke), `veh_neons`,
  `veh_xenons`, `veh_tint`, `veh_plates`. A kit opens its menu for that vehicle for 5 minutes.
- **Paint booth:** preset paints (primary, secondary, pearlescent, wheels) or a custom colour with a
  metallic, matte or chrome finish. Ships the gen9 paint colours.
- **Nitrous** (`nitrous`): fills the bottle; hold the boost key (control 155, as in qb-mechanicjob) while driving.
- **Tuner chip** (`tunerlaptop`): edit the handling of the vehicle you're driving.
- **Billing:** every finished job is priced from `Config.Billing.Prices`; "Bill customer" in the toolbox (or
  `/mechbill [id]`) sends the person next to you one vanta-banking invoice for your open work. The money goes to
  the shop's job account.
- Menus, forms and the tuner are a Vanta UI page; no qb-menu, qb-input, PolyZone or progressbar needed.

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core) and [oxmysql](https://github.com/overextended/oxmysql)
- [vanta-inventory](https://github.com/Vanta-Core-FiveM/vanta-inventory) (items and stashes)
- [vanta-banking](https://github.com/Vanta-Core-FiveM/vanta-banking), for billing
- [vanta-vehiclekeys](https://github.com/Vanta-Core-FiveM/vanta-vehiclekeys), for shop vehicle keys
- Optional: [vanta-target](https://github.com/Vanta-Core-FiveM/vanta-target), a fuel resource (`Config.FuelResource`)

The shop jobs (`mechanic`, `mechanic2`, `mechanic3`, `bennys`, `beeker`) and the original items are already
in vanta-core. The newer items (tiered parts, service parts, tools, materials) are in `items/items.lua`
(vanta-core's format) with their icons in `items/images`: add them to `vanta-core/shared/items.lua` and
`vanta-inventory/html/images`. Wear is saved in the `status` and `drivingdistance` columns of
`player_vehicles` (the standard QBCore table); tiers and other per-plate state in `vanta_mech_vehicles`,
which is created on start (`schema.sql`).

## Installation

Put this folder in your `resources` directory and add, after `vanta-core`:

```cfg
ensure vanta-mechanicjob
```

It also answers to the `qb-mechanicjob` name. Settings are in `config/config.lua`; lists (paints, mod
categories, colours) are in `config/const.lua`.

### For other resources

```lua
exports['vanta-mechanicjob']:GetVehicleStatus(plate)   -- { radiator = 0-100, axle = ..., ... }
exports['vanta-mechanicjob']:GetDrivingDistance(plate) -- meters
exports['vanta-mechanicjob']:IsTuned(plate)            -- has a tuner chip been used on it
exports['vanta-mechanicjob']:GetSkill(src)             -- { xp, level, max, next }
exports['vanta-mechanicjob']:GetVehicleData(plate)     -- per-plate state, e.g. { parts = { engine = 'A' } }
```

Features are modules (`config/`, `client/`, `server/`, `html/modules/`); [API.md](API.md) explains the
layout and the shared server API (skill, per-plate store, jobs) for writing one.

Police (or anyone) can check the vehicle next to them for a tuner chip with the client event
`vanta-mechanicjob:client:checkTune` (the old `qb-mechanicjob:client:checkTune` works too). HUDs get the
nitrous level from the client event `hud:client:UpdateNitrous(level, hasNitro)`.

## Security

The server decides every change to a vehicle. A client only asks:

- **Every job is timed by the server.** The client asks to start; the server checks the job and duty (when
  `Config.RequireJob`), that the player is next to the vehicle and carries what's needed, and what's being
  installed (a real level, a paint from the list, a part from the config). It picks the duration, and only when
  the client asks to finish after that time, still next to the same vehicle, does it take the items and send the
  change to the client that owns the vehicle.
- **Mods are saved by the server.** Upgrades, cosmetics and paint are merged into `player_vehicles.mods` from what
  the server checked; clients never send vehicle properties to save.
- **Wear is measured by the server** from the vehicle's own position (teleports and passengers don't count);
  the server rolls part wear and saves it. Clients don't report distance or wear.
- **Tiered parts:** the server checks the tier, the item and the mechanic's skill; the client can only
  report fewer mod levels than the tier's (never more). XP is given by the server for the finished install.
- **Nitrous:** the bottle is filled only by an install, and the server counts the boost time to empty it.
- **Paint booth:** an on-duty mechanic of that shop, with the vehicle in the booth; one paint job per car.
- **Stash and garage:** an on-duty employee of that shop, at the spot. Vehicles are spawned by the server with
  keys from the server; only shop vehicles can be parked back.
- **Billing:** prices come from the server config, for work the server saw finished; the customer must be next
  to you. Rate limits on starts, cosmetic changes, vehicles, boosts and bills.

### Changes from qb-mechanicjob

- **Item use was decided by the client:** `qb-mechanicjob:server:removeItem`
  removed whatever item and amount a client named, whenever it chose to send it (or kicked the player when
  that failed). Items are now only taken by the server at the end of a job it checked.
- **Free parts and upgrades:** every repair, upgrade, cosmetic and nitrous install happened on the client; the
  item was "removed" by a separate client event that could just not be sent. Cosmetic kits were removed when the
  menu opened, after which any number of changes were free.
- **Anyone could repair any vehicle's parts:** `qb-mechanicjob:server:repairVehicleComponent` set any plate's part
  to 100 with no job, item or distance check.
- **Anyone could write any wear to an owned vehicle** (`updateVehicleComponents`, owner or any mechanic, from
  anywhere) and **any driving distance** (`updateDrivingDistance`, no checks; it also added the whole session
  total again on every exit).
- **Mechanics could rewrite any owned vehicle's mods from anywhere:** `SaveVehicleProps` saved whatever props a
  client sent (the owner could also give their own car free upgrades this way).
- **Anyone could paint or freeze any vehicle on the server:** `sprayVehicle` / `sprayVehicleCustom` took any
  network id with no job, booth or distance check, froze it, and broadcast particles and colour changes to
  every player (each of whom then saved the car's props).
- **Free nitrous:** `syncNitrous` let a client set any plate's bottle to full; `syncNitrousFlames` broadcast to
  every player for any vehicle.
- **Shop vehicles:** spawned through vanta-core's client spawn callback, keys given by the client; "deposit"
  deleted whatever vehicle the mechanic sat in, including a customer's car. The stash ignored duty, and
  non-managed shops' stashes were open to everyone.
- Bugs fixed: the status and tune callbacks answered twice when there was no data; the tuner reset read the
  whole table instead of the plate's values and edited two vector fields as floats; the distance damage was
  applied every frame while in a band; Benny's garage pointed at 0,0,0 and spawned at LS Customs; the Dutch
  locale never loaded; part wear damage was rolled once at startup.
- Replaced qb-menu, qb-input, qb-target-only zones, the progress bar and the old tuner page with the Vanta UI
  and lib/zones.lua. New: billing by invoice, wear exports.

## Testing

```sh
sh tools/run_tests.sh   # LUA=/path/to/lua if it isn't on PATH
```

Runs every `tools/test_*.lua`, compiles every Lua file and `node --check`s every page script.
`test_api.lua` (47 checks) covers the skill and per-plate store, `test_parts.lua` (59) tiered parts,
`test_items.lua` (419) the item catalogue and its icons, and `test_server.lua` runs the core server code
against fake natives (233 checks: the removed qb events, job/duty/distance/item checks,
timing, walking off or swapping vehicles mid-job, kits, part repair and wear, server-measured distance and
teleports, cosmetic kits and their validation, the paint booth, nitrous accounting, the tuner, usable items,
the stash, shop vehicles, billing, /fix, exports and every text key).

## Credits

Based on qb-mechanicjob by Kakarot and the QBCore Framework team; their history is kept in this repository's git log.
Item icons in `items/images` are from the [RAINMAD image gallery](https://items.rainmad.com) (its site
states no licence; credit to RAINMAD).

## License

GPL-3.0, like qb-mechanicjob (see LICENSE).

## Service & breakdowns

Oil, spark plugs, battery, air filter, coolant and tyres wear as a car is driven. The wear comes from the
server's own distance tracking (the same samples as the part wear above), so a client can't report or reset
it. Each plate's state is kept in the per-plate store under `service` (saved for owned cars).

- **Servicing:** a mechanic replaces a part with its item (`engine_oil`, `spark_plugs`, `car_battery`,
  `air_filter`, `coolant`, `tyre_set`): use the item next to the car, or press Replace on the scanner page.
  Server-timed like every other job; the item is used up, the part goes back to 100%, the mechanic gets XP
  and it's added to their open work (`service_<part>` prices). Each part needs a skill level, and a part
  above `Config.Service.ReplaceAbove` can't be replaced yet. `Config.Service.Tool` can require a tool
  (e.g. `mech_toolkit`) that isn't used up.
- **OBD scanner:** `obd_scanner` shows the car's fault codes and the condition of every part (anyone with
  a scanner by default; `ScannerNeedsJob = true` for mechanics only).
- **Breakdowns,** rolled by the server every `RollEvery` meters: a weak battery dies (the car won't start
  until it's jump-started with `jumper_cables` or the battery is replaced), low coolant overheats the
  engine (it stalls and smokes until it cools down), worn tyres go flat, low oil puts the car in limp mode
  (capped speed and power) and worn plugs misfire. The driver's client enforces them.
- **Check-engine light:** every driven car gets statebags the HUD (or anything else) can read:
  `Entity(veh).state.checkEngine` (true while it has a fault), `.mechFaults` (the codes, e.g. `{ 'P0521' }`)
  and `.mechBreakdown` (`{ battery, overheat, limp, misfire }`). The server checks them every few seconds
  and puts back anything a client changed.
- Export `GetServiceState(plate)` → `{ parts, faults, breakdowns, checkEngine }`. `/fix` resets it too.

Security: no client event touches wear or breakdowns; the scanner, jobs and items check the job (where
configured), the items, the skill, the distance to the car and the timing on the server.
`tools/test_service.lua` (124 checks) covers wear, breakdowns, servicing, jump-starts, the scanner,
statebags (including a client clearing them), usable items, /fix and persistence.

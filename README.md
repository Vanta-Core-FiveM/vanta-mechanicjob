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

## Crafting, lifts, jacks and tools

Files: `config/modules/crafting.lua`, `server/modules/crafting.lua`, `client/modules/crafting.lua`,
`html/modules/crafting.js` / `.css`, `tools/test_crafting.lua`.

- **Parts bench** at each shop (`Config.ShopEquipment.<shop>.bench`). The page lists the recipes by tab
  (tiered parts, service parts, tools, materials) with what each needs, how long it takes at your level and
  how many to make (up to `Config.Crafting.MaxAmount`). The recipes are only on the server (top of
  `server/modules/crafting.lua`): the tiered parts are each part's materials times the tier's multiplier plus
  the tier's extras (circuit boards, carbon). Each tier unlocks at the same skill level as installing it
  (C 1, B 2, A 3, S 4), and every level above the recipe's crafts 15% faster (down to 40% of the time).
- **Crafting is timed by the server.** Start checks the shop (on-duty mechanic of that shop), that you're at
  the bench, the skill level, the `mech_toolkit` (not used up; the toolkit itself can be made without one)
  and the materials for the whole batch. Finish checks the time has passed, you're still at the bench, then
  takes the materials, gives the result (the materials come back if there's no room) and the XP.
- **Lifts** (`Config.ShopEquipment.<shop>.lifts`): a shop's mechanic at the controls raises or lowers it. The
  server finds the car on it (nobody in the driver's seat, not on a jack), freezes it and moves it up or down
  itself; the lift's state is in `GlobalState['mechLift:<shop>:<n>']` so every client sees the same thing
  (and draws `Config.Lift.Model` as the platform if you set one).
- **Car jack** (`car_jack`, usable by anyone): a timed `jack` job puts the jack under the closest wheel. The
  jack leaves your pockets while it's under the car and comes back to whoever lowers it (you, or an on-duty
  mechanic; also if the car is deleted). The jacked wheel is the vehicle's `mechJack` state bag: every client
  draws the jack, the car's owner tilts it. Lower it with the jack item, the target option on the car, or [E].
- **Engine hoist** at each shop (`Config.ShopEquipment.<shop>.hoist`, drawn as `prop_engine_hoist`): one
  job at a time per hoist.
- **Work that needs equipment** (`Config.WorkNeeds`): by default engine tiers need the hoist, transmission
  tiers and axle repairs the lift, brakes and suspension tiers a lift or a jack, and the tyre repair kit a
  lift or that wheel jacked. The check runs on the server when the job starts and again when it finishes
  (lower the lift mid-job and nothing is installed). Other modules' kinds can be added there.
- **Tool animations:** the overhead wrench under a lift, an impact gun on a jacked wheel, the hoist, the jack
  and welding at the bench, picked through `WorkAnimHooks` in `Work()`.

Shared change: `client/main.lua` gets `WorkAnimHooks = {}` and two lines in `Work()` so a module can swap in
a tool animation (`hook(kind, vehicle, data, opts)` returns an `Anims` key or nil). The equipment checks wrap
`Mech.Start` / `Mech.Finish` / `Mech.Cancel` from the module without editing `server/work.lua`; other
modules can ask `Mech.Equipment.OnLift(veh)`, `.Jacked(veh)`, `.Hoist(src, veh)`.

The bench, lift and hoist coordinates are starting points near each shop: check them on your map (an MLO may
already have a bench or a lift there; set `BenchModel = false`). Props used: `prop_tool_bench02`,
`prop_engine_hoist`, `prop_carjack`, `prop_tool_wrench`, `prop_tool_drill`, `prop_weld_torch` (a missing
model is skipped). No new items: it uses the tiered and service parts, the materials, `car_jack` and
`mech_toolkit` from `items/items.lua`.

`test_crafting.lua` (290 checks) covers the bench (who, where, skill, toolkit, materials, amounts, timing,
walking off, no room), the lifts (who, where, occupied, moving, synced state, lowering mid-job), the jack
(item, wheel, moving cars, taking and returning it, the right wheel) and the hoist (where, busy, other shops).

## Workshop, roadside calls and towing

Files: `config/modules/workshop.lua`, `server/modules/workshop.lua`, `client/modules/workshop.lua`,
`html/modules/workshop.js` / `.css`, `tools/test_workshop.lua`. Items: `mech_tablet`, `mech_toolkit`, `tow_rope`.

- **Calling a mechanic:** `/callmechanic [message]`, the client event `vanta-mechanicjob:client:CallMechanic`
  (asks for a message if none is given) or the server export `exports['vanta-mechanicjob']:CallMechanic(src, message)`
  (returns `ok, errorKey`). The server takes the caller's position itself, keeps one call per player, rate
  limits calls (`Calls.Cooldown`), caps the message and tells the on-duty mechanics. Unanswered calls expire.
- **Mechanic tablet** (`mech_tablet`, `/mechtablet` or the event `vanta-mechanicjob:client:OpenTablet`, on-duty
  mechanics only):
  - **Calls:** accept one (up to `Calls.AcceptedMax`) to get a blip with a GPS route to it; route again or close it.
  - **Work orders:** quote a customer standing close by (the server lists who is close) with lines from
    `Config.Workshop.Services` (and the billing jobs); the server prices it. The customer gets a quote card to
    accept or decline. The mechanic starts the job and, after `Orders.MinJobSeconds`, invoices it: a
    vanta-banking invoice from the shop's job account to the customer.
  - **Commission:** a share by job grade (`Commission.ByGrade`, default `Percent`) of each invoiced order, paid
    from the shop's account to the mechanic's bank **when the customer pays**. vanta-banking has no "invoice
    paid" event, so the server reads the invoice's status in `vbank_invoices` every `Commission.CheckSeconds`
    (and at once if vanta-banking fires the server event `vanta-banking:server:InvoicePaid`). Unpaid commission
    (mechanic offline, account empty) is retried. `Commission.On = 'invoice'` pays when the invoice is sent.
  - **Parts** (bosses and grade `Supplier.MinGrade`+, shop jobs only): order from `Supplier.Items` at the
    server's prices, paid from the shop's job account (vanta-banking `RemoveMoney`, never overdrawn) and put in
    the shop stash (`<shop>_stash`) after `Supplier.Delay` seconds; whatever doesn't fit is refunded. Orders are
    capped in size, rate limited and limited to `Supplier.MaxPending` deliveries per shop. Deliveries on the way
    are lost on a restart (the money was already taken: keep the delay short).
- **Roadside repair** (`/roadside`, or the event `vanta-mechanicjob:client:Roadside`): a timed job on a car
  within `Roadside.Radius` of a call you accepted, with a `mech_toolkit` (not used up). Raises engine and body
  health to `Roadside.Engine` / `Body`, gives XP and adds `roadside` to your open work.
- **Flatbed:** the target option on the flatbed, `/tow` or the event `vanta-mechanicjob:client:Tow` loads the
  closest car (or unloads the flatbed). Timed by the server, which checks: an on-duty mechanic, the flatbed is
  a shop vehicle from a shop garage, the car is close to it, nobody is in the car, the flatbed is empty and the
  car is broken (engine or body health), at a call you accepted, or on-duty police are close by (impounds).
  The attach is done by the car's owner client. Bills `tow`.
- **Tow rope** (`tow_rope`, anyone by default): use it in the driver's seat; the closest car behind you is tied
  on if it is broken or you have its keys, nobody is in it and it is close enough. Use it again to untie. The
  car follows through a physical attachment; players close by draw the rope.

Security: everything above is decided on the server. Calls take the position from the server; quotes and
parts orders are priced from the config (amounts and prices sent by the page are ignored); only the quoted
customer can accept; only the order's mechanic (same shop, on duty) can start, cancel or invoice it; invoices
need the job to have run; commission is paid once and only for paid invoices; parts need the grade and the
shop's money. `tools/test_workshop.lua` covers each of these and fails if any of the checks is removed.

### Hooks in other resources

- **vanta-radialmenu** (`config.lua`): add to the `citizen` items
  `{ id = 'callmechanic', title = 'Call Mechanic', icon = 'wrench', type = 'client', event = 'vanta-mechanicjob:client:CallMechanic' }`
  and to `Config.JobInteractions['mechanic']`
  `{ id = 'mechtablet', title = 'Mechanic Tablet', icon = 'tablet', type = 'client', event = 'vanta-mechanicjob:client:OpenTablet' }`,
  `{ id = 'mechtow', title = 'Flatbed', icon = 'truck-pickup', type = 'client', event = 'vanta-mechanicjob:client:Tow' }`,
  `{ id = 'roadside', title = 'Roadside Repair', icon = 'screwdriver-wrench', type = 'client', event = 'vanta-mechanicjob:client:Roadside' }`.
- **vanta-phone:** a server callback the phone page calls, e.g. in `server/calls.lua`:
  `Phone.Callback('callService', function(src, _, data) if data.service == 'mechanic' and GetResourceState('vanta-mechanicjob') == 'started' then return exports['vanta-mechanicjob']:CallMechanic(src, data.message) end return false end)`,
  plus a "Mechanic" entry in the phone's dialer/services list that calls it with a message.
- **vanta-banking (optional):** in `Ops.PayInvoice` after the invoice is marked paid,
  `TriggerEvent('vanta-banking:server:InvoicePaid', inv.id)` pays commission at once instead of within a minute.

## Customs, dyno and stance (module `customs`)

Files: `config/modules/customs.lua`, `server/modules/customs.lua`, `client/modules/customs.lua`,
`html/modules/customs.js` / `.css`, `tools/test_customs.lua`.

- **Customs menu.** Drive into a shop's customs spot (`Config.Customs.Shops[shop].menu`) and press [E] in the
  driver's seat. An LS Customs-style browser (exterior and interior parts, wheels and tyre smoke, paint, neons,
  xenons, tint, plates) previews every pick on your car locally and shows a running total; closing it puts the
  car back. "Get quote" asks the server, which checks every option against the same lists as the cosmetic kits
  and the paint booth (`Mech.Cosmetic`, `Mech.PaintJob`), against the car's mod counts (reported when the menu
  opens, capped and pinned for the session) and prices it from `Config.Customs.Prices`. The customer accepts
  that exact total and picks how to pay: from the bank when it's installed, or a vanta-banking invoice. Only the
  owner can order for a player-owned car.
- **Installing.** An on-duty mechanic of that shop walks up to the car at the spot and presses [E]: the order
  page shows the lines and total, Install runs a timed job (`Mech.Actions.customs`). At the end the server
  charges the customer (bank money goes into the shop's account), sends the mods to the vehicle's owner client
  and saves them to `player_vehicles.mods`. The mechanic gets XP (not for their own car); the order is paid, so
  it isn't added to their open work.
- **Dyno.** Press [E] at a shop's dyno spot from a standing start. The server times the run
  (`Config.Customs.Dyno.Duration`) and samples the car's own velocity; the client measures 0-100 km/h and top
  speed every frame. A result only counts if it matches what the server saw, is within the model's limit
  (`Dyno.Limits`, `Dyno.MaxSpeed`, `Dyno.MinAccel`) and nothing teleported. Results are saved per plate
  (`customs.dyno = { last, before }`): after an upgrade (a customs order or a tiered part) the next run moves
  the previous result to "before", so the menu shows before and after.
- **Stance** (`stance_kit` + on-duty mechanic): ride height, camber front/rear and track width front/rear with
  sliders and a live preview. The server checks each value against `Config.Customs.Stance.Limits`, saves it per
  plate (`stance`) and puts it on the vehicle's `mechStance` state bag; every client draws it on stanced cars
  nearby, and a car that spawns again (garage, restart) gets its saved stance back. The kit is a tool (kept,
  `ConsumeKit = false`); an adjustment is billed as `Config.Billing.Prices.stance`.

Security: clients only send which option they picked; prices, totals, counts, payment and timing are the
server's. Tested in `tools/test_customs.lua` (156 checks): who may open, quote, accept and install; options
outside the lists or the car's counts; duplicate slots; the exact total; payment by bank and invoice (and a
customer who can't pay); expired and reused orders; dyno timing, speed and acceleration cross-checks, model
limits, teleports and cooldowns; stance limits, the kit, saving, state bags and respawned cars.

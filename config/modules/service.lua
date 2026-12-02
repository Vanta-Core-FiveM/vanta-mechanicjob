-- Service & breakdowns: oil, plugs, battery, air filter, coolant and tyres wear as the car is driven (the
-- server's own distance tracking), a mechanic replaces them with the service items, the OBD scanner reads
-- the fault codes, and worn cars break down (dead battery, overheating, a flat, limp mode). The server
-- decides all of it; the car's check-engine light and faults are published as vehicle statebags for the HUD.

Config.UiModules[#Config.UiModules + 1] = 'service'

Config.Service = {
    Enabled = true,

    -- Each part: item (what replacing it takes), life (meters from 100% to 0%), level (mechanic skill
    -- needed), xp (what a replacement gives), time (ms), code (the OBD code when it's worn), at ('engine':
    -- under the hood, 'wheel': next to a wheel).
    Parts = {
        oil = { item = 'engine_oil', life = 30000, level = 1, xp = 8, time = 8000, code = 'P0521', at = 'engine' },
        plugs = { item = 'spark_plugs', life = 60000, level = 2, xp = 12, time = 10000, code = 'P0300', at = 'engine' },
        battery = { item = 'car_battery', life = 80000, level = 1, xp = 8, time = 8000, code = 'P0562', at = 'engine' },
        air = { item = 'air_filter', life = 40000, level = 1, xp = 5, time = 6000, code = 'P0101', at = 'engine' },
        coolant = { item = 'coolant', life = 50000, level = 1, xp = 6, time = 7000, code = 'P2560', at = 'engine' },
        tyres = { item = 'tyre_set', life = 40000, level = 2, xp = 12, time = 14000, code = 'C0750', at = 'wheel' },
    },
    Order = { 'oil', 'plugs', 'battery', 'air', 'coolant', 'tyres' }, -- how the scanner lists them

    FaultBelow = 25,      -- a part at or below this % sets its fault code (and the check-engine light)
    WarnBelow = 50,       -- the scanner shows it as worn
    ReplaceAbove = 90,    -- a part above this % can't be replaced yet (no free XP for swapping good parts)
    DirtyAirFactor = 1.5, -- oil and plugs wear this much faster while the air filter is at a fault
    Tool = false,         -- an item every service job needs in the mechanic's pockets (not used up), e.g. 'mech_toolkit'

    -- Breakdowns, rolled by the server once every RollEvery meters driven
    RollEvery = 250,
    Battery = { below = 15, chance = 0.05, code = 'B1318' }, -- dead: the car won't start (at 0% it always dies)
    Overheat = { below = 15, chance = 0.08, cooldown = 45, engine = 350.0, code = 'P0217' }, -- cooldown: seconds the engine stays off; engine: health it drops to (smoke)
    Flat = { below = 20, chance = 0.06, gap = 1500, wheels = { 0, 1, 4, 5 } }, -- gap: meters before another flat
    Limp = { below = 10, speed = 15.0, torque = 0.5, code = 'P0524' }, -- low oil: top speed (m/s) and power
    Misfire = { torque = 0.85 },                                        -- worn plugs (at a fault)

    JumpNeedsJob = false,  -- anyone with jumper cables can jump-start a dead battery (true: on-duty mechanics only)
    JumpTime = 8000,
    JumpCharge = 20,       -- the battery is at least this % after a jump (it still needs replacing soon)
    JumpXp = 3,            -- for mechanics
    ScannerNeedsJob = false, -- anyone with an OBD scanner can read a car's codes (true: on-duty mechanics only)

    ScanInterval = 3000,   -- ms between the server's checks of every driven car (statebags, cooldowns)
    SaveEvery = 2000,      -- meters of wear kept in memory before it's written (also every minute and on stop)
}

Config.Billing.Prices.service_oil = 150
Config.Billing.Prices.service_plugs = 200
Config.Billing.Prices.service_battery = 350
Config.Billing.Prices.service_air = 100
Config.Billing.Prices.service_coolant = 120
Config.Billing.Prices.service_tyres = 600
Config.Billing.Prices.service_jump = 100

Lang:extend({
    service = {
        title = 'OBD-II scanner',
        scanning = 'Reading fault codes',
        odometer = 'Odometer',
        km = '%{km} km',
        parts = 'Condition',
        faults = 'Fault codes',
        no_faults = 'No fault codes stored',
        check_engine = 'Check engine',
        all_good = 'All systems OK',
        replace = 'Replace',
        good = 'Good',
        worn = 'Worn',
        bad = 'Replace now',
        part_oil = 'Engine oil',
        part_plugs = 'Spark plugs',
        part_battery = 'Battery',
        part_air = 'Air filter',
        part_coolant = 'Coolant',
        part_tyres = 'Tyres',
        code_P0521 = 'Engine oil pressure range/performance',
        code_P0300 = 'Random/multiple cylinder misfire detected',
        code_P0562 = 'System voltage low',
        code_P0101 = 'Mass air flow circuit range/performance',
        code_P2560 = 'Engine coolant level low',
        code_C0750 = 'Tyre pressure monitor: tread worn',
        code_B1318 = 'Battery voltage low: battery dead',
        code_P0217 = 'Engine overheat condition',
        code_P0524 = 'Engine oil pressure too low: limp mode',
        down_battery = 'The battery is dead: the car won\'t start',
        down_overheat = 'The engine is overheating',
        down_flat = 'You got a flat tyre',
        down_limp = 'Low oil pressure: the engine is in limp mode',
        down_misfire = 'The engine is misfiring',
        servicing = 'Replacing the %{part}',
        replaced = '%{part} replaced',
        not_needed = 'The %{part} doesn\'t need replacing yet',
        need_tool = 'You need a %{tool}',
        jumping = 'Jump-starting the battery',
        jumped = 'The battery has some charge again: replace it soon',
        battery_ok = 'The battery isn\'t dead',
        no_cables = 'You need jumper cables',
        no_scanner = 'You need an OBD scanner',
        get_out = 'Get out of the vehicle first',
    },
    work = {
        service_oil = 'Oil change',
        service_plugs = 'Spark plugs',
        service_battery = 'Battery',
        service_air = 'Air filter',
        service_coolant = 'Coolant',
        service_tyres = 'Tyres',
        service_jump = 'Jump-start',
    },
})

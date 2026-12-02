-- Every item the advanced mechanic job uses that vanta-core doesn't already have, in vanta-core's
-- shared items format. The lines inside the table go into vanta-core/shared/items.lua (Shared.Items);
-- the images in items/images go into vanta-inventory/html/images. Icons: RAINMAD (items.rainmad.com).
-- Existing vanta-core items this job also uses: veh_* (level kits), veh_toolbox, repairkit,
-- advancedrepairkit, tirerepairkit, cleaningkit, nitrous, tunerlaptop, steel, aluminum, copper, plastic,
-- rubber, iron, glass, metalscrap, electronickit, screwdriverset.
-- tools/test_items.lua checks this file (names, fields, an image for every item).
return {
    -- ── Tiered performance parts (C < B < A < S): higher tiers need a higher mechanic skill ──
    veh_engine_c                 = { name = 'veh_engine_c', label = 'Engine (C)', weight = 5000, type = 'item', image = 'veh_engine_c.png', unique = false, useable = true, shouldClose = true, description = 'Street engine upgrade, tier C' },
    veh_engine_b                 = { name = 'veh_engine_b', label = 'Engine (B)', weight = 5000, type = 'item', image = 'veh_engine_b.png', unique = false, useable = true, shouldClose = true, description = 'Sport engine upgrade, tier B' },
    veh_engine_a                 = { name = 'veh_engine_a', label = 'Engine (A)', weight = 5000, type = 'item', image = 'veh_engine_a.png', unique = false, useable = true, shouldClose = true, description = 'Race engine upgrade, tier A' },
    veh_engine_s                 = { name = 'veh_engine_s', label = 'Engine (S)', weight = 5000, type = 'item', image = 'veh_engine_s.png', unique = false, useable = true, shouldClose = true, description = 'Competition engine upgrade, tier S' },
    veh_brakes_c                 = { name = 'veh_brakes_c', label = 'Brakes (C)', weight = 2500, type = 'item', image = 'veh_brakes_c.png', unique = false, useable = true, shouldClose = true, description = 'Street brake upgrade, tier C' },
    veh_brakes_b                 = { name = 'veh_brakes_b', label = 'Brakes (B)', weight = 2500, type = 'item', image = 'veh_brakes_b.png', unique = false, useable = true, shouldClose = true, description = 'Sport brake upgrade, tier B' },
    veh_brakes_a                 = { name = 'veh_brakes_a', label = 'Brakes (A)', weight = 2500, type = 'item', image = 'veh_brakes_a.png', unique = false, useable = true, shouldClose = true, description = 'Race brake upgrade, tier A' },
    veh_brakes_s                 = { name = 'veh_brakes_s', label = 'Brakes (S)', weight = 2500, type = 'item', image = 'veh_brakes_s.png', unique = false, useable = true, shouldClose = true, description = 'Competition brake upgrade, tier S' },
    veh_transmission_c           = { name = 'veh_transmission_c', label = 'Transmission (C)', weight = 4000, type = 'item', image = 'veh_transmission_c.png', unique = false, useable = true, shouldClose = true, description = 'Street transmission upgrade, tier C' },
    veh_transmission_b           = { name = 'veh_transmission_b', label = 'Transmission (B)', weight = 4000, type = 'item', image = 'veh_transmission_b.png', unique = false, useable = true, shouldClose = true, description = 'Sport transmission upgrade, tier B' },
    veh_transmission_a           = { name = 'veh_transmission_a', label = 'Transmission (A)', weight = 4000, type = 'item', image = 'veh_transmission_a.png', unique = false, useable = true, shouldClose = true, description = 'Race transmission upgrade, tier A' },
    veh_transmission_s           = { name = 'veh_transmission_s', label = 'Transmission (S)', weight = 4000, type = 'item', image = 'veh_transmission_s.png', unique = false, useable = true, shouldClose = true, description = 'Competition transmission upgrade, tier S' },
    veh_suspension_c             = { name = 'veh_suspension_c', label = 'Coilovers (C)', weight = 3000, type = 'item', image = 'veh_suspension_c.png', unique = false, useable = true, shouldClose = true, description = 'Street suspension upgrade, tier C' },
    veh_suspension_b             = { name = 'veh_suspension_b', label = 'Coilovers (B)', weight = 3000, type = 'item', image = 'veh_suspension_b.png', unique = false, useable = true, shouldClose = true, description = 'Sport suspension upgrade, tier B' },
    veh_suspension_a             = { name = 'veh_suspension_a', label = 'Coilovers (A)', weight = 3000, type = 'item', image = 'veh_suspension_a.png', unique = false, useable = true, shouldClose = true, description = 'Race suspension upgrade, tier A' },
    veh_suspension_s             = { name = 'veh_suspension_s', label = 'Coilovers (S)', weight = 3000, type = 'item', image = 'veh_suspension_s.png', unique = false, useable = true, shouldClose = true, description = 'Competition suspension upgrade, tier S' },
    veh_turbo_c                  = { name = 'veh_turbo_c', label = 'Turbo (C)', weight = 3000, type = 'item', image = 'veh_turbo_c.png', unique = false, useable = true, shouldClose = true, description = 'Street turbo kit, tier C' },
    veh_turbo_b                  = { name = 'veh_turbo_b', label = 'Turbo (B)', weight = 3000, type = 'item', image = 'veh_turbo_b.png', unique = false, useable = true, shouldClose = true, description = 'Sport turbo kit, tier B' },
    veh_turbo_a                  = { name = 'veh_turbo_a', label = 'Turbo (A)', weight = 3000, type = 'item', image = 'veh_turbo_a.png', unique = false, useable = true, shouldClose = true, description = 'Race turbo kit, tier A' },
    veh_turbo_s                  = { name = 'veh_turbo_s', label = 'Turbo (S)', weight = 3000, type = 'item', image = 'veh_turbo_s.png', unique = false, useable = true, shouldClose = true, description = 'Competition turbo kit, tier S' },

    -- ── Service parts (wear by distance; the service module replaces them) ──
    engine_oil                   = { name = 'engine_oil', label = 'Engine Oil', weight = 1000, type = 'item', image = 'engine_oil.png', unique = false, useable = true, shouldClose = true, description = 'A bottle of fully synthetic engine oil' },
    spark_plugs                  = { name = 'spark_plugs', label = 'Spark Plugs', weight = 200, type = 'item', image = 'spark_plugs.png', unique = false, useable = true, shouldClose = true, description = 'A set of new spark plugs' },
    car_battery                  = { name = 'car_battery', label = 'Car Battery', weight = 4000, type = 'item', image = 'car_battery.png', unique = false, useable = true, shouldClose = true, description = 'A fresh 12V car battery' },
    air_filter                   = { name = 'air_filter', label = 'Air Filter', weight = 300, type = 'item', image = 'air_filter.png', unique = false, useable = true, shouldClose = true, description = 'A clean engine air filter' },
    tyre_set                     = { name = 'tyre_set', label = 'Set of Tyres', weight = 8000, type = 'item', image = 'tyre_set.png', unique = false, useable = true, shouldClose = true, description = 'Four new tyres' },
    coolant                      = { name = 'coolant', label = 'Coolant', weight = 1000, type = 'item', image = 'coolant.png', unique = false, useable = true, shouldClose = true, description = 'Keeps an engine from overheating' },

    -- ── Diagnostics and the workshop ──
    obd_scanner                  = { name = 'obd_scanner', label = 'OBD Scanner', weight = 500, type = 'item', image = 'obd_scanner.png', unique = false, useable = true, shouldClose = true, description = 'Plug it into a car to read its fault codes' },
    mech_tablet                  = { name = 'mech_tablet', label = 'Mechanic Tablet', weight = 1000, type = 'item', image = 'mech_tablet.png', unique = false, useable = true, shouldClose = true, description = 'Work orders, quotes and parts orders' },

    -- ── Crafting materials (steel, aluminum, copper, plastic, rubber, iron, glass come from vanta-core) ──
    carbon                       = { name = 'carbon', label = 'Carbon', weight = 200, type = 'item', image = 'carbon.png', unique = false, useable = false, shouldClose = false, description = 'Raw carbon for composite parts' },
    steel_plate                  = { name = 'steel_plate', label = 'Steel Plate', weight = 500, type = 'item', image = 'steel_plate.png', unique = false, useable = false, shouldClose = false, description = 'A cut and pressed steel plate' },
    copper_wire                  = { name = 'copper_wire', label = 'Copper Wire', weight = 200, type = 'item', image = 'copper_wire.png', unique = false, useable = false, shouldClose = false, description = 'A spool of copper wire' },
    coil_spring                  = { name = 'coil_spring', label = 'Coil Spring', weight = 300, type = 'item', image = 'coil_spring.png', unique = false, useable = false, shouldClose = false, description = 'A hardened steel spring' },
    circuit_board                = { name = 'circuit_board', label = 'Circuit Board', weight = 100, type = 'item', image = 'circuit_board.png', unique = false, useable = false, shouldClose = false, description = 'A small board for engine electronics' },
    fasteners                    = { name = 'fasteners', label = 'Fasteners', weight = 100, type = 'item', image = 'fasteners.png', unique = false, useable = false, shouldClose = false, description = 'Bolts, nuts and pins' },

    -- ── Tools ──
    mech_toolkit                 = { name = 'mech_toolkit', label = 'Mechanic Toolkit', weight = 3000, type = 'item', image = 'mech_toolkit.png', unique = false, useable = false, shouldClose = false, description = 'Spanners, sockets and a torque wrench' },
    car_jack                     = { name = 'car_jack', label = 'Car Jack', weight = 5000, type = 'item', image = 'car_jack.png', unique = false, useable = true, shouldClose = true, description = 'Lifts one corner of a car to work on a wheel' },
    tow_rope                     = { name = 'tow_rope', label = 'Tow Rope', weight = 2000, type = 'item', image = 'tow_rope.png', unique = false, useable = true, shouldClose = true, description = 'Tow a broken-down car behind yours' },
    jumper_cables                = { name = 'jumper_cables', label = 'Jumper Cables', weight = 1500, type = 'item', image = 'jumper_cables.png', unique = false, useable = true, shouldClose = true, description = 'Jump-start a car with a dead battery' },

    -- ── Customs and stance ──
    stance_kit                   = { name = 'stance_kit', label = 'Stance Kit', weight = 2000, type = 'item', image = 'stance_kit.png', unique = false, useable = true, shouldClose = true, description = 'Adjust ride height, camber and wheel offset' },
}

-- Parts crafting, lifts, car jacks and the engine hoist (server/modules/crafting.lua decides everything).
-- The recipes themselves are server-only: they're at the top of server/modules/crafting.lua, and the
-- bench page only gets what the server sends it. Coordinates below are starting points: check them on
-- your map (an MLO may already have a bench or a lift where these are).

Config.UiModules[#Config.UiModules + 1] = 'crafting'

Config.Crafting = {
    RequireJob = true,      -- the bench is for on-duty mechanics of that shop (Mech.ShopAccess)
    Distance = 2.5,         -- how close (m) to the bench you must be, start to finish
    MaxAmount = 5,          -- the most of one recipe in a batch
    SpeedPerLevel = 0.15,   -- each skill level above the recipe's crafts 15% faster...
    MinSpeed = 0.4,         -- ...down to 40% of the time
    NeedToolkit = true,     -- a mech_toolkit in your pockets to use the bench (it isn't used up)
    BenchModel = 'prop_tool_bench02', -- drawn at each bench (false: your map has one there)
}

Config.Lift = {
    Time = 6000,            -- ms to go all the way up or down
    Height = 1.8,           -- metres it raises the car
    Radius = 2.5,           -- how close to the lift's centre the car must stand
    ControlDistance = 5.0,  -- how close the mechanic must be to work the controls
    Model = false,          -- a prop drawn as the platform (false: your map's lift or none)
}

Config.Jack = {
    Time = 4000,            -- ms to jack a corner up
    LowerTime = 2500,       -- ms to let it down (the jack goes back into your pockets)
    Lift = 0.18,            -- metres the corner goes up
    Tilt = 3.0,             -- degrees the car leans
    Model = 'prop_carjack', -- drawn under the jacked wheel for everyone
}

Config.Hoist = {
    Radius = 4.0,           -- the car's engine bay must be this close to the hoist
    Model = 'prop_engine_hoist',
}

-- Work that needs shop equipment. key = the Work() kind; value = the need for every job of that kind,
-- or a table by `data.part` (tiered parts, worn-part repairs). Needs:
--   'lift'   the car is up on a shop lift
--   'raised' up on a lift or on a car jack (any corner)
--   'wheel'  up on a lift, or jacked at the wheel being worked on (data.wheel)
--   'hoist'  the car is next to a shop's engine hoist
-- Other modules' kinds can be added here too (e.g. service_tyres = 'wheel').
Config.WorkNeeds = {
    tier = { engine = 'hoist', transmission = 'lift', suspension = 'raised', brakes = 'raised' },
    part = { axle = 'lift' },
    tirerepairkit = 'wheel',
    service = { tyres = 'raised' }, -- a full tyre change (vanta-mechanicjob service module): lift or jack
}

-- Each shop's equipment (keys are Config.Shops names). bench / hoist: vector4 (heading for the prop);
-- lifts: a list of vector4 (the spot the car stands on).
Config.ShopEquipment = {
    mechanic = {
        bench = vector4(-343.96, -127.84, 39.01, 160.0),
        hoist = vector4(-337.62, -132.06, 39.01, 250.0),
        lifts = { vector4(-331.42, -136.48, 38.86, 70.0), vector4(-328.90, -129.81, 38.86, 70.0) },
    },
    mechanic2 = {
        bench = vector4(1176.82, 2637.62, 37.78, 0.0),
        hoist = vector4(1183.54, 2636.90, 37.78, 90.0),
        lifts = { vector4(1182.68, 2641.21, 37.75, 0.0) },
    },
    mechanic3 = {
        bench = vector4(-1144.32, -2004.21, 13.18, 315.0),
        hoist = vector4(-1150.73, -2007.84, 13.18, 135.0),
        lifts = { vector4(-1157.71, -2011.62, 13.18, 315.0) },
    },
    bennys = {
        bench = vector4(-197.58, -1318.20, 31.09, 270.0),
        hoist = vector4(-206.73, -1317.28, 30.89, 0.0),
        lifts = { vector4(-213.45, -1323.79, 30.89, 270.0) },
    },
    beeker = {
        bench = vector4(104.82, 6631.32, 31.79, 225.0),
        hoist = vector4(106.06, 6622.88, 31.79, 45.0),
        lifts = { vector4(110.45, 6625.83, 31.79, 225.0) },
    },
}

Lang:extend({
    crafting = {
        bench = 'Parts Bench',
        open_bench = 'Use the parts bench',
        text_bench = '[E] Parts bench',
        crafting = 'Crafting %{amount}x %{item}',
        crafted = 'Crafted %{amount}x %{item}',
        level = 'Lv %{level}',
        locked = 'Needs skill level %{level}',
        your_level = 'Your skill: level %{level}',
        time = 'Time',
        amount = 'Amount',
        craft = 'Craft',
        materials = 'Materials',
        xp = '+%{xp} XP',
        all = 'All',
        tier_parts = 'Tiered parts',
        service_parts = 'Service parts',
        tools = 'Tools',
        materials_tab = 'Materials',
        empty = 'Pick a recipe',
        busy = 'You are already working on something',
        no_toolkit = 'You need a mechanic toolkit to use the bench',
        full = 'No room in your pockets: the materials were put back',
        lift = 'Lift',
        raise = 'Raise the lift',
        lower = 'Lower the lift',
        text_lift = '[E] Raise / lower the lift',
        lift_moving = 'The lift is moving',
        lift_occupied = 'Someone is in the driver\'s seat',
        lift_busy = 'The lift is already up',
        lift_jacked = 'Take the car off the jack first',
        jack = 'Jacking up the car',
        unjack = 'Lowering the jack',
        jacked = 'Wheel jacked up',
        jack_lowered = 'Car lowered',
        text_unjack = '[E] Lower the jack',
        already_jacked = 'This car is already jacked up',
        on_lift = 'The car is on a lift',
        moving = 'The car must be standing still',
        needs_lift = 'Put the car up on a lift first',
        needs_raised = 'Put the car on a lift or jack it up first',
        needs_wheel = 'Jack up that wheel (or use a lift) first',
        needs_hoist = 'Bring the car to the engine hoist first',
        hoist_busy = 'The engine hoist is in use',
        not_raised = 'The car came down before you finished',
    },
})

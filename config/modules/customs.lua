-- Customs: an LS Customs-style menu at the shops (live preview on your own car, a running quote, then an
-- on-duty mechanic installs it and the customer pays), a dyno run per shop (acceleration and top speed,
-- before and after upgrades) and stance (ride height, camber, wheel offset) with the stance_kit.
-- Every option is checked on the server against the same lists the cosmetic kits and paint booth use
-- (config/const.lua) and priced from this file; the client's prices are only for display.

Config.UiModules[#Config.UiModules + 1] = 'customs'

Config.Customs = {
    -- Drive-in spots per shop (keys of Config.Shops). menu: where a customer opens the customs menu (and a
    -- mechanic installs the order); dyno: where a dyno run starts. Move these to suit your map.
    Shops = {
        mechanic = { menu = vector3(-324.11, -147.11, 39.10), dyno = vector3(-369.65, -107.80, 38.65) },
        mechanic2 = { menu = vector3(1181.29, 2634.69, 37.80), dyno = vector3(1188.18, 2657.56, 37.79) },
        mechanic3 = { menu = vector3(-1170.60, -2014.90, 13.23), dyno = vector3(-1137.42, -1993.26, 13.14) },
        bennys = { menu = vector3(-202.42, -1322.16, 31.29), dyno = vector3(-211.73, -1325.28, 30.89) },
        beeker = { menu = vector3(102.17, 6626.08, 31.79), dyno = vector3(110.91, 6609.32, 31.81) },
    },
    MenuRadius = 8.0,        -- how close (m) the car must be to the menu spot (browsing and installing)
    SessionMinutes = 15,     -- how long an open menu lets you ask for quotes
    QuoteMinutes = 30,       -- how long an accepted order waits for a mechanic
    MaxChanges = 60,         -- the most options in one order
    Payment = { bank = true, invoice = true }, -- bank: taken from the customer's bank when it's installed; invoice: vanta-banking bill
    InstallTime = { base = 6000, per = 1500, max = 45000 }, -- ms: base + per option (capped)
    Xp = { per = 3, max = 60 }, -- mechanic XP per installed option (none for your own car)

    -- Prices (server side). Each option costs its category's price; a mod slot can have its own.
    Prices = {
        exterior = 750,
        interior = 400,
        slots = { [0] = 1200, [1] = 900, [2] = 900, [7] = 1000, [14] = 250, [48] = 1500 }, -- spoiler, bumpers, hood, horn, livery
        wheels = 1500,
        smoke = 600,
        neons = 1500,
        xenons = 800,
        tint = 400,
        plate = 250,
        paint = 1000, -- per painted section (primary, secondary, pearlescent, wheels)
    },

    -- Dyno: a timed run from the dyno spot. The client measures 0-100 km/h and top speed every frame; the
    -- server samples the car's own velocity during the run and only keeps results that match it.
    Dyno = {
        Duration = 15000,   -- ms the run lasts
        Grace = 5000,       -- ms after the run the result may still arrive
        Sample = 250,       -- ms between the server's speed samples
        Radius = 6.0,       -- start within this of the dyno spot
        StartSpeed = 1.0,   -- m/s: start from (nearly) standing still
        Target = 27.78,     -- m/s: the acceleration time is 0 to this (100 km/h)
        MaxSpeed = 120.0,   -- m/s: nothing on the road is faster than this
        MinAccel = 1.8,     -- s: no road car reaches 100 km/h quicker
        Tolerance = { speed = 0.10, speedAbs = 3.0, accel = 0.75 }, -- client vs server: 10% or 3 m/s; 0.75 s (+ one sample)
        Cooldown = 30000,   -- ms between runs per player
        Limits = {          -- optional top-speed caps per model name (m/s), e.g. adder = 110.0
        },
    },

    -- Stance (stance_kit + an on-duty mechanic). Values are checked against these limits on the server,
    -- saved per plate and synced to every client through the vehicle's 'mechStance' state bag.
    Stance = {
        ConsumeKit = false, -- the kit is a tool: needed, not used up
        Time = 8000,        -- ms an adjustment takes
        Xp = 10,
        Limits = {
            height = { -0.05, 0.15 },       -- m: positive lowers the car, negative raises it
            camberFront = { -12.0, 3.0 },   -- degrees: negative tilts the tops of the wheels in
            camberRear = { -12.0, 3.0 },
            offsetFront = { -0.05, 0.15 },  -- m per side: positive pushes the wheels out (wider track)
            offsetRear = { -0.05, 0.15 },
        },
        Distance = 80.0,    -- m: clients draw stance on cars this close
    },
}

Config.Billing.Prices.stance = 750 -- a stance adjustment (added to the mechanic's open work)

Lang:extend({
    customs = {
        title = 'Customs',
        dyno_title = 'Dyno',
        stance_title = 'Stance',
        open = '[E] Customs',
        dyno_prompt = '[E] Dyno run',
        exterior = 'Exterior',
        interior = 'Interior',
        wheels = 'Wheels',
        smoke = 'Tire Smoke',
        neons = 'Neons',
        xenons = 'Xenon Headlights',
        tint = 'Window Tint',
        plate = 'Plate',
        paint = 'Paint',
        primary = 'Primary',
        secondary = 'Secondary',
        pearlescent = 'Pearlescent',
        wheel_color = 'Wheel Color',
        custom = 'Custom color',
        stock = 'Stock',
        off = 'Off',
        all = 'All',
        installed = 'Installed',
        cart = 'Your order',
        empty = 'Pick options on the left',
        total = 'Total',
        quote = 'Get quote',
        quote_note = 'Priced by the shop. A mechanic installs it.',
        accept = 'Accept and order',
        pay_bank = 'Pay from bank on install',
        pay_invoice = 'Invoice',
        cancel = 'Cancel',
        reset = 'Clear',
        use = 'Use',
        ordered = 'Order placed ($%{amount}): a mechanic will install it',
        new_order = 'New customs order at %{shop}: %{plate} ($%{amount})',
        order_title = 'Customs order %{plate}',
        order_none = 'This vehicle has no customs order',
        target_order = 'Install customs order',
        install = 'Install',
        installing = 'Installing customs',
        installed_done = 'Customs installed on %{plate}',
        paid = 'You paid $%{amount} for your customs order',
        cant_pay = 'The customer can\'t pay $%{amount}',
        no_funds = 'You don\'t have $%{amount} in the bank',
        invoiced = 'Invoice for $%{amount} sent',
        not_here = 'Drive into the customs spot',
        not_yours = 'Only the owner can order customs for this vehicle',
        bad_order = 'Something in that order isn\'t available',
        expired = 'That order has expired',
        price_changed = 'The price has changed: ask for a new quote',
        customer_gone = 'The customer isn\'t here',
        dyno_start = 'Dyno run: floor it from standing still!',
        dyno_go = 'Dyno %{seconds}s · %{speed} km/h',
        dyno_done = 'Dyno: 0-100 %{accel} · top %{top} km/h',
        dyno_failed = 'The dyno run didn\'t count',
        dyno_none = 'No dyno runs yet',
        dyno_before = 'Before',
        dyno_after = 'After',
        dyno_latest = 'Latest',
        accel = '0-100 km/h',
        top = 'Top speed',
        not_moving = 'Stop the car first',
        height = 'Ride height',
        camber_front = 'Camber front',
        camber_rear = 'Camber rear',
        offset_front = 'Track width front',
        offset_rear = 'Track width rear',
        apply = 'Apply',
        adjusting = 'Adjusting stance',
        stance_done = 'Stance saved',
        stance_reset = 'Stance reset',
        no_kit = 'You need a stance kit',
    },
    work = {
        stance = 'Stance adjustment',
    },
})

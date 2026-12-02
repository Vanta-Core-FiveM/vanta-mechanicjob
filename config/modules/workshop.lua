-- Workshop management, roadside calls and towing:
--   * anyone can call a mechanic (export CallMechanic, the client event, /callmechanic); on-duty mechanics see
--     the calls on the mechanic tablet, accept one and get a GPS route to where the caller was standing
--   * work orders on the tablet: quote (server prices) -> the customer accepts -> the job -> a vanta-banking
--     invoice from the shop; the mechanic gets a commission when the invoice is paid
--   * parts ordering from a supplier, paid from the shop's job account and delivered to the shop stash
--   * roadside repairs at an accepted call, flatbed loading/unloading and tow ropes
-- Every amount, price, distance and time below is used by the server only.

Config.UiModules[#Config.UiModules + 1] = 'workshop'

Config.Workshop = {
    TabletCommand = 'mechtablet',   -- on-duty mechanics can open the tablet without the item
    CallCommand = 'callmechanic',   -- anyone: /callmechanic [message]

    Calls = {
        Cooldown = 60,       -- seconds between two calls from the same player
        Expire = 20,         -- minutes before an unanswered call is dropped
        MaxMessage = 100,    -- characters of the caller's message kept
        MaxOpen = 40,        -- calls open at once (the oldest is dropped)
        AcceptedMax = 2,     -- calls one mechanic can have accepted at once
    },

    Orders = {
        QuoteDistance = 10.0, -- the customer must be this close when quoted
        QuoteExpire = 10,     -- minutes the customer has to accept
        MinJobSeconds = 30,   -- the job must run at least this long before it can be invoiced
        MaxLines = 10,        -- lines on one quote
        MaxQty = 10,          -- of one line
        MaxTotal = 50000,     -- largest quote
        MaxOpenPerMechanic = 5,
        QuoteBillingPrices = true, -- the Config.Billing.Prices jobs can be quoted too (priced from that list)
        XP = 15,              -- skill XP for an invoiced order
    },

    -- Quote lines a mechanic can pick (prices from here, never from the tablet)
    Services = {
        diagnostic = { label = 'Diagnostic check', price = 150 },
        labour = { label = 'Labour (30 min)', price = 250 },
        service = { label = 'Full service', price = 600 },
        bodywork = { label = 'Bodywork', price = 800 },
        callout = { label = 'Call-out fee', price = 300 },
        towing = { label = 'Towing', price = 500 },
    },

    -- Commission: a share of each work order's invoice, paid from the shop's job account to the mechanic's
    -- bank. vanta-banking has no "invoice paid" event, so the server checks the invoice's status every
    -- CheckSeconds (or at once if vanta-banking fires 'vanta-banking:server:InvoicePaid'; see README).
    -- On = 'paid' (when the customer pays) or 'invoice' (as soon as the invoice is sent).
    Commission = {
        Enabled = true,
        On = 'paid',
        Percent = 10,                         -- default share
        ByGrade = { [3] = 12, [4] = 15 },     -- job grade level -> share
        CheckSeconds = 60,
    },

    -- Supplier: parts ordered from the tablet, paid from the shop's job account (vanta-banking), delivered
    -- to the shop's stash after Delay seconds. Only shop jobs (Config.Shops) have a stash.
    Supplier = {
        Enabled = true,
        MinGrade = 3,        -- job grade level that may order (bosses always can)
        Delay = 300,         -- seconds until the delivery arrives in the stash
        MaxItems = 50,       -- items in one order
        MaxPending = 3,      -- deliveries on the way per shop
        Cooldown = 10,       -- seconds between orders per player
        Items = {            -- item = price each
            engine_oil = 40,
            spark_plugs = 30,
            car_battery = 120,
            air_filter = 35,
            tyre_set = 300,
            coolant = 25,
            repairkit = 150,
            tirerepairkit = 60,
            veh_engine_c = 500,
            veh_brakes_c = 400,
            veh_transmission_c = 450,
            veh_suspension_c = 400,
            veh_turbo_c = 600,
            steel_plate = 20,
            fasteners = 10,
            copper_wire = 15,
        },
    },

    -- Roadside repair at a call you accepted: the vehicle must be within Radius of where the caller called
    -- from, and you need a mech_toolkit (not used up).
    Roadside = {
        Radius = 40.0,
        Time = 15000,
        Engine = 750.0,   -- engine/body health raised to at least this
        Body = 750.0,
        Tool = 'mech_toolkit',
        XP = 10,
    },

    Tow = {
        Flatbeds = {      -- model -> where the car sits on the bed (bodyshell bone)
            flatbed = { bone = 'bodyshell', offset = { 0.0, -2.35, 1.15 } },
        },
        NeedShopVehicle = true, -- the flatbed must have been taken from a shop garage
        LoadDistance = 12.0,    -- flatbed to the car
        LoadTime = 8000,
        UnloadTime = 6000,
        BrokenEngine = 400.0,   -- a car is "broken" at or below this engine health...
        BrokenBody = 300.0,     -- ...or this body health
        CallRadius = 40.0,      -- or it is at a call you accepted
        PoliceDistance = 25.0,  -- or on-duty police are this close (impounds)
        PoliceJobs = { police = true, sheriff = true },
        AnyVehicle = false,     -- true: any unoccupied car can be towed
    },

    Rope = {
        Item = 'tow_rope',
        NeedJob = false,      -- anyone with a tow rope (and keys or a broken car) can tow
        Distance = 10.0,      -- between the two vehicles
        Length = 6.0,         -- metres of rope
        VisualRange = 150.0,  -- players this close see the rope
    },
}

Config.Billing.Prices.roadside = 400
Config.Billing.Prices.tow = 500

Lang:extend({
    workshop = {
        tablet = 'Mechanic Tablet',
        call_sent = 'Your call was sent to the mechanics on duty',
        call_none = 'No mechanics are on duty right now',
        call_wait = 'You already called a mechanic, please wait',
        call_new = 'New mechanic call #%{id}: %{message}',
        call_accepted = 'A mechanic accepted your call and is on the way',
        call_taken = 'Call #%{id} was taken',
        call_gone = 'That call is no longer open',
        call_max = 'You already have %{max} calls accepted',
        call_route = 'Route set to call #%{id}',
        call_closed = 'Call #%{id} closed',
        call_message = 'What is the problem?',
        call_title = 'Call a mechanic',
        call_send = 'Send',
        no_message = 'Needs assistance',
        quote_sent = 'Quote #%{id} sent ($%{total})',
        quote_received = '%{shop} sent you a quote: $%{total}',
        quote_accepted = 'Quote #%{id} was accepted',
        quote_declined = 'Quote #%{id} was declined',
        quote_bad = 'That quote is not valid',
        quote_far = 'The customer must be close to you',
        quote_many = 'You have too many open work orders',
        order_started = 'Work order #%{id} started',
        order_soon = 'The job has not been running long enough',
        order_invoiced = 'Work order #%{id} invoiced ($%{total})',
        order_cancelled = 'Work order #%{id} cancelled',
        order_bad = 'That work order cannot do that now',
        commission = 'Commission for order #%{id}: $%{amount}',
        no_banking = 'Banking is not available',
        parts_rank = 'Your grade cannot order parts',
        parts_bad = 'That order is not valid',
        parts_funds = 'The shop account cannot pay $%{cost}',
        parts_pending = 'Too many deliveries are already on the way',
        parts_ordered = 'Parts ordered for $%{cost}, arriving in %{min} min',
        parts_arrived = 'A parts delivery arrived in the shop stash',
        parts_no_stash = 'Your job has no shop stash',
        roadside_label = 'Roadside repair',
        roadside_done = 'Roadside repair done',
        roadside_no_call = 'This vehicle is not at a call you accepted',
        roadside_no_tool = 'You need a mechanic toolkit',
        tow_load = 'Loading the vehicle',
        tow_unload = 'Unloading the vehicle',
        tow_loaded = 'Vehicle loaded',
        tow_unloaded = 'Vehicle unloaded',
        tow_no_flatbed = 'No shop flatbed close by',
        tow_not_shop = 'That flatbed is not a shop vehicle',
        tow_full = 'The flatbed is already carrying a vehicle',
        tow_empty = 'The flatbed is empty',
        tow_occupied = 'Someone is in that vehicle',
        tow_not_broken = 'That vehicle does not need towing',
        tow_far = 'The vehicle is too far from the flatbed',
        tow_busy = 'That vehicle is already being towed',
        rope_drive = 'Sit in the driver seat of the vehicle that tows',
        rope_on = 'Tow rope attached',
        rope_off = 'Tow rope removed',
        rope_none = 'No vehicle to tow close behind you',
        tab_calls = 'Calls',
        tab_orders = 'Work orders',
        tab_quote = 'New quote',
        tab_parts = 'Parts',
        accept = 'Accept',
        decline = 'Decline',
        route = 'Route',
        close = 'Close',
        start = 'Start job',
        complete = 'Invoice',
        cancel = 'Cancel',
        send_quote = 'Send quote',
        order = 'Order',
        customer = 'Customer',
        total = 'Total',
        balance = 'Shop account',
        deliveries = 'On the way',
        no_calls = 'No open calls',
        no_orders = 'No work orders',
        no_customers = 'Nobody close enough to quote',
        commission_rate = 'Your commission: %{percent}%',
        quote_title = 'Quote from %{shop}',
        quote_by = 'Mechanic: %{name}',
    },
    work = {
        roadside = 'Roadside repair',
        tow = 'Towing',
    },
    commands = {
        mechtablet = 'Open the mechanic tablet',
        callmechanic = 'Call a mechanic to where you are',
        tow = 'Load or unload a car on the closest shop flatbed',
        roadside = 'Roadside repair on the closest vehicle',
        message = 'What is wrong (optional)',
    },
})

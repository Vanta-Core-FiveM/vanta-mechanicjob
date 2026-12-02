Config = {}

-- vanta-target interactions (on by default; `setr UseTarget false` in server.cfg for [E] prompts)
Config.UseTarget = GetConvar('UseTarget', 'true') ~= 'false' and GetResourceState('vanta-target') ~= 'missing'

Config.RequireJob = true          -- parts, upgrades, cosmetics, nitrous and the tuner need an on-duty mechanic
Config.RepairKitsNeedJob = false  -- repairkit / advancedrepairkit / tirerepairkit / cleaningkit: anyone can use them
Config.FuelResource = 'vanta-fuel' -- any resource with GetFuel() and SetFuel() exports (skipped if it isn't running)

-- How long each job takes (milliseconds). The server times them: finishing early does nothing.
Config.Times = {
    repairkit = 10000,
    advancedrepairkit = 12000,
    tirerepairkit = 8000,
    cleaningkit = 8000,
    part = 10000,        -- repairing a worn part from the toolbox
    performance = 5000,  -- engine, brakes, armour, suspension, transmission, turbo
    nitrous = 5000,
    cosmetic = 1500,     -- unpacking a cosmetic kit (then the menu stays open for Config.CosmeticSession)
}
Config.PaintTime = 5             -- seconds per painted section
Config.CosmeticSession = 300     -- seconds a used cosmetic kit lets you change that category on that vehicle
Config.WorkDistance = 6.0        -- how close (m) you must stay to the vehicle you're working on
Config.PaintDistance = 6.0       -- how close you and the vehicle must be to the paint booth

-- What a repair kit does (added to the current engine/body health, max 1000)
Config.RepairKit = { engine = 250.0, body = 250.0 }

Config.ColorFavorites = false    -- add your own colors to the favorites menu (see bottom of const.lua)

Config.NitrousBoost = 1.8        -- how much boost nitrous gives (want this above 1.0)
Config.NitrousPerSecond = 6.0    -- how much of the bottle (out of 100) a second of boost uses (the server keeps count)

-- Wear: the server measures how far each vehicle is driven (from the vehicle's own position, not from what
-- the client says) and wears it down.
Config.UseDistance = true            -- track driving distance per plate
Config.UseDistanceDamage = true      -- the engine loses health every `DistanceDamage.every` meters
Config.DistanceDamage = { every = 5000, damage = 10 }
Config.UseWearableParts = true       -- parts wear out as you drive
Config.WearChance = 0.25             -- chance per 100 m driven that a random part wears
Config.WearDamage = { 1, 2 }         -- how much a part wears each time (min, max)
Config.DamageThreshold = 25          -- parts at or below this have an effect while driving
Config.WarningThreshold = 50         -- parts at or below this show a warning colour in the toolbox
Config.TrackInterval = 2000          -- ms between the server's distance samples
Config.MaxSpeed = 120.0              -- m/s: anything faster between two samples is a teleport and isn't counted

Config.WearableParts = { -- what each part needs to be repaired (taken from the mechanic's inventory by the server)
    radiator = { label = Lang:t('menu.radiator_repair'), maxValue = 100, repair = { steel = 2 } },
    axle = { label = Lang:t('menu.axle_repair'), maxValue = 100, repair = { aluminum = 2 } },
    brakes = { label = Lang:t('menu.brakes_repair'), maxValue = 100, repair = { copper = 2 } },
    clutch = { label = Lang:t('menu.clutch_repair'), maxValue = 100, repair = { copper = 2 } },
    fuel = { label = Lang:t('menu.fuel_repair'), maxValue = 100, repair = { plastic = 2 } },
}

-- Customers pay by invoice (vanta-banking). Every finished job is priced from this list on the server and
-- added to the mechanic's open work; "Bill customer" in the toolbox (or /mechbill [id]) sends one invoice
-- for it to the person next to you. The money goes to the shop's job account.
Config.Billing = {
    Enabled = true,
    Distance = 5.0,   -- how close the customer must be
    Expire = 60,      -- minutes before unbilled work is forgotten
    Prices = {
        repairkit = 250,
        advancedrepairkit = 600,
        tirerepairkit = 150,
        cleaningkit = 50,
        part = 300,
        performance = 1000,
        nitrous = 1500,
        cosmetic = 400,
        paint = 500,
    },
}

-- Mechanic skill: XP per character (saved in the 'mechskill' metadata). Level N needs Levels[N] XP.
-- Features ask for a minimum level (e.g. tiered parts) and give XP for finished work.
Config.Skill = {
    Levels = { 0, 250, 750, 1750, 3500 }, -- level 1 to 5
    MaxPerAction = 500,                   -- the most XP one call to Mech.Skill.AddXP can give
}

-- Feature modules (config/modules/*.lua, client/modules/*.lua, server/modules/*.lua). A module with a
-- page adds its name here from its config file; the page then loads html/modules/<name>.js (and .css).
Config.UiModules = {}

Config.Shops = {
    mechanic = { -- City location
        managed = true, -- only employees of the job with this name; false = any on-duty mechanic
        shopLabel = 'LS Customs',
        showBlip = true,
        blipSprite = 72,
        blipColor = 46,
        blipCoords = vector3(-346.02, -130.68, 39.02),
        duty = vector3(-348.18, -134.55, 39.59),
        stash = vector3(-346.02, -130.68, 39.02),
        paint = vector3(-324.11, -147.11, 39.10),
        vehicles = {
            withdraw = vector3(-369.30, -104.75, 38.38),
            spawn = vector4(-369.65, -107.8, 38.65, 70.52),
            list = { 'flatbed', 'towtruck', 'minivan', 'blista' }
        },
    },
    mechanic2 = { -- Harmony Location
        managed = true,
        shopLabel = 'LS Customs',
        showBlip = true,
        blipSprite = 72,
        blipColor = 46,
        blipCoords = vector3(1174.93, 2639.45, 37.75),
        duty = vector3(1185.86, 2638.70, 38.93),
        stash = vector3(1175.11, 2635.375, 37.78),
        paint = vector3(1181.29, 2634.69, 37.80),
        vehicles = {
            withdraw = vector3(1185.63, 2646.01, 37.91),
            spawn = vector4(1188.18, 2657.56, 37.79, 316.74),
            list = { 'flatbed', 'towtruck', 'minivan', 'blista' }
        },
    },
    mechanic3 = { -- Airport Location
        managed = true,
        shopLabel = 'LS Customs',
        showBlip = true,
        blipSprite = 72,
        blipColor = 46,
        blipCoords = vector3(-1154.92, -2006.41, 13.18),
        duty = vector3(-1149.17, -1998.27, 13.91),
        stash = vector3(-1146.40, -2002.05, 13.19),
        paint = vector3(-1170.60, -2014.90, 13.23),
        vehicles = {
            withdraw = vector3(-1142.04, -1994.58, 13.26),
            spawn = vector4(-1137.42, -1993.26, 13.14, 226.07),
            list = { 'flatbed', 'towtruck', 'minivan', 'blista' }
        },
    },
    bennys = { -- Default Bennys Location
        managed = true,
        shopLabel = 'Benny\'s Motorworks',
        showBlip = true,
        blipSprite = 72,
        blipColor = 46,
        blipCoords = vector3(-211.73, -1325.28, 30.89),
        duty = vector3(-202.92, -1313.74, 31.70),
        stash = vector3(-199.58, -1314.65, 31.08),
        paint = vector3(-202.42, -1322.16, 31.29),
        -- qb-mechanicjob had no garage here (its withdraw point was 0,0,0 and it spawned at LS Customs).
        -- Add `vehicles = { withdraw = vector3(...), spawn = vector4(...), list = { ... } }` to give it one.
    },
    beeker = { -- Paleto Location
        managed = true,
        shopLabel = 'Beeker\'s Garage',
        showBlip = true,
        blipSprite = 72,
        blipColor = 46,
        blipCoords = vector3(109.95, 6627.34, 31.79),
        duty = vector3(101.74, 6620.04, 32.95),
        stash = vector3(107.00, 6629.88, 31.81),
        paint = vector3(102.17, 6626.08, 31.79),
        vehicles = {
            withdraw = vector3(107.08, 6614.90, 31.96),
            spawn = vector4(110.91, 6609.32, 31.81, 315.11),
            list = { 'flatbed', 'towtruck', 'minivan', 'blista' }
        },
    },
}

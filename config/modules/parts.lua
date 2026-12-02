-- Tiered parts (C < B < A < S): veh_<part>_<tier> items installed by a mechanic with enough skill.
-- Each tier sets the vehicle's real mod level (clamped to what the model has) and is saved per plate
-- (Mech.Vehicle data.parts = { engine = 'A', ... }). The old veh_<part> level kits still work.

Config.UiModules[#Config.UiModules + 1] = 'parts'

Config.TierOrder = { 'C', 'B', 'A', 'S' }
Config.Tiers = {
    C = { level = 1, xp = 10, mod = 0, time = 8000 },  -- level: the mechanic skill it needs
    B = { level = 2, xp = 20, mod = 1, time = 10000 }, -- xp: what installing it gives
    A = { level = 3, xp = 35, mod = 2, time = 12000 }, -- mod: the GTA mod index it installs
    S = { level = 4, xp = 50, mod = 3, time = 15000 }, -- time: ms the install takes
}

-- slot: the GTA mod slot; under: done from a wheel (else under the hood); toggle: turbo is on/off
Config.TieredParts = {
    engine = { slot = 11 },
    brakes = { slot = 12, under = true },
    transmission = { slot = 13 },
    suspension = { slot = 15, under = true },
    turbo = { slot = 18, toggle = true },
}

-- Billing per tier (added to the mechanic's open work like every other job)
Config.Billing.Prices.tier_c = 800
Config.Billing.Prices.tier_b = 1500
Config.Billing.Prices.tier_a = 2500
Config.Billing.Prices.tier_s = 4000

Lang:extend({
    parts = {
        title = 'Install %{part} (%{tier})',
        installing = 'Installing %{part} (%{tier})',
        installed = '%{part} (%{tier}) installed',
        already = 'That tier is already installed',
        current = 'Installed',
        stock = 'Stock',
        requires = 'Needs skill level %{level}',
        your_level = 'Your skill: level %{level}',
        xp = '+%{xp} XP',
        install = 'Install',
        cancel = 'Cancel',
    },
    work = {
        tier_c = 'C-tier part',
        tier_b = 'B-tier part',
        tier_a = 'A-tier part',
        tier_s = 'S-tier part',
    },
})

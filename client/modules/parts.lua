-- Tiered parts on the client: using a veh_<part>_<tier> item shows the install page for the closest
-- vehicle (its tiers, the skill needed, yours); Install runs the 'tier' job through Work().

local pending = nil -- { vehicle, part, tier, max } while the page is open

local function tierList(current)
    local list = {}
    for i, tier in ipairs(Config.TierOrder) do
        list[i] = { tier = tier, level = Config.Tiers[tier].level, installed = tier == current }
    end
    return list
end

RegisterNetEvent('vanta-mechanicjob:client:installTier', function(part, tier)
    local cfg = Config.TieredParts[part]
    local tierCfg = Config.Tiers[tier]
    if not cfg or not tierCfg or IsPedInAnyVehicle(PlayerPedId(), false) then return end
    local vehicle = ClosestVehicle()
    if not vehicle then return end
    if cfg.under then
        if not GetClosestWheel(vehicle) then return Util.Notify(Lang:t('error.near_wheel'), 'error') end
    elseif not IsNearBone(vehicle, 'engine') then
        return Util.Notify(Lang:t('error.near_engine'), 'error')
    end
    SetVehicleModKit(vehicle, 0)
    local max = 0
    if not cfg.toggle then
        max = GetNumVehicleMods(vehicle, cfg.slot) - 1
        if max < 0 then return Util.Notify(Lang:t('error.no_mods'), 'error') end
    end

    local info = Core.Functions.TriggerCallback('vanta-mechanicjob:server:PartsInfo', NetworkGetNetworkIdFromEntity(vehicle))
    if not info then return end
    local skill = info.skill or { level = 0, xp = 0 }
    local partLabel = Lang:t('work.' .. part)
    local current = (info.tiers or {})[part]

    pending = { vehicle = vehicle, part = part, tier = tier, max = max }
    Util.OpenModule('parts', {
        title = Lang:t('parts.title', { part = partLabel, tier = tier }),
        plate = info.plate,
        tier = tier,
        tiers = tierList(current),
        canInstall = skill.level >= tierCfg.level and current ~= tier,
        skill = { level = skill.level, xp = skill.xp, next = skill.next },
        text = {
            current = Lang:t('parts.current'),
            stock = Lang:t('parts.stock'),
            requires = Lang:t('parts.requires', { level = tierCfg.level }),
            yours = Lang:t('parts.your_level', { level = skill.level }),
            xp = Lang:t('parts.xp', { xp = tierCfg.xp }),
            already = current == tier and Lang:t('parts.already') or nil,
            install = Lang:t('parts.install'),
            cancel = Lang:t('parts.cancel'),
        },
    }, function() pending = nil end)
end)

RegisterNUICallback('parts:install', function(_, cb)
    cb('ok')
    local p = pending
    pending = nil
    Util.CloseModule('parts')
    if not p or not DoesEntityExist(p.vehicle) then return end
    local under = Config.TieredParts[p.part].under
    CreateThread(function()
        Work('tier', p.vehicle, { part = p.part, tier = p.tier, max = p.max }, {
            label = Lang:t('parts.installing', { part = Lang:t('work.' .. p.part), tier = p.tier }),
            anim = under and 'under' or 'hood',
            hood = not under,
        })
    end)
end)

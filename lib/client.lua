-- Client helpers shared by the files in client/ (from vanta-ambulancejob/lib/client.lua):
-- notify, loading anims and models, the progress bar and the page.

Core = exports['vanta-core']:GetCoreObject()
RegisterNetEvent('Vanta:Client:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

Util = {}

function Util.Notify(text, kind, length)
    Core.Functions.Notify(text, kind, length)
end

function Util.LoadAnimDict(dict)
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local timeout = GetGameTimer() + 5000
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > timeout then return false end
        Wait(10)
    end
    return true
end

function Util.LoadModel(model)
    model = type(model) == 'string' and joaat(model) or model
    if HasModelLoaded(model) then return model end
    RequestModel(model)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(model) do
        if GetGameTimer() > timeout then return nil end
        Wait(10)
    end
    return model
end

-- ── Progress bar ───────────────────────────────────────────────────────────
-- Uses the `progressbar` resource when it's running. Without it, a built-in bar shows the time left
-- in the corner (vanta-core's text prompt); X cancels.

local COMBAT_CONTROLS = { 24, 25, 47, 58, 140, 141, 142, 143, 257, 263, 264 }
local MOVE_CONTROLS = { 21, 22, 30, 31, 36 }
local CAR_CONTROLS = { 63, 64, 71, 72, 75 }
local CANCEL_KEY = 73 -- X
local busy = false

--- @class ProgressOptions
--- @field name string
--- @field label string
--- @field duration number milliseconds
--- @field canCancel boolean|nil default true
--- @field anim { dict: string, clip: string, flags: number|nil }|nil
--- @field prop { model: string, bone: number, coords: vector3, rotation: vector3 }|nil
--- @field disableMovement boolean|nil
--- @field disableCarMovement boolean|nil

--- @param opts ProgressOptions
--- @param onDone function|nil
--- @param onCancel function|nil
function Util.Progress(opts, onDone, onCancel)
    local canCancel = opts.canCancel ~= false
    if GetResourceState('progressbar') == 'started' then
        local anim = opts.anim and { animDict = opts.anim.dict, anim = opts.anim.clip, flags = opts.anim.flags or 49 } or {}
        Core.Functions.Progressbar(opts.name, opts.label, opts.duration, false, canCancel, {
            disableMovement = opts.disableMovement or false,
            disableCarMovement = opts.disableCarMovement or false,
            disableMouse = false,
            disableCombat = true,
        }, anim, opts.prop or {}, {}, onDone, onCancel)
        return
    end

    if busy then
        if onCancel then onCancel() end
        return
    end
    busy = true
    CreateThread(function()
        local ped = PlayerPedId()
        local anim = opts.anim
        if anim and Util.LoadAnimDict(anim.dict) then
            TaskPlayAnim(ped, anim.dict, anim.clip, 8.0, -8.0, -1, anim.flags or 49, 0, false, false, false)
        else
            anim = nil
        end

        local object
        local prop = opts.prop
        if prop and prop.model then
            local model = Util.LoadModel(prop.model)
            if model then
                local pos = GetEntityCoords(ped)
                object = CreateObject(model, pos.x, pos.y, pos.z + 0.2, true, true, false)
                local c, r = prop.coords or vec3(0, 0, 0), prop.rotation or vec3(0, 0, 0)
                AttachEntityToEntity(object, ped, GetPedBoneIndex(ped, prop.bone or 60309), c.x, c.y, c.z, r.x, r.y, r.z, true, true, false, true, 1, true)
                SetModelAsNoLongerNeeded(model)
            end
        end

        local endsAt = GetGameTimer() + opts.duration
        local cancelled, shown = false, nil
        while true do
            local left = endsAt - GetGameTimer()
            if left <= 0 then break end
            local seconds = math.ceil(left / 1000)
            if seconds ~= shown then
                shown = seconds
                local text = ('%s %ds'):format(opts.label, seconds)
                if canCancel then text = text .. ' · ' .. Lang:t('progress.cancel_hint') end
                exports['vanta-core']:DrawText(text, 'left')
            end
            for i = 1, #COMBAT_CONTROLS do DisableControlAction(0, COMBAT_CONTROLS[i], true) end
            if opts.disableMovement then
                for i = 1, #MOVE_CONTROLS do DisableControlAction(0, MOVE_CONTROLS[i], true) end
            end
            if opts.disableCarMovement then
                for i = 1, #CAR_CONTROLS do DisableControlAction(0, CAR_CONTROLS[i], true) end
            end
            if (canCancel and IsControlJustPressed(0, CANCEL_KEY)) or IsEntityDead(ped) then
                cancelled = true
                break
            end
            Wait(0)
        end

        exports['vanta-core']:HideText()
        if anim then StopAnimTask(ped, anim.dict, anim.clip, 1.0) end
        if object then DeleteEntity(object) end
        busy = false
        if cancelled then
            if onCancel then onCancel() end
        elseif onDone then
            onDone()
        end
    end)
end

--- The closest other player within maxDistance, as (player index, server id, distance), or nil.
function Util.ClosestPlayer(maxDistance)
    local ped = PlayerPedId()
    local here = GetEntityCoords(ped)
    local best, bestDist
    for _, player in ipairs(GetActivePlayers()) do
        if player ~= PlayerId() then
            local dist = #(GetEntityCoords(GetPlayerPed(player)) - here)
            if dist <= (maxDistance or 3.0) and (not bestDist or dist < bestDist) then
                best, bestDist = player, dist
            end
        end
    end
    if best then return best, GetPlayerServerId(best), bestDist end
end

--- Sends something to the page (menus, forms, the tuner).
function Util.Ui(action, data)
    SendNUIMessage({ action = action, data = data })
end

-- The page asks for the accent colour (Config.UI.Accent in vanta-core) once it has loaded
RegisterNUICallback('vantaAccent', function(_, cb)
    cb({ accent = exports['vanta-core']:GetUIAccent() })
end)

-- ── Feature module pages (html/modules/<name>.js, listed in Config.UiModules) ──

--- Sends something to a module's page script: kind 'open' / 'close' call its open(data) / close(),
--- anything else goes to its onMessage({ kind, data }).
function Util.ModuleUi(name, kind, data)
    SendNUIMessage({ action = 'module', module = name, kind = kind, data = data })
end

local moduleClose = {}

--- Opens a module's page with the mouse; onClose runs when the player closes it (X or Escape).
function Util.OpenModule(name, data, onClose)
    moduleClose[name] = onClose
    SetNuiFocus(true, true)
    Util.ModuleUi(name, 'open', data)
end

function Util.CloseModule(name)
    moduleClose[name] = nil
    SetNuiFocus(false, false)
    Util.ModuleUi(name, 'close')
end

RegisterNUICallback('moduleClose', function(data, cb)
    local name = type(data) == 'table' and type(data.name) == 'string' and data.name or nil
    local fn = name and moduleClose[name]
    if name then Util.CloseModule(name) end
    cb('ok')
    if fn then CreateThread(fn) end
end)

-- The page asks which module scripts to load once it has loaded; we also tell it shortly after start in
-- case it asked before this callback existed (loading the same module twice does nothing).
RegisterNUICallback('init', function(_, cb)
    cb({ accent = exports['vanta-core']:GetUIAccent(), modules = Config.UiModules })
end)

CreateThread(function()
    Wait(2000)
    SendNUIMessage({ action = 'modules', data = Config.UiModules })
end)

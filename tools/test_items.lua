-- Checks items/items.lua: vanta-core's item format, an icon in items/images for every item (and no
-- unused icons), every tiered part present, and that vanta-core has each item exactly once.
-- Usage (from the repo root): lua tools/test_items.lua
local H = dofile('tools/harness.lua')
local check = H.check
H.loadFile('../vanta-core/shared/locale.lua')
H.loadFile('locales/en.lua')
H.loadFile('config/config.lua')
H.loadFile('config/const.lua')
H.loadFile('config/modules/parts.lua')

local items = dofile('items/items.lua')
local function exists(path) local f = io.open(path, 'rb') if f then f:close() return true end return false end

local n = 0
for key, item in pairs(items) do
    n = n + 1
    check(key .. ': name matches', item.name == key)
    check(key .. ': label', type(item.label) == 'string' and item.label ~= '')
    check(key .. ': weight', type(item.weight) == 'number' and item.weight > 0)
    check(key .. ': type item', item.type == 'item')
    check(key .. ': flags', type(item.unique) == 'boolean' and type(item.useable) == 'boolean' and type(item.shouldClose) == 'boolean')
    check(key .. ': description', type(item.description) == 'string' and item.description ~= '')
    check(key .. ': image named after it', item.image == key .. '.png')
    check(key .. ': image file', exists('items/images/' .. tostring(item.image)))
end
check('the catalogue has items', n >= 30, n)

for part in pairs(Config.TieredParts) do
    for tier in pairs(Config.Tiers) do
        local name = ('veh_%s_%s'):format(part, tier:lower())
        check(name .. ' is in the catalogue and usable', items[name] and items[name].useable)
    end
end
for _, name in ipairs({ 'engine_oil', 'spark_plugs', 'car_battery', 'air_filter', 'tyre_set', 'obd_scanner', 'mech_tablet', 'car_jack' }) do
    check(name .. ' is in the catalogue', items[name] ~= nil)
end

-- every icon belongs to an item (list with the shell, which works in Git Bash and on Linux)
local p = io.popen('ls items/images')
if p then
    for file in p:lines() do check('icon ' .. file .. ' is used', items[(file:gsub('%.png$', ''))] ~= nil) end
    p:close()
end

-- vanta-core has these items, defined exactly once (they were copied from this file into its shared items)
local f = io.open('../vanta-core/shared/items.lua', 'rb')
if f then
    local core = f:read('a')
    f:close()
    for key in pairs(items) do
        local _, count = core:gsub("name%s*=%s*'" .. key .. "'", '')
        check(key .. ' is in vanta-core once', count == 1, count)
    end
end

H.done()

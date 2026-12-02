fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-mechanicjob'
author 'Vanta Core (based on qb-mechanicjob by Kakarot)'
description 'The mechanic job for Vanta Core: repairs, worn parts, tiered upgrades, mechanic skill, cosmetics, paint, nitrous and billing, all decided by the server'
version '4.1.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-mechanicjob'

-- Resources that depend on qb-mechanicjob run with this one instead.
provide 'qb-mechanicjob'

-- Feature modules live in their own files: config/modules, client/modules, server/modules and
-- html/modules. They load after the core files (see API.md).
shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'locales/*.lua',
    'config/config.lua',
    'config/const.lua',
    'config/modules/*.lua',
}

-- No qb-menu, qb-input, PolyZone or progressbar needed: menus and forms are in the page.
client_scripts {
    'lib/client.lua',
    'lib/zones.lua',
    'client/main.lua',
    'client/repair.lua',
    'client/performance.lua',
    'client/cosmetic.lua',
    'client/nitrous.lua',
    'client/tunerchip.lua',
    'client/modules/*.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
    'server/api.lua',
    'server/status.lua',
    'server/work.lua',
    'server/modules/*.lua',
}

ui_page 'html/index.html'

files {
    'html/**',
    'carcols_gen9.meta',
    'carmodcols_gen9.meta',
}

data_file 'CARCOLS_GEN9_FILE' 'carcols_gen9.meta'
data_file 'CARMODCOLS_GEN9_FILE' 'carmodcols_gen9.meta'

dependencies {
    'vanta-core',
    'oxmysql',
}
